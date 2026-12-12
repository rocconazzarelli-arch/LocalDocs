import Foundation
import SwiftUI
import AppKit

enum DeskSection: String, CaseIterable { case search = "Search", assistant = "Assistant", library = "Library", settings = "Settings"
    var icon: String { switch self { case .search:return "magnifyingglass"; case .assistant:return "waveform"; case .library:return "folder"; case .settings:return "slider.horizontal.3" } }
}
struct ChatMessage: Codable, Identifiable {
    var id = UUID(); var role: String; var content: String; var sources: [SearchHit] = []
}

@MainActor final class DeskModel: ObservableObject {
    @Published var section: DeskSection = .search
    @Published var query = ""
    @Published var kind = "All files"
    @Published var hits: [SearchHit] = []
    @Published var searching = false
    @Published var searched = false
    @Published var searchSeconds = 0.0
    @Published var filenameMode = false
    @Published var folders: [SourceFolder] = []
    @Published var stats = LibraryStats()
    @Published var indexing = false
    @Published var indexProgress = ""
    @Published var indexReport = ""
    @Published var indexNotes: [String] = []
    @Published var online = false
    @Published var checking = false
    @Published var availableModels: [String] = []
    @Published var chatModel = UserDefaults.standard.string(forKey:"chatModel") ?? "qwen2.5:3b" { didSet { UserDefaults.standard.set(chatModel,forKey:"chatModel") } }
    @Published var language = UserDefaults.standard.string(forKey:"voiceLanguage") ?? "en" { didSet { UserDefaults.standard.set(language,forKey:"voiceLanguage") } }
    @Published var readAloud = UserDefaults.standard.bool(forKey:"readAloud") { didSet { UserDefaults.standard.set(readAloud,forKey:"readAloud") } }
    @Published var autoRefresh = UserDefaults.standard.object(forKey:"autoRefresh") as? Bool ?? true { didSet { UserDefaults.standard.set(autoRefresh,forKey:"autoRefresh") } }
    @Published var useLibrary = false
    @Published var draft = ""
    @Published var messages: [ChatMessage] = []
    @Published var generating = false
    @Published var assistantStatus = ""
    @Published var error: String?
    @Published var preview: SearchHit?
    @Published var showHelp = false
    let voice = VoiceController()
    var engine: SearchEngine?
    private var searchTask: Task<Void,Never>?
    private var indexTask: Task<Void,Never>?
    private var chatTask: Task<Void,Never>?
    private var booted = false
    private var refreshTimer: Timer?
    var canChat: Bool { online && availableModels.contains(chatModel) }
    var embeddingReady: Bool { availableModels.contains("nomic-embed-text:latest") }
    var onlyExamples: Bool { !folders.isEmpty && folders.allSatisfy { $0.path.hasPrefix(Paths.support.path + "/") } }
    var historyURL: URL { Paths.support.appendingPathComponent("conversation.json") }
    var foldersURL: URL { Paths.support.appendingPathComponent("folders.json") }

    func bootstrap() async {
        guard !booted else { return }; booted = true
        voice.onTranscript = { [weak self] text in self?.draft = text; self?.section = .assistant }
        voice.onError = { [weak self] text in self?.error = text }
        do {
            engine = try SearchEngine()
            if FileManager.default.fileExists(atPath:foldersURL.path) { folders = try JSONDecoder().decode([SourceFolder].self,from:Data(contentsOf:foldersURL)) }
            else {
                let destination = Paths.support.appendingPathComponent("Example Library",isDirectory:true)
                if !FileManager.default.fileExists(atPath:destination.path), let source = Bundle.main.url(forResource:"ExampleLibrary",withExtension:nil) { try FileManager.default.copyItem(at:source,to:destination) }
                if FileManager.default.fileExists(atPath:destination.path) { folders = [SourceFolder(path:destination.path)]; try saveFolders() }
            }
            if FileManager.default.fileExists(atPath:historyURL.path) { messages = try JSONDecoder().decode([ChatMessage].self,from:Data(contentsOf:historyURL)) }
            try await updateStats()
            await checkConnection()
            if stats.files == 0 && !folders.isEmpty && embeddingReady { refresh() }
            refreshTimer = Timer.scheduledTimer(withTimeInterval:300,repeats:true) { [weak self] _ in
                Task { @MainActor in guard let self, self.autoRefresh, !self.indexing, !self.folders.isEmpty else { return }; await self.checkConnection(); if self.online { self.refresh() } }
            }
            refreshTimer?.tolerance = 30
        } catch { self.error = error.localizedDescription }
    }
    func checkConnection() async {
        checking = true; defer { checking = false }
        do { availableModels = try await OllamaClient.models(); online = true }
        catch { online = false; availableModels = [] }
    }
    func startOllama() {
        NSWorkspace.shared.openApplication(at:URL(fileURLWithPath:"/Applications/Ollama.app"),configuration:NSWorkspace.OpenConfiguration()) { [weak self] _,err in
            Task { @MainActor in
                if let err { self?.error = err.localizedDescription; return }
                for _ in 0..<12 { await self?.checkConnection(); if self?.online == true { if self?.stats.files == 0 { self?.refresh() }; break }; try? await Task.sleep(for:.seconds(1)) }
            }
        }
    }
    private func saveFolders() throws { try JSONEncoder().encode(folders).write(to:foldersURL,options:.atomic) }
    private func saveHistory() { do { try JSONEncoder().encode(messages).write(to:historyURL,options:.atomic) } catch { self.error = "Could not save the conversation: \(error.localizedDescription)" } }
    func updateStats() async throws { if let engine { stats = try await engine.stats() } }
    func addFolder() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = true
        panel.message = "Choose folders to search. LocalDesk reads supported documents inside these folders. Hidden files and app packages are skipped."
        panel.prompt = "Add to Library"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            guard !folders.contains(where:{ $0.path == path || path.hasPrefix($0.path + "/") }) else { continue }
            // Avoid overlapping ownership: a parent replaces its previously selected children.
            let children = folders.filter { $0.path.hasPrefix(path + "/") }
            if !children.isEmpty {
                error = "A subfolder of \(url.lastPathComponent) is already in the library. Remove it first, then add the parent folder."
                continue
            }
            folders.append(SourceFolder(path:path))
        }
        do { try saveFolders(); refresh() } catch { self.error = error.localizedDescription }
    }
    func removeFolder(_ folder: SourceFolder) {
        guard !indexing else { return }
        Task {
            do { try await engine?.remove(folder:folder.path); folders.removeAll { $0.id == folder.id }; try saveFolders(); try await updateStats(); hits.removeAll(); searched = false }
            catch { self.error = error.localizedDescription }
        }
    }
    func refresh() {
        guard !indexing, let engine else { return }
        guard online && embeddingReady else { error = "Start Ollama and install nomic-embed-text before indexing. Open Settings for the exact command."; return }
        indexing = true; indexProgress = "Scanning folders…"; indexReport = ""; indexNotes = []
        let selected = folders
        indexTask = Task {
            defer { indexing = false; indexProgress = ""; indexTask = nil }
            do {
                let report = try await engine.index(folders:selected) { [self] message in await self.setIndexProgress(message) }
                indexReport = report.summary; indexNotes = report.notes
                try await updateStats()
            } catch is CancellationError { indexReport = "Indexing stopped. Completed files are saved."; try? await updateStats() }
            catch { self.error = error.localizedDescription; try? await updateStats() }
        }
    }
    func cancelIndex() { indexTask?.cancel() }
    private func setIndexProgress(_ text: String) { indexProgress = text }
    private func appendToken(_ text: String, id: UUID) { if let i = messages.firstIndex(where:{$0.id == id}) { messages[i].content += text } }
    func search(_ text: String? = nil) {
        if let text { query = text }; let question = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !question.isEmpty, let engine else { return }
        guard question.count <= 2000 else { error = "Keep search queries under 2,000 characters. A short topic or description works best."; return }
        searchTask?.cancel(); searching = true; searched = true; hits = []; filenameMode = false; let filter = kind
        searchTask = Task {
            let start = Date()
            do {
                let found = try await engine.search(question,kind:filter); try Task.checkCancellation()
                hits = found; searchSeconds = Date().timeIntervalSince(start); searching = false
            } catch is CancellationError { }
            catch { if Task.isCancelled { return }; searching = false; self.error = "Search failed: \(error.localizedDescription). Check Ollama in Settings." }
        }
    }
    func searchFilenames() {
        let question = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        searchTask?.cancel(); filenameMode = true; searching = true; searched = true; hits = []
        searchTask = Task {
            let start = Date()
            do { let results = try await FilenameSearch.search(question); try Task.checkCancellation(); hits = results.filter { kind == "PDFs" ? $0.kind == "PDF" : kind == "Documents" ? ["DOCX","DOC","RTF","TXT","MD","MARKDOWN","PAGES"].contains($0.kind) : true }; searchSeconds = Date().timeIntervalSince(start); searching = false }
            catch { if Task.isCancelled { return }; searching = false; self.error = error.localizedDescription }
        }
    }
    func addContainingFolder(_ hit:SearchHit) {
        guard !indexing else { return }
        let path = URL(fileURLWithPath:hit.path).deletingLastPathComponent().path
        guard !folders.contains(where:{$0.path.hasPrefix(path+"/")}) else { error = "A subfolder is already indexed. Remove that subfolder in Library before adding its parent."; return }
        if !folders.contains(where:{$0.path == path || path.hasPrefix($0.path+"/")}) { folders.append(SourceFolder(path:path)) }
        do { try saveFolders(); section = .library; refresh() } catch { self.error = error.localizedDescription }
    }
    func askAboutResults() { section = .assistant; useLibrary = true; draft = query }
    func send() {
        let text = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty, !generating else { return }
        guard text.count <= 6000 else { error = "Keep each message under 6,000 characters. Add long documents to Library and enable Use my library instead."; return }
        guard canChat else { error = "Your selected chat model is unavailable. Choose an installed model in Settings or start Ollama."; return }
        guard !voice.recording && !voice.transcribing else { return }
        draft = ""; voice.stopSpeaking(); messages.append(ChatMessage(role:"user",content:text)); generating = true; assistantStatus = useLibrary ? "Finding source passages…" : "Thinking locally…"
        let id = UUID(); messages.append(ChatMessage(id:id,role:"assistant",content:"")); saveHistory()
        let model = chatModel; let retrieve = useLibrary
        var previous:[ChatMessage] = []; var historyBudget = 6000
        for message in messages.dropLast().reversed() {
            if previous.count >= 7 { break }
            let clipped = String(message.content.prefix(3000))
            guard clipped.count <= historyBudget else { break }
            previous.insert(ChatMessage(role:message.role,content:clipped),at:0); historyBudget -= clipped.count
        }
        chatTask = Task {
            defer { generating = false; assistantStatus = ""; chatTask = nil; saveHistory() }
            do {
                var context:[SearchHit] = []
                if retrieve, let engine { context = Array(try await engine.search(text,limit:5).prefix(5)) }
                try Task.checkCancellation()
                if let i = messages.firstIndex(where:{$0.id == id}) { messages[i].sources = context }
                var system = ChatPrompt.system(context:context,retrieve:retrieve)
                if retrieve && onlyExamples { system += " The current Library contains ONLY shipped demonstration documents, not the user's personal files. For personal-file requests, explain that the user should add the relevant folder in Library. They can locate a file first with Search → Find filenames on this Mac. Do not suggest that the application can never access personal files." }
                let payload = [["role":"system","content":system]] + previous.map { ["role":$0.role,"content":$0.content] }
                assistantStatus = "Writing with \(model)…"
                try await OllamaClient.chat(model:model,messages:payload) { [self] token in await self.appendToken(token,id:id) }
                if let message = messages.first(where:{$0.id == id}) {
                    if message.content.isEmpty { throw DeskError.message("The model returned an empty response. Try another model in Settings.") }
                    if readAloud { voice.speak(message.content,language:language) }
                }
            } catch is CancellationError { if let i = messages.firstIndex(where:{$0.id == id}), messages[i].content.isEmpty { messages[i].content = "Response stopped." } }
            catch { if let i = messages.firstIndex(where:{$0.id == id}), messages[i].content.isEmpty { messages[i].content = Task.isCancelled ? "Response stopped." : "The response could not be completed." }; if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
    func stopChat() { chatTask?.cancel(); voice.stopSpeaking() }
    func newChat() { guard !generating else { return }; voice.stopSpeaking(); messages = []; saveHistory() }
    func exportChat() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "LocalDesk conversation.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = messages.map { m in (m.role == "user" ? "YOU" : "LOCALDESK") + "\n" + m.content + (m.sources.isEmpty ? "" : "\nSources:\n" + m.sources.enumerated().map { "[\($0.offset+1)] \($0.element.path) — \($0.element.location)" }.joined(separator:"\n")) }.joined(separator:"\n\n")
        do { try text.write(to:url,atomically:true,encoding:.utf8) } catch { self.error = error.localizedDescription }
    }
    func open(_ hit: SearchHit) {
        guard FileManager.default.fileExists(atPath:hit.path) else { error = "This file has moved or was deleted. Refresh your library to update the index."; return }
        NSWorkspace.shared.open(URL(fileURLWithPath:hit.path))
    }
    func reveal(_ hit: SearchHit) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:hit.path)]) }
}
