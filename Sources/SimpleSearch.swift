import SwiftUI
import AppKit
import PDFKit
import Quartz
import CoreServices

struct FoundDocument: Identifiable, Equatable {
    var id: String { path }
    let path: String
    let name: String
    let type: String
    let modified: Date
    let nameMatches: Int
    var folder: String { URL(fileURLWithPath:path).deletingLastPathComponent().path.replacingOccurrences(of:FileManager.default.homeDirectoryForCurrentUser.path,with:"~") }
}
struct DocumentExcerpt { var text: String; var page: Int = 0; var extracted = false }

enum MacDocumentSearch {
    static func terms(_ query:String) -> [String] {
        let stop:Set<String> = ["il","lo","la","le","gli","un","uno","una","di","del","della","delle","dei","da","su","nel","nella","nei","che","con","per","mi","mio","mia","cerco","cerca","trova","trovare","vorrei","voglio","documento","documenti","file","the","my","me","for","and","with","would","like","find","retrieve","please","to","in","of","is","are","a","i"]
        let regex = try! NSRegularExpression(pattern:#"[\p{L}\p{N}]+"#)
        let ns = query as NSString
        let values = regex.matches(in:query,range:NSRange(location:0,length:ns.length)).map { match -> String in
            return ns.substring(with:match.range).lowercased()
        }.filter { !$0.isEmpty && !stop.contains($0) }
        return Array(NSOrderedSet(array:values).array as? [String] ?? values)
    }
    static func predicate(_ query:String,namesOnly:Bool = false) -> String {
        let words = terms(query)
        return words.map { namesOnly ? "(kMDItemFSName == '*\($0)*'cd)" : "(kMDItemFSName == '*\($0)*'cd || kMDItemTextContent == '*\($0)*'cd)" }.joined(separator:" && ") + " && !(kMDItemContentTypeTree == 'public.directory')"
    }
    static func search(_ query:String, onlyIn: URL? = nil,namesOnly:Bool = false) async throws -> [FoundDocument] {
        let words = terms(query); guard !words.isEmpty else { return [] }
        let worker = Task.detached(priority:.userInitiated) {
            try Task.checkCancellation()
            let paths = try indexedPaths(query,onlyIn:onlyIn,namesOnly:namesOnly)
            var found:[FoundDocument] = []; var seen = Set<String>()
            for path in paths {
                try Task.checkCancellation()
                let url = URL(fileURLWithPath:path)
                guard seen.insert(path).inserted, visibleDocument(path), let info = try? url.resourceValues(forKeys:[.isRegularFileKey,.isPackageKey,.contentModificationDateKey]), info.isRegularFile == true, info.isPackage != true else { continue }
                let name = url.lastPathComponent
                let matches = words.filter { name.range(of:$0,options:[.caseInsensitive,.diacriticInsensitive]) != nil }.count
                found.append(FoundDocument(path:path,name:name,type:url.pathExtension.uppercased(),modified:info.contentModificationDate ?? .distantPast,nameMatches:matches))
            }
            // No result cap: every accessible matching document returned by Spotlight is kept.
            return found.sorted { a,b in a.nameMatches != b.nameMatches ? a.nameMatches > b.nameMatches : a.modified != b.modified ? a.modified > b.modified : a.path < b.path }
        }
        return try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
    }
    static func indexedPaths(_ query:String,onlyIn:URL? = nil,namesOnly:Bool = false) throws -> [String] {
        guard let search = MDQueryCreate(kCFAllocatorDefault,predicate(query,namesOnly:namesOnly) as CFString,nil,nil) else { throw DeskError.message("This search is not valid. Try a word or a shorter phrase.") }
        if let onlyIn { MDQuerySetSearchScope(search,[onlyIn.path] as CFArray,0) }
        else { MDQuerySetSearchScope(search,[kMDQueryScopeComputerIndexed!] as CFArray,0) }
        guard MDQueryExecute(search,CFOptionFlags(kMDQuerySynchronous.rawValue)) else { throw DeskError.message("Spotlight cannot search your documents. Check Full Disk Access and the Spotlight settings.") }
        MDQueryDisableUpdates(search); defer { MDQueryStop(search) }
        var paths:[String] = []
        for index in 0..<MDQueryGetResultCount(search) {
            try Task.checkCancellation()
            guard let pointer = MDQueryGetResultAtIndex(search,index) else { continue }
            let item = unsafeBitCast(pointer,to:MDItem.self)
            if let path = MDItemCopyAttribute(item,kMDItemPath) as? String { paths.append(path) }
        }
        return paths
    }
    static func visibleDocument(_ path:String) -> Bool {
        let hiddenRoots = ["/System/","/Library/","/Applications/","/opt/","/usr/","/bin/","/sbin/","/private/","/dev/"]
        guard !hiddenRoots.contains(where:{path.hasPrefix($0)}), !path.hasPrefix(Paths.support.path+"/"), !path.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Developer/LocalDesk").path+"/") else { return false }
        let parts = path.split(separator:"/")
        return !parts.contains { part in
            part.hasPrefix(".") || ["node_modules","__pycache__","DerivedData","Caches","Containers","Group Containers","Application Support"].contains(String(part)) || [".app",".framework",".bundle",".photoslibrary"].contains(where:{part.hasSuffix($0)})
        }
    }
}

actor ExcerptLoader {
    static let shared = ExcerptLoader()
    private var cache:[String:DocumentExcerpt] = [:]
    func excerpt(_ document:FoundDocument,query:String) async -> DocumentExcerpt {
        let key = document.path + document.modified.description + query
        if let cached = cache[key] { return cached }
        let fallback = DocumentExcerpt(text:document.nameMatches > 0 ? "The file name matches. Open the document to read it." : "The content indexed by macOS matches. Open the document to read the text.")
        let url = URL(fileURLWithPath:document.path)
        guard SearchEngine.extensions.contains(url.pathExtension.lowercased()), let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= 20_000_000 else { return fallback }
        // Extract previews off the actor so several result rows do not queue
        // behind one large PDF or DOCX. The search result list remains instant.
        let passages = await Task.detached(priority:.utility) { () -> [Passage]? in try? SearchEngine.extract(url) }.value
        guard let passages else { return fallback }
        let terms = MacDocumentSearch.terms(query)
        var best:Passage?; var bestScore = 0
        for passage in passages {
            let count = terms.filter { passage.text.range(of:$0,options:[.caseInsensitive,.diacriticInsensitive]) != nil }.count
            if count > bestScore { best = passage; bestScore = count }
            if count == terms.count { break }
        }
        guard let best else { cache[key] = fallback; return fallback }
        let normalized = best.text.replacingOccurrences(of:"\n",with:" ").replacingOccurrences(of:"\t",with:" ")
        let first = terms.compactMap { normalized.range(of:$0,options:[.caseInsensitive,.diacriticInsensitive]) }.min { $0.lowerBound < $1.lowerBound }
        let offset = first.map { normalized.distance(from:normalized.startIndex,to:$0.lowerBound) } ?? 0
        let start = max(0,offset-95); let chars = Array(normalized); let end = min(chars.count,start+380)
        let excerpt = DocumentExcerpt(text:(start > 0 ? "…" : "") + String(chars[start..<end]) + (end < chars.count ? "…" : ""),page:best.page,extracted:true)
        if cache.count > 1000 { cache.removeAll() }; cache[key] = excerpt; return excerpt
    }
}

@MainActor final class SimpleSearchModel: ObservableObject {
    @Published var query = ""
    @Published var documents:[FoundDocument] = []
    @Published var searching = false
    @Published var searched = false
    @Published var error: String?
    @Published var duration = 0.0
    @Published var preview:FoundDocument?
    @Published var help = false
    @Published var language = UserDefaults.standard.string(forKey:"simpleVoiceLanguage") ?? "en" { didSet { UserDefaults.standard.set(language,forKey:"simpleVoiceLanguage") } }
    @Published var sort = "Relevance"
    @Published var currentFolder:URL?
    @Published var folderEntries:[FolderEntry] = []
    @Published var loadingFolder = false
    @Published var scanProgress = ""
    let voice = VoiceController()
    private var task:Task<Void,Never>?
    private var folderTask:Task<Void,Never>?
    private var typingTask:Task<Void,Never>?
    private var generation = UUID()
    private var resultPaths = Set<String>()
    private var grantedRoots:[URL] = []
    var completedQuery = ""
    var sortedDocuments:[FoundDocument] {
        switch sort { case "Name":return documents.sorted{$0.name.localizedStandardCompare($1.name) == .orderedAscending}; case "Most recent":return documents.sorted{$0.modified > $1.modified}; default:return documents }
    }
    init() {
        grantedRoots = FolderAccess.restore()
        voice.onTranscript = { [weak self] text in guard let self else { return }; self.query = text; self.search() }
        voice.onError = { [weak self] message in self?.error = message }
        if let path = UserDefaults.standard.string(forKey:"lastBrowsedFolder"),grantedRoots.contains(where:{path == $0.path || path.hasPrefix($0.path+"/")}) { Task { [weak self] in self?.showFolder(URL(fileURLWithPath:path)) } }
    }
    func queryChanged() {
        typingTask?.cancel(); task?.cancel(); generation = UUID()
        guard !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { clear(); return }
        guard !MacDocumentSearch.terms(query).isEmpty else { documents = []; searching = false; return }
        // Briefly coalesce keystrokes, then search automatically.
        typingTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 220_000_000); try Task.checkCancellation() }
            catch { return }
            self?.search()
        }
    }
    private func appendResults(_ results:[FoundDocument],generation expected:UUID) {
        guard generation == expected else { return }
        documents.append(contentsOf:results.filter { resultPaths.insert($0.path).inserted })
    }
    func search() {
        typingTask?.cancel()
        let query = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !query.isEmpty else { clear(); return }
        guard query.count <= 1000 else { error = "Use a shorter search, up to 1,000 characters."; return }
        guard !MacDocumentSearch.terms(query).isEmpty else { error = "Type at least one word to look for in your documents."; return }
        task?.cancel(); generation = UUID(); let expected = generation
        documents = []; resultPaths = []; searching = true; searched = true; error = nil; completedQuery = query; scanProgress = ""
        let folder = currentFolder
        task = Task { [self] in
            let start = Date()
            do {
                let found:[FoundDocument]
                if let folder {
                    // Spotlight supplies early results while the direct scan
                    // completes coverage for unindexed and recently changed files.
                    let indexed = Task {
                        if let early = try? await MacDocumentSearch.search(query,onlyIn:folder), !Task.isCancelled {
                            appendResults(early,generation:expected)
                        }
                    }
                    defer { indexed.cancel() }
                    let worker = Task.detached(priority:.userInitiated) {
                        try await FolderBrowser.search(query,in:folder,results: { [weak self] batch in
                            await self?.appendResults(batch,generation:expected)
                        },progress: { [weak self] checked,count in
                            await self?.updateScanProgress(checked,count,generation:expected)
                        })
                    }
                    found = try await withTaskCancellationHandler(operation: { try await worker.value },onCancel: { worker.cancel() })
                } else {
                    let names = Task {
                        if let early = try? await MacDocumentSearch.search(query,namesOnly:true), !Task.isCancelled { appendResults(early,generation:expected) }
                    }
                    defer { names.cancel() }
                    found = try await MacDocumentSearch.search(query)
                }
                try Task.checkCancellation(); guard generation == expected else { return }
                appendResults(found,generation:expected)
                documents.sort { a,b in a.nameMatches != b.nameMatches ? a.nameMatches > b.nameMatches : a.modified > b.modified }
                duration = Date().timeIntervalSince(start); searching = false; scanProgress = ""
            }
            catch { if Task.isCancelled { return }; searching = false; self.error = error.localizedDescription }
        }
    }
    private func updateScanProgress(_ checked:Int,_ count:Int,generation expected:UUID) { guard generation == expected else { return }; scanProgress = "\(documents.count) found · finishing the search…" }
    func chooseFolder() {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false; panel.prompt = "Open folder"; panel.message = "See every file in the folder and search the documents directly, even without Spotlight."
        guard panel.runModal() == .OK,let folder = panel.url else { return }
        _ = folder.startAccessingSecurityScopedResource(); grantedRoots.append(folder)
        do { try FolderAccess.save(grantedRoots) } catch { self.error = "The folder is open, but the permission was not saved: \(error.localizedDescription)" }
        showFolder(folder)
    }
    func showFolder(_ folder:URL) {
        clear(); folderTask?.cancel(); currentFolder = folder; folderEntries = []; loadingFolder = true
        UserDefaults.standard.set(folder.path,forKey:"lastBrowsedFolder")
        folderTask = Task {
            do { let entries = try await Task.detached(priority:.userInitiated) { try FolderBrowser.list(folder) }.value; try Task.checkCancellation(); folderEntries = entries; loadingFolder = false }
            catch { if Task.isCancelled { return }; loadingFolder = false; self.error = "The folder cannot be opened. Use Open folder to authorise it. \(error.localizedDescription)" }
        }
    }
    func showMac() { clear(); folderTask?.cancel(); currentFolder = nil; folderEntries = []; loadingFolder = false }
    func clear() { typingTask?.cancel(); task?.cancel(); generation = UUID(); query = ""; documents = []; searched = false; searching = false; error = nil }
    func stop() { typingTask?.cancel(); task?.cancel(); generation = UUID(); searching = false; scanProgress = "" }
    func open(_ document:FoundDocument) { if !NSWorkspace.shared.open(URL(fileURLWithPath:document.path)) { error = "The file cannot be opened. It may have been moved or may need an access permission." } }
    func reveal(_ document:FoundDocument) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:document.path)]) }
}

private enum SimpleStyle {
    static let ink = Color(red:0.10,green:0.17,blue:0.19)
    static let secondary = Color(red:0.42,green:0.46,blue:0.47)
    static let accent = Color(red:0.0,green:0.46,blue:0.42)
    static let background = Color(red:0.975,green:0.978,blue:0.975)
}
struct SimpleSearchView: View {
    @EnvironmentObject var model:SimpleSearchModel
    @EnvironmentObject var shortcut:DesktopShortcut
    @ObservedObject var voice:VoiceController
    @FocusState private var focused:Bool
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:9) { Image(systemName:"doc.text.magnifyingglass").font(.system(size:18)).foregroundStyle(SimpleStyle.accent); Text("LocalDocs").font(.system(size:17,weight:.semibold,design:.rounded)); Spacer(); Button { model.chooseFolder() } label:{Label("Open folder",systemImage:"folder")}.buttonStyle(.bordered).controlSize(.small).accessibilityLabel("Open folder"); Button { model.help = true } label:{Image(systemName:"questionmark.circle").font(.system(size:17))}.buttonStyle(.plain).foregroundStyle(SimpleStyle.secondary).help("About search") }.padding(.horizontal,30).padding(.top,30).padding(.bottom,23)
            HStack(spacing:13) {
                Image(systemName:"magnifyingglass").font(.system(size:20)).foregroundStyle(SimpleStyle.accent)
                TextField("Search for a word, a phrase or a file name…",text:$model.query).font(.system(size:16)).textFieldStyle(.plain).focused($focused).onChange(of:model.query) { _,_ in model.queryChanged() }.onSubmit { model.search() }.accessibilityIdentifier("universalSearch")
                if !model.query.isEmpty { Button { model.clear(); focused = true } label:{Image(systemName:"xmark.circle.fill").foregroundStyle(SimpleStyle.secondary.opacity(0.6))}.buttonStyle(.plain).help("Clear search") }
                Divider().frame(height:24)
                Button { if voice.recording { voice.finish(language:model.language) } else { Task { await voice.start(language:model.language) } } } label:{Image(systemName:voice.recording ? "stop.circle.fill" : "mic").font(.system(size:20)).foregroundStyle(voice.recording ? .red : SimpleStyle.accent).frame(width:28,height:30)}.buttonStyle(.plain).disabled(voice.transcribing).help(voice.recording ? "Stop dictation" : "Dictate the search").accessibilityLabel(voice.recording ? "Stop dictation" : "Dictate the search")
                Button("Search") { model.search() }.font(.system(size:13,weight:.semibold)).buttonStyle(.borderedProminent).tint(SimpleStyle.accent).controlSize(.large).disabled(model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || voice.recording || voice.transcribing)
            }.padding(13).background(.white).clipShape(RoundedRectangle(cornerRadius:13)).overlay(RoundedRectangle(cornerRadius:13).stroke(SimpleStyle.accent.opacity(focused ? 0.5 : 0.18),lineWidth:1)).shadow(color:.black.opacity(0.025),radius:9,y:3).padding(.horizontal,30)
            if let folder = model.currentFolder {
                HStack(spacing:9) { Button { model.showMac() } label:{Label("Whole Mac",systemImage:"desktopcomputer")}; Image(systemName:"chevron.right").font(.system(size:9)); Button { model.showFolder(folder.deletingLastPathComponent()) } label:{Image(systemName:"arrow.up")}.help("Parent folder"); Text(folder.path.replacingOccurrences(of:FileManager.default.homeDirectoryForCurrentUser.path,with:"~")).lineLimit(1).truncationMode(.middle); Spacer(); Button { model.showFolder(folder) } label:{Image(systemName:"arrow.clockwise")}.help("Refresh folder") }.buttonStyle(.plain).font(.system(size:11)).foregroundStyle(SimpleStyle.secondary).padding(.horizontal,33).padding(.top,15)
            }
            if voice.recording { HStack(spacing:8) { Circle().fill(.red).frame(width:6,height:6); Text("Listening… \(voice.seconds)s"); Spacer(); Button("Cancel") { voice.discard() }.buttonStyle(.plain) }.font(.system(size:12)).foregroundStyle(SimpleStyle.secondary).padding(.horizontal,34).padding(.top,13) }
            if voice.transcribing { HStack(spacing:9) { ProgressView().controlSize(.mini); Text("Transcribing on this Mac…").font(.system(size:12)); Spacer() }.padding(.horizontal,34).padding(.top,13) }
            if let error = model.error { HStack { Text(error).font(.system(size:12)); Spacer(); Button("Close") { model.error = nil }.buttonStyle(.plain) }.foregroundStyle(.red).padding(.horizontal,34).padding(.top,14) }
            if model.searching { HStack(spacing:10) { ProgressView().controlSize(.small); Text(model.scanProgress.isEmpty ? "Searching your documents…" : model.scanProgress).font(.system(size:12)).foregroundStyle(SimpleStyle.secondary); Spacer(); Button("Stop") { model.stop() }.buttonStyle(.plain).font(.system(size:12)) }.padding(.horizontal,34).padding(.top,23).padding(.bottom,17) }
            else if model.searched {
                HStack { Text("\(model.documents.count) \(model.documents.count == 1 ? "document found" : "documents found")").font(.system(size:12,weight:.medium)); Text("· \(model.duration,specifier:"%.1f") s").font(.system(size:11)).foregroundStyle(SimpleStyle.secondary); Spacer(); if !model.documents.isEmpty { Picker("Sort",selection:$model.sort) { Text("Relevance").tag("Relevance"); Text("Name").tag("Name"); Text("Most recent").tag("Most recent") }.labelsHidden().frame(width:125).controlSize(.small) } }.padding(.horizontal,34).padding(.top,22).padding(.bottom,16)
            }
            if !model.searched,let _ = model.currentFolder {
                if model.loadingFolder { Spacer(); ProgressView("Opening the folder…"); Spacer() }
                else {
                    HStack { Text("\(model.folderEntries.count) items in this folder").font(.system(size:11)).foregroundStyle(SimpleStyle.secondary); Spacer() }.padding(.horizontal,34).padding(.top,20).padding(.bottom,12)
                    ScrollView { LazyVStack(spacing:0) { ForEach(model.folderEntries) { entry in FolderEntryRow(entry:entry).environmentObject(model); Divider().padding(.leading,48) } }.padding(.horizontal,30) }.overlay { if model.folderEntries.isEmpty { Text("The folder is empty or not accessible.").font(.system(size:13)).foregroundStyle(SimpleStyle.secondary) } }
                }
            } else if !model.documents.isEmpty {
                Rectangle().fill(.black.opacity(0.06)).frame(height:1).padding(.horizontal,30)
                ScrollView { LazyVStack(spacing:0) { ForEach(model.sortedDocuments) { document in DocumentRow(document:document,query:model.completedQuery).environmentObject(model); Divider().padding(.leading,78) } }.padding(.horizontal,30) }
            } else {
                VStack(spacing:15) {
                    Spacer()
                    if !model.searching { Image(systemName:model.searched ? "doc.text.magnifyingglass" : "text.magnifyingglass").font(.system(size:42,weight:.ultraLight)).foregroundStyle(SimpleStyle.accent.opacity(0.7)); Text(model.searched ? "No documents found" : "Search, or open a folder.").font(.system(size:23,weight:.medium,design:.rounded)); Text(model.searched ? "Try fewer words, or open the folder of the document.\nSearching inside a folder reads the files directly." : "One bar to search. One folder to see every file.").font(.system(size:13)).lineSpacing(5).multilineTextAlignment(.center).foregroundStyle(SimpleStyle.secondary); HStack(spacing:12) { ForEach([("Desktop","Desktop"),("Documents","Documents"),("Downloads","Downloads")],id:\.1) { item in Button(item.0) { model.showFolder(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(item.1)) }.buttonStyle(.bordered).controlSize(.small) } }.padding(.top,5) }
                    Spacer(); Spacer().frame(height:15)
                }.frame(maxWidth:.infinity)
            }
            HStack(spacing:6) { Image(systemName:"lock"); Text(model.currentFolder == nil ? "Searching this Mac with Spotlight · Open a folder to see every file" : "Reading the folder directly · Subfolders included"); Spacer(); if shortcut.permissionGranted || shortcut.spaceRegistered { Text("Space from the Desktop").font(.system(size:10,design:.monospaced)) } else { Button("Turn on Space from the Desktop") { shortcut.requestPermission() }.buttonStyle(.plain).foregroundStyle(SimpleStyle.accent) } }.font(.system(size:10)).foregroundStyle(SimpleStyle.secondary).padding(.horizontal,32).padding(.vertical,15)
        }.background(SimpleStyle.background).foregroundStyle(SimpleStyle.ink).frame(minWidth:780,minHeight:560).preferredColorScheme(.light).tint(SimpleStyle.accent)
        .onAppear { focused = true }
        .onReceive(NotificationCenter.default.publisher(for:.focusLocalDeskSearch)) { _ in focused = true }
        .sheet(item:$model.preview) { document in DocumentPreview(document:document,query:model.completedQuery).environmentObject(model) }
        .sheet(isPresented:$model.help) { SimpleHelp().environmentObject(model).environmentObject(shortcut) }
    }
}

struct FolderEntryRow:View {
    @EnvironmentObject var model:SimpleSearchModel
    let entry:FolderEntry
    var body:some View {
        HStack(spacing:12) {
            Image(nsImage:NSWorkspace.shared.icon(forFile:entry.url.path)).resizable().frame(width:28,height:30)
            Button { if entry.directory { model.showFolder(entry.url) } else { model.preview = entry.document } } label:{Text(entry.name).font(.system(size:13,weight:.medium)).frame(maxWidth:.infinity,alignment:.leading)}.buttonStyle(.plain)
            Text(entry.directory ? "Folder" : entry.url.pathExtension.uppercased()).font(.system(size:10)).foregroundStyle(SimpleStyle.secondary)
            if entry.directory { Button { model.showFolder(entry.url) } label:{Image(systemName:"chevron.right")}.buttonStyle(.plain).accessibilityLabel("Open " + entry.name) }
            else { Button("Open") { model.open(entry.document) }.buttonStyle(.bordered).controlSize(.small) }
        }.padding(.vertical,12).padding(.horizontal,4)
    }
}

struct DocumentRow:View {
    @EnvironmentObject var model:SimpleSearchModel
    let document:FoundDocument
    let query:String
    @State private var excerpt:DocumentExcerpt?
    var body:some View {
        HStack(alignment:.top,spacing:14) {
            Image(nsImage:NSWorkspace.shared.icon(forFile:document.path)).resizable().frame(width:32,height:36).padding(.top,3)
            VStack(alignment:.leading,spacing:5) {
                Button { model.preview = document } label:{Text(highlight(document.name)).font(.system(size:14,weight:.semibold)).lineLimit(2).multilineTextAlignment(.leading)}.buttonStyle(.plain)
                Text(document.folder).font(.system(size:10)).foregroundStyle(SimpleStyle.secondary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                if let excerpt { Text(highlight(excerpt.text)).font(.system(size:12)).foregroundStyle(SimpleStyle.secondary).lineSpacing(3).lineLimit(3).padding(.top,3) }
                HStack(spacing:7) { Text(document.type.isEmpty ? "FILE" : document.type); if let page = excerpt?.page, page > 0 { Text("· page \(page)") }; Text("· " + document.modified.formatted(date:.abbreviated,time:.omitted)) }.font(.system(size:9)).foregroundStyle(SimpleStyle.secondary.opacity(0.85)).padding(.top,3)
            }.frame(maxWidth:.infinity,alignment:.leading)
            Button("Open") { model.open(document) }.buttonStyle(.bordered).controlSize(.small).help("Open the document in its default app")
            Menu { Button("Preview") { model.preview = document }; Button("Show in Finder") { model.reveal(document) }; Button("Copy path") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(document.path,forType:.string) } } label:{Image(systemName:"ellipsis").frame(width:16,height:20)}.menuStyle(.borderlessButton).fixedSize().help("More actions")
        }.padding(.vertical,19).padding(.horizontal,3).contentShape(Rectangle()).onTapGesture(count:2) { model.open(document) }
        .task(id:query+document.path) {
            do { try await Task.sleep(nanoseconds:250_000_000); try Task.checkCancellation() } catch { return }
            let result = await ExcerptLoader.shared.excerpt(document,query:query)
            if !Task.isCancelled { excerpt = result }
        }
    }
    private func highlight(_ text:String) -> AttributedString {
        var result = AttributedString(text)
        for term in MacDocumentSearch.terms(query) {
            var range = text.startIndex..<text.endIndex
            while let found = text.range(of:term,options:[.caseInsensitive,.diacriticInsensitive],range:range) {
                if let r = Range(found,in:result) { result[r].backgroundColor = SimpleStyle.accent.opacity(0.10); result[r].foregroundColor = SimpleStyle.ink }
                guard found.upperBound < text.endIndex else { break }; range = found.upperBound..<text.endIndex
            }
        }; return result
    }
}

struct DocumentPreview:View {
    @EnvironmentObject var model:SimpleSearchModel
    @Environment(\.dismiss) var dismiss
    let document:FoundDocument
    let query:String
    @State private var excerpt:DocumentExcerpt?
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack { VStack(alignment:.leading,spacing:5) { Text(document.name).font(.system(size:18,weight:.semibold)).lineLimit(2); Text(document.folder).font(.system(size:10)).foregroundStyle(.secondary).textSelection(.enabled) }; Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
            if let excerpt, excerpt.extracted { Text(excerpt.text).font(.system(size:12)).lineLimit(4).textSelection(.enabled).padding(12).frame(maxWidth:.infinity,alignment:.leading).background(SimpleStyle.accent.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius:8)) }
            if document.type == "PDF", let excerpt { SearchPDF(path:document.path,page:excerpt.page).frame(maxWidth:.infinity,maxHeight:.infinity) }
            else { SearchQuickLook(path:document.path).frame(maxWidth:.infinity,maxHeight:.infinity) }
            HStack { Button("Show in Finder") { model.reveal(document) }; Spacer(); Button("Open document") { model.open(document) }.buttonStyle(.borderedProminent).tint(SimpleStyle.accent) }
        }.padding(23).frame(width:820,height:650).background(SimpleStyle.background).task { excerpt = await ExcerptLoader.shared.excerpt(document,query:query) }
    }
}
struct SearchPDF:NSViewRepresentable {
    let path:String; let page:Int
    func makeNSView(context:Context) -> PDFView { let view = PDFView(); view.autoScales = true; view.document = PDFDocument(url:URL(fileURLWithPath:path)); if let p = view.document?.page(at:max(0,page-1)) { view.go(to:p) }; return view }
    func updateNSView(_ view:PDFView,context:Context) { }
}
struct SearchQuickLook:NSViewRepresentable {
    let path:String
    func makeNSView(context:Context) -> QLPreviewView { let view = QLPreviewView(frame:.zero,style:.normal)!; view.autostarts = false; view.previewItem = URL(fileURLWithPath:path) as NSURL; return view }
    func updateNSView(_ view:QLPreviewView,context:Context) { }
}
struct SimpleHelp:View {
    @EnvironmentObject var model:SimpleSearchModel
    @EnvironmentObject var shortcut:DesktopShortcut
    @Environment(\.dismiss) var dismiss
    var body:some View { VStack(alignment:.leading,spacing:20) {
        HStack { Text("One search. All your documents.").font(.system(size:23,weight:.medium,design:.rounded)); Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
        Text("Type one or more words and press Return. LocalDocs looks in the name and the text of every document in the Spotlight index, on this Mac and on indexed volumes. For a phrase, it looks for all the meaningful words it contains.").font(.system(size:13)).lineSpacing(5)
        Text("There is no limit on the number of results. Select the title for a preview, Open to read the file, or the ⋯ menu to show it in Finder.").font(.system(size:13)).lineSpacing(5)
        Divider()
        Text("Cannot find a file?").font(.system(size:14,weight:.semibold))
        Text("Spotlight must have indexed it and macOS must allow access to it. Folders excluded from Spotlight, online-only files and scanned PDFs without text may not be searchable by content. System folders and app internals are left out of the results.").font(.system(size:12)).foregroundStyle(.secondary).lineSpacing(5)
        HStack { Button("File permissions") { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!) }; Button("Spotlight settings") { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Spotlight-Settings.extension")!) } }.controlSize(.small)
        Divider()
        Picker("Dictation language",selection:$model.language) { Text("Italiano").tag("it"); Text("English").tag("en"); Text("Português").tag("pt"); Text("Automatic").tag("auto") }.font(.system(size:12))
        Text("Press the microphone, speak and press Stop. Your voice is transcribed on this Mac and starts the search. The temporary audio file is deleted. Text search also works without Ollama.").font(.system(size:12)).foregroundStyle(.secondary).lineSpacing(4)
        Divider()
        HStack { Text("Space from the Desktop").font(.system(size:13,weight:.semibold)); Spacer(); Text(shortcut.permissionGranted ? "On" : "Permission needed").font(.system(size:11)).foregroundStyle(.secondary); if !shortcut.permissionGranted { Button("Turn on") { shortcut.requestPermission() }.controlSize(.small) } }
        Text("Click the Desktop and press Space. Recognising the Desktop needs the macOS Accessibility permission. When you close the window, LocalDocs stays in the menu bar; choose Quit to close it completely.").font(.system(size:12)).foregroundStyle(.secondary).lineSpacing(4)
        Text("Space  From the Desktop    ⌃⌥Space  From any app\n⌘F  Search    ⌘Q  Quit").font(.system(size:11,design:.monospaced)).foregroundStyle(.secondary)
    }.padding(28).frame(width:610).background(SimpleStyle.background) }
}
extension Notification.Name { static let focusLocalDeskSearch = Notification.Name("focusLocalDeskSearch") }
