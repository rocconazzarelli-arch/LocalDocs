import SwiftUI
import PDFKit
import AppKit

enum Palette {
    static let ink = Color(red:0.09,green:0.19,blue:0.20)
    static let muted = Color(red:0.38,green:0.44,blue:0.44)
    static let teal = Color(red:0.0,green:0.46,blue:0.42)
    static let paper = Color(red:0.96,green:0.96,blue:0.94)
    static let sidebar = Color(red:0.065,green:0.16,blue:0.18)
    static let line = Color.black.opacity(0.08)
}

struct PrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.font(.system(size:13,weight:.semibold)).padding(.horizontal,18).padding(.vertical,11).background(Palette.teal.opacity(configuration.isPressed ? 0.75 : 1)).foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius:10)) }
}
struct SubtleButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.font(.system(size:12,weight:.medium)).padding(.horizontal,12).padding(.vertical,8).background(configuration.isPressed ? Palette.teal.opacity(0.12) : Color.white).foregroundStyle(Palette.ink).clipShape(RoundedRectangle(cornerRadius:8)).overlay(RoundedRectangle(cornerRadius:8).stroke(Palette.line)) }
}
struct Orb: View {
    var size: CGFloat = 96
    var active = false
    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors:[Color(red:0.67,green:0.94,blue:0.78),Palette.teal,Palette.sidebar],center:.topLeading,startRadius:0,endRadius:size))
            ForEach(0..<6) { i in Ellipse().stroke(.white.opacity(0.20),lineWidth:1).frame(width:size*0.9,height:size*CGFloat(0.28+Double(i)*0.10)).rotationEffect(.degrees(-35)) }
            Circle().fill(.white.opacity(0.3)).frame(width:size*0.16).blur(radius:size*0.07).offset(x:-size*0.19,y:-size*0.22)
        }.frame(width:size,height:size).clipShape(Circle()).shadow(color:Palette.teal.opacity(active ? 0.35 : 0.15),radius:active ? 24 : 12,y:8)
    }
}

struct RootView: View {
    @EnvironmentObject var model: DeskModel
    var body: some View {
        HStack(spacing:0) {
            sidebar.frame(width:224)
            VStack(spacing:0) {
                HStack {
                    Text("LOCALDESK / \(model.section.rawValue.uppercased())").font(.system(size:10,weight:.bold,design:.monospaced)).tracking(1.6).foregroundStyle(Palette.muted)
                    Spacer()
                    if model.indexing { ProgressView().controlSize(.mini); Text("Indexing library").font(.system(size:11)).foregroundStyle(Palette.muted) }
                    Button { model.showHelp = true } label: { Image(systemName:"questionmark.circle").font(.system(size:17)).foregroundStyle(Palette.muted) }.buttonStyle(.plain).help("Help and keyboard shortcuts")
                }.padding(.horizontal,36).frame(height:58)
                Rectangle().fill(Palette.line).frame(height:1)
                Group { switch model.section { case .search: SearchScreen(); case .assistant: AssistantScreen(voice:model.voice); case .library: LibraryScreen(); case .settings: SettingsScreen(voice:model.voice) } }
            }.background(Palette.paper)
        }.foregroundStyle(Palette.ink).tint(Palette.teal).frame(minWidth:1000,minHeight:710)
        .preferredColorScheme(.light)
        .task { await model.bootstrap() }
        .alert("LocalDesk",isPresented:Binding(get:{model.error != nil},set:{if !$0 { model.error = nil }})) { Button("OK") { model.error = nil }; Button("Settings") { model.error = nil; model.section = .settings } } message:{Text(model.error ?? "")}
        .sheet(item:$model.preview) { hit in PreviewSheet(hit:hit).environmentObject(model) }
        .sheet(isPresented:$model.showHelp) { HelpSheet() }
    }
    var sidebar: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:10) { Orb(size:31); Text("LocalDesk").font(.system(size:21,weight:.semibold,design:.rounded)).tracking(-0.6).foregroundStyle(.white) }.padding(.top,39).padding(.bottom,9)
            Text("A little closer to your work.").font(.system(size:11)).foregroundStyle(.white.opacity(0.5)).padding(.bottom,43)
            ForEach(DeskSection.allCases,id:\.self) { section in
                Button { model.section = section } label: {
                    HStack(spacing:12) { Image(systemName:section.icon).font(.system(size:15)).frame(width:20); Text(section.rawValue).font(.system(size:14,weight:model.section == section ? .semibold : .regular)); Spacer(); if model.section == section { Circle().fill(Color(red:0.60,green:0.90,blue:0.73)).frame(width:5,height:5) } }.padding(.horizontal,14).frame(height:45).background(model.section == section ? .white.opacity(0.10) : .clear).clipShape(RoundedRectangle(cornerRadius:10))
                }.buttonStyle(.plain).foregroundStyle(.white.opacity(model.section == section ? 1 : 0.6)).padding(.bottom,6)
            }
            Spacer()
            VStack(alignment:.leading,spacing:12) {
                Label("ON THIS MAC",systemImage:"lock.shield").font(.system(size:10,weight:.bold)).tracking(1.3).foregroundStyle(Color(red:0.62,green:0.84,blue:0.74))
                Text("Your files. Your voice.\nYour Mac.").font(.system(size:19,weight:.medium)).lineSpacing(4).foregroundStyle(.white.opacity(0.9))
                Text("\(model.stats.files) files in your library").font(.system(size:11)).foregroundStyle(.white.opacity(0.45))
            }.padding(.bottom,25)
            Rectangle().fill(.white.opacity(0.12)).frame(height:1)
            Button { model.section = .settings; Task { await model.checkConnection() } } label: {
                HStack(spacing:8) { Circle().fill(model.online ? Color.green.opacity(0.8) : .orange).frame(width:6,height:6); Text(model.online ? "Ollama connected" : "Ollama offline").font(.system(size:11)); Spacer(); Image(systemName:"arrow.up.right").font(.system(size:10)) }.foregroundStyle(.white.opacity(0.65)).padding(.vertical,23)
            }.buttonStyle(.plain)
            Text("⌃ ⌥ SPACE   Open LocalDesk").font(.system(size:10,design:.monospaced)).foregroundStyle(.white.opacity(0.35)).padding(.bottom,24)
        }.padding(.horizontal,23).background(Palette.sidebar)
    }
}

struct SearchScreen: View {
    @EnvironmentObject var model: DeskModel
    @FocusState var focused: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(alignment:.bottom) {
                VStack(alignment:.leading,spacing:8) {
                    Text("Find the thought. Then the file.").font(.system(size:32,weight:.medium,design:.rounded)).tracking(-1.0)
                    Text("Search your library by meaning, even when the filename escapes you.").font(.system(size:13)).foregroundStyle(Palette.muted)
                }
                Spacer()
            }.padding(.top,34).padding(.bottom,25)
            HStack(spacing:12) {
                Image(systemName:"magnifyingglass").font(.system(size:18)).foregroundStyle(Palette.teal)
                TextField("What are you looking for?",text:$model.query).textFieldStyle(.plain).font(.system(size:15)).focused($focused).onSubmit { model.search() }.accessibilityIdentifier("searchInput")
                if model.searching { ProgressView().controlSize(.small) }
                Button("Search") { model.search() }.buttonStyle(PrimaryButton()).disabled(model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || model.searching).keyboardShortcut(.return,modifiers:[.command])
            }.padding(10).padding(.leading,9).background(.white).clipShape(RoundedRectangle(cornerRadius:14)).overlay(RoundedRectangle(cornerRadius:14).stroke(Palette.teal.opacity(0.22))).shadow(color:.black.opacity(0.025),radius:10,y:4)
            HStack(spacing:7) {
                ForEach(["All files","PDFs","Documents"],id:\.self) { kind in Button { model.kind = kind; if model.searched { model.search() } } label: { Text(kind).font(.system(size:11,weight:.medium)).padding(.horizontal,12).padding(.vertical,7).background(model.kind == kind ? Palette.ink : .clear).foregroundStyle(model.kind == kind ? .white : Palette.muted).clipShape(Capsule()) }.buttonStyle(.plain) }
                Spacer()
                if model.searched && !model.searching { Text("\(model.hits.count) results · \(model.searchSeconds,specifier:"%.1f")s").font(.system(size:11)).foregroundStyle(Palette.muted) }
            }.padding(.top,15).padding(.bottom,20)
            HStack(spacing:9) {
                Image(systemName:"desktopcomputer")
                Text(model.onlyExamples ? "Only examples are indexed. Looking for your own files?" : "Can't find a file in your library?").lineLimit(2)
                Spacer()
                Button("Find filenames on this Mac") { model.searchFilenames() }.buttonStyle(.plain).foregroundStyle(Palette.teal).disabled(model.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || model.searching)
            }.font(.system(size:11)).foregroundStyle(Palette.muted).padding(.bottom,17)
            if !model.searched { searchWelcome }
            else if model.searching { VStack { Spacer(); ProgressView(model.filenameMode ? "Searching filenames with Spotlight…" : "Finding related passages…"); Spacer() }.frame(maxWidth:.infinity) }
            else if model.hits.isEmpty { emptyState }
            else {
                HStack { Text(model.filenameMode ? "FILENAMES ON THIS MAC · SPOTLIGHT" : "CLOSEST MATCHES IN YOUR LIBRARY").font(.system(size:10,weight:.bold)).tracking(1.4).foregroundStyle(Palette.muted); Spacer(); if !model.filenameMode { Button { model.askAboutResults() } label: { Label("Ask about these files",systemImage:"sparkles") }.buttonStyle(SubtleButton()) } }.padding(.bottom,12)
                ScrollView { LazyVStack(spacing:10) { ForEach(model.hits) { hit in ResultCard(hit:hit) } }.padding(.bottom,20) }
            }
            HStack { Image(systemName:"lock"); Text(model.filenameMode ? "Local Spotlight filename results. Add a folder to search its contents." : "Processed locally with nomic-embed-text. No document uploads."); Spacer() }.font(.system(size:10)).foregroundStyle(Palette.muted).padding(.vertical,16)
        }.padding(.horizontal,36)
        .onAppear { focused = true }
    }
    var searchWelcome: some View {
        VStack(alignment:.leading,spacing:20) {
            HStack { Text("START WITH A THOUGHT").font(.system(size:10,weight:.bold)).tracking(1.5).foregroundStyle(Palette.muted); Spacer(); Text("Example library").font(.system(size:10)).foregroundStyle(Palette.teal).padding(.horizontal,10).padding(.vertical,5).background(Palette.teal.opacity(0.07)).clipShape(Capsule()) }.padding(.top,22)
            ForEach([("lock.shield","How are my documents kept private?"),("books.vertical","How do I compare local language models?"),("leaf","What should I bring on a day hike?")],id:\.1) { item in
                Button { model.search(item.1) } label: { HStack(spacing:14) { Image(systemName:item.0).font(.system(size:18)).frame(width:30).foregroundStyle(Palette.teal); Text(item.1).font(.system(size:14)); Spacer(); Image(systemName:"arrow.up.left").foregroundStyle(Palette.muted) }.padding(18).background(.white.opacity(0.7)).clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Palette.line)) }.buttonStyle(.plain)
            }
            Spacer(minLength:15)
            HStack(spacing:17) {
                Image(systemName:"folder.badge.plus").font(.system(size:27,weight:.light)).foregroundStyle(Palette.teal)
                VStack(alignment:.leading,spacing:5) { Text("Make room for your own work.").font(.system(size:14,weight:.medium)); Text("Add a folder of papers, notes, or projects to your library.").font(.system(size:12)).foregroundStyle(Palette.muted) }
                Spacer(); Button("Add folder") { model.addFolder() }.buttonStyle(SubtleButton()).disabled(model.indexing)
            }.padding(20).background(Palette.teal.opacity(0.045)).clipShape(RoundedRectangle(cornerRadius:12))
        }.frame(maxHeight:.infinity,alignment:.top)
    }
    var emptyState: some View { VStack(spacing:14) { Spacer(); Image(systemName:"doc.text.magnifyingglass").font(.system(size:35,weight:.light)).foregroundStyle(Palette.teal); Text("No files in this view yet.").font(.system(size:20,weight:.medium)); Text("Add a folder in Library, or choose a different file filter.").font(.system(size:13)).foregroundStyle(Palette.muted); Button("Open Library") { model.section = .library }.buttonStyle(SubtleButton()); Spacer() }.frame(maxWidth:.infinity) }
}

struct ResultCard: View {
    @EnvironmentObject var model: DeskModel
    let hit: SearchHit
    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            HStack(spacing:10) {
                Image(systemName:hit.kind == "PDF" ? "doc.richtext" : "doc.text").font(.system(size:21,weight:.light)).foregroundStyle(Palette.teal)
                VStack(alignment:.leading,spacing:3) { Text(hit.title).font(.system(size:14,weight:.semibold)).lineLimit(1); Text(URL(fileURLWithPath:hit.path).deletingLastPathComponent().path.replacingOccurrences(of:FileManager.default.homeDirectoryForCurrentUser.path,with:"~")).font(.system(size:10)).foregroundStyle(Palette.muted).lineLimit(1).truncationMode(.middle) }
                Spacer()
                Text(hit.isSpotlight ? "FILENAME MATCH" : hit.kind + " · " + hit.location).font(.system(size:10,weight:.medium)).foregroundStyle(Palette.teal).padding(.horizontal,9).padding(.vertical,5).background(Palette.teal.opacity(0.07)).clipShape(Capsule())
            }
            Text(hit.text.replacingOccurrences(of:"\n",with:" ")).font(.system(size:12)).lineSpacing(4).foregroundStyle(Palette.muted).lineLimit(3).frame(maxWidth:.infinity,alignment:.leading)
            HStack(spacing:14) { if hit.isSpotlight { Button("Index this folder") { model.addContainingFolder(hit) }.disabled(model.indexing) } else { Button("Read passage") { model.preview = hit } }; Button("Open file") { model.open(hit) }; Button("Show in Finder") { model.reveal(hit) }; Spacer(); if !hit.isSpotlight { Text("Relevance \(Int(max(0,min(1,hit.score))*100))").font(.system(size:10)).foregroundStyle(Palette.muted).help("Relative ranking score, not a confidence percentage.") } }.font(.system(size:11,weight:.medium)).buttonStyle(.plain).foregroundStyle(Palette.teal)
        }.padding(18).background(.white).clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Palette.line))
    }
}

struct AssistantScreen: View {
    @EnvironmentObject var model: DeskModel
    @ObservedObject var voice: VoiceController
    @FocusState var focused: Bool
    @State var confirmClear = false
    var body: some View {
        VStack(spacing:0) {
            HStack(alignment:.top) {
                VStack(alignment:.leading,spacing:6) { Text("Your local assistant.").font(.system(size:29,weight:.medium,design:.rounded)).tracking(-0.7); Text("Think out loud. Keep it on your Mac.").font(.system(size:12)).foregroundStyle(Palette.muted) }
                Spacer()
                Menu { Button("Export conversation…") { model.exportChat() }.disabled(model.messages.isEmpty); Button("Clear conversation…") { confirmClear = true }.disabled(model.generating || model.messages.isEmpty) } label: { Image(systemName:"ellipsis.circle").font(.system(size:20)) }.menuStyle(.borderlessButton).fixedSize()
            }.padding(.horizontal,36).padding(.top,28).padding(.bottom,22)
            HStack(spacing:20) { Toggle("Use my library",isOn:$model.useLibrary).toggleStyle(.switch).help("Retrieve document passages and include sources in the answer."); Toggle("Read replies aloud",isOn:$model.readAloud).toggleStyle(.switch); Spacer(); Text(model.chatModel).font(.system(size:10,design:.monospaced)).foregroundStyle(Palette.muted) }.font(.system(size:11)).controlSize(.mini).padding(.horizontal,36).padding(.bottom,18)
            if model.onlyExamples { HStack { Text("Your personal files aren't indexed yet."); Spacer(); Button("Add folder") { model.addFolder() }.disabled(model.indexing); if let last = model.messages.last(where:{$0.role == "user"}) { Button("Find a file") { model.section = .search; model.query = last.content; model.searchFilenames() } } }.font(.system(size:11)).foregroundStyle(Palette.teal).buttonStyle(.plain).padding(.horizontal,36).padding(.bottom,15) }
            Rectangle().fill(Palette.line).frame(height:1)
            if model.messages.isEmpty { assistantWelcome }
            else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:24) {
                            ForEach(model.messages) { message in MessageView(message:message,voice:voice) }
                            if model.generating { HStack(spacing:8) { ProgressView().controlSize(.mini); Text(model.assistantStatus).font(.system(size:11)).foregroundStyle(Palette.muted); Button("Stop") { model.stopChat() }.buttonStyle(.plain).foregroundStyle(Palette.teal) } }
                            Color.clear.frame(height:1).id("bottom")
                        }.padding(30).padding(.horizontal,6)
                    }.onChange(of:model.messages.last?.content) { proxy.scrollTo("bottom",anchor:.bottom) }.onChange(of:model.messages.count) { proxy.scrollTo("bottom",anchor:.bottom) }
                }
            }
            composer.padding(.horizontal,30).padding(.top,10).padding(.bottom,20)
        }.confirmationDialog("Clear this conversation?",isPresented:$confirmClear) { Button("Clear conversation",role:.destructive) { model.newChat() } } message:{Text("This removes the conversation saved by LocalDesk. Export it first if you want to keep a copy.")}
    }
    var assistantWelcome: some View {
        VStack(spacing:18) {
            Spacer(minLength:12); Orb(size:87,active:voice.recording)
            Text("A little more hands-free.").font(.system(size:25,weight:.medium,design:.rounded)).padding(.top,12)
            Text("Speak a question or type below. Review your transcript,\nthen send it when you’re ready.").font(.system(size:13)).foregroundStyle(Palette.muted).multilineTextAlignment(.center).lineSpacing(5)
            HStack(spacing:9) {
                Button("Explain a concept") { model.draft = "Explain retrieval augmented generation with a simple example."; focused = true }.buttonStyle(SubtleButton())
                Button("Ask my documents") { model.useLibrary = true; model.draft = "How does LocalDesk protect my privacy?"; focused = true }.buttonStyle(SubtleButton())
            }.padding(.top,5); Spacer(minLength:12)
        }.frame(maxWidth:.infinity)
    }
    var composer: some View {
        VStack(alignment:.leading,spacing:10) {
            if voice.recording {
                HStack(spacing:12) { Circle().fill(.red).frame(width:7,height:7); Text("Recording · \(voice.seconds)s / 120s").font(.system(size:12,weight:.medium)); WaveMeter(level:voice.level); Spacer(); Button("Discard") { voice.discard() }.buttonStyle(.plain); Button("Stop & transcribe") { voice.finish(language:model.language) }.buttonStyle(SubtleButton()) }.padding(12).background(.red.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius:10))
            }
            if voice.transcribing { HStack(spacing:9) { ProgressView().controlSize(.mini); Text("Transcribing on your Mac…").font(.system(size:12)).foregroundStyle(Palette.muted) }.padding(9) }
            if voice.speaking { Button { voice.stopSpeaking() } label: { Label("Stop speaking",systemImage:"speaker.slash") }.buttonStyle(SubtleButton()) }
            HStack(alignment:.bottom,spacing:12) {
                Button { if voice.recording { voice.finish(language:model.language) } else { Task { await voice.start(language:model.language) } } } label: { Image(systemName:voice.recording ? "stop.fill" : "mic.fill").font(.system(size:19)).frame(width:40,height:40).foregroundStyle(voice.recording ? .red : Palette.teal).background(voice.recording ? Color.red.opacity(0.1) : Palette.teal.opacity(0.07)).clipShape(Circle()) }.buttonStyle(.plain).disabled(voice.transcribing || model.generating).help("Record a question (up to two minutes)").accessibilityLabel(voice.recording ? "Stop recording" : "Record a question")
                TextField("Ask anything, or tap the microphone…",text:$model.draft,axis:.vertical).lineLimit(1...5).textFieldStyle(.plain).font(.system(size:14)).padding(.vertical,11).focused($focused).disabled(voice.recording || voice.transcribing).accessibilityIdentifier("chatInput")
                if model.generating { Button { model.stopChat() } label: { Image(systemName:"stop.fill").frame(width:20,height:18) }.buttonStyle(PrimaryButton()).help("Stop response") }
                else { Button { model.send() } label: { Image(systemName:"arrow.up").font(.system(size:16,weight:.semibold)).frame(width:20,height:18) }.buttonStyle(PrimaryButton()).disabled(model.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || voice.recording || voice.transcribing).keyboardShortcut(.return,modifiers:.command).help("Send (⌘ Return)").accessibilityLabel("Send message") }
            }.padding(12).background(.white).clipShape(RoundedRectangle(cornerRadius:15)).overlay(RoundedRectangle(cornerRadius:15).stroke(Palette.line))
            HStack { Text(model.useLibrary ? "Answers use retrieved passages. Check the cited sources." : "Local models can make mistakes. Check important details."); Spacer(); Text("⌘ ↵ Send").font(.system(size:10,design:.monospaced)) }.font(.system(size:10)).foregroundStyle(Palette.muted).padding(.horizontal,5)
        }
    }
}
struct WaveMeter: View {
    let level: Float
    var body: some View { HStack(spacing:3) { ForEach(0..<14) { i in Capsule().fill(Palette.teal.opacity(0.65)).frame(width:3,height:CGFloat(4+Double(level)*22*(0.35+abs(sin(Double(i)*1.2)))) ) } }.frame(height:28) }
}
struct MessageView: View {
    @EnvironmentObject var model: DeskModel
    let message: ChatMessage
    @ObservedObject var voice: VoiceController
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:7) { Image(systemName:message.role == "user" ? "person.crop.circle" : "sparkle"); Text(message.role == "user" ? "YOU" : "LOCALDESK").tracking(1.5); Spacer(); if !message.content.isEmpty { Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(message.content,forType:.string) } label:{ Image(systemName:"doc.on.doc") }.help("Copy message"); if message.role == "assistant" { Button { voice.speak(message.content,language:model.language) } label:{ Image(systemName:"speaker.wave.2") }.help("Read aloud") } } }.font(.system(size:10,weight:.bold)).foregroundStyle(message.role == "user" ? Palette.muted : Palette.teal).buttonStyle(.plain)
            if !message.content.isEmpty { Text(.init(message.content)).textSelection(.enabled).font(.system(size:14)).lineSpacing(6).frame(maxWidth:.infinity,alignment:.leading) }
            if !message.sources.isEmpty { VStack(alignment:.leading,spacing:6) { Text("RETRIEVED SOURCES · verify claims in the original").font(.system(size:9,weight:.bold)).tracking(0.7).foregroundStyle(Palette.muted); ForEach(Array(message.sources.enumerated()),id:\.element.id) { i,hit in Button { model.preview = hit } label: { HStack(spacing:9) { Text("[\(i+1)]").font(.system(size:11,weight:.semibold,design:.monospaced)); Text(hit.title).lineLimit(1); Text(hit.page > 0 ? "p. \(hit.page)" : "").foregroundStyle(Palette.muted); Spacer(); Image(systemName:"arrow.up.right") }.font(.system(size:11)).padding(9).background(.white.opacity(0.8)).clipShape(RoundedRectangle(cornerRadius:7)) }.buttonStyle(.plain) } }.padding(.top,5) }
        }.padding(18).background(message.role == "user" ? Palette.teal.opacity(0.04) : .clear).clipShape(RoundedRectangle(cornerRadius:12))
    }
}

struct LibraryScreen: View {
    @EnvironmentObject var model: DeskModel
    @State var removing: SourceFolder?
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:23) {
                HStack { VStack(alignment:.leading,spacing:8) { Text("A library of your own.").font(.system(size:31,weight:.medium,design:.rounded)).tracking(-0.8); Text("Choose what LocalDesk can read. Originals stay where they are.").font(.system(size:13)).foregroundStyle(Palette.muted) }; Spacer(); Button { model.addFolder() } label:{Label("Add folder",systemImage:"plus")}.buttonStyle(PrimaryButton()).disabled(model.indexing) }
                HStack(spacing:14) { stat("\(model.stats.files)","INDEXED FILES","doc.on.doc"); stat("\(model.stats.chunks)","SEARCHABLE PASSAGES","text.alignleft"); stat("\(model.folders.count)","CONNECTED FOLDERS","folder") }
                HStack { Text("CONNECTED FOLDERS").font(.system(size:10,weight:.bold)).tracking(1.4).foregroundStyle(Palette.muted); Spacer(); if model.indexing { Button("Stop indexing") { model.cancelIndex() }.buttonStyle(SubtleButton()) } else { Button { model.refresh() } label:{Label("Refresh library",systemImage:"arrow.clockwise")}.buttonStyle(SubtleButton()).disabled(model.folders.isEmpty) } }
                Toggle("Refresh changed files automatically every 5 minutes",isOn:$model.autoRefresh).font(.system(size:12)).toggleStyle(.switch).controlSize(.mini)
                if model.indexing { HStack(spacing:12) { ProgressView().controlSize(.small); Text(model.indexProgress).font(.system(size:12)).lineLimit(2) }.padding(17).frame(maxWidth:.infinity,alignment:.leading).background(Palette.teal.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius:10)) }
                if model.folders.isEmpty { Text("Add your first folder to make its contents searchable.").font(.system(size:14)).foregroundStyle(Palette.muted).padding(.vertical,25) }
                ForEach(model.folders) { folder in
                    HStack(spacing:15) { Image(systemName:"folder.fill").font(.system(size:26)).foregroundStyle(Palette.teal.opacity(0.7)); VStack(alignment:.leading,spacing:5) { HStack { Text(folder.name).font(.system(size:14,weight:.semibold)); if folder.path.hasPrefix(Paths.support.path) { Text("EXAMPLE").font(.system(size:8,weight:.bold)).padding(4).background(Palette.teal.opacity(0.07)).clipShape(RoundedRectangle(cornerRadius:4)) } }; Text(folder.path).font(.system(size:10)).foregroundStyle(Palette.muted).lineLimit(1).truncationMode(.middle) }; Spacer(); Text("\(model.stats.perFolder[folder.path] ?? 0) files").font(.system(size:11)).foregroundStyle(Palette.muted); Button { NSWorkspace.shared.open(URL(fileURLWithPath:folder.path)) } label:{Image(systemName:"arrow.up.right")}.help("Open folder"); Button { removing = folder } label:{Image(systemName:"minus.circle")}.help("Remove from library").disabled(model.indexing) }.buttonStyle(.plain).padding(19).background(.white).clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Palette.line))
                }
                if !model.indexReport.isEmpty { Label(model.indexReport,systemImage:"checkmark.circle").font(.system(size:12)).foregroundStyle(Palette.teal) }
                if !model.indexNotes.isEmpty { DisclosureGroup("Indexing notes (\(model.indexNotes.count))") { VStack(alignment:.leading,spacing:7) { ForEach(Array(model.indexNotes.prefix(100).enumerated()),id:\.offset) { _,note in Text(note).font(.system(size:11)).textSelection(.enabled) } }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,10) }.font(.system(size:12)).padding(15).background(.white).clipShape(RoundedRectangle(cornerRadius:10)) }
                VStack(alignment:.leading,spacing:10) {
                    Label("A few things to know",systemImage:"info.circle").font(.system(size:13,weight:.semibold))
                    Text("PDF, DOCX, RTF, Markdown, text, and common code files. Scanned PDFs need OCR. Hidden files, symlinks, app packages, and dependency folders are skipped. Files over 20 MB are skipped; scans are limited to 3,000 files per folder and 180 passages per file.").font(.system(size:12)).lineSpacing(5).foregroundStyle(Palette.muted)
                    Text("Click Refresh after editing or moving files. Removing a folder deletes its search index, while keeping your original files. Avoid adding folders with secrets or credentials.").font(.system(size:12)).lineSpacing(5).foregroundStyle(Palette.muted)
                }.padding(20).background(Palette.teal.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius:12))
            }.padding(36)
        }.confirmationDialog("Remove \(removing?.name ?? "folder") from LocalDesk?",isPresented:Binding(get:{removing != nil},set:{if !$0 { removing = nil }})) { Button("Remove index",role:.destructive) { if let folder = removing { model.removeFolder(folder) }; removing = nil } } message:{Text("The original files will stay on your Mac.")}
    }
    func stat(_ number: String,_ label: String,_ icon: String) -> some View { VStack(alignment:.leading,spacing:14) { HStack { Image(systemName:icon).foregroundStyle(Palette.teal); Spacer(); Text(number).font(.system(size:30,weight:.light,design:.rounded)) }; Text(label).font(.system(size:9,weight:.bold)).tracking(1.2).foregroundStyle(Palette.muted) }.padding(20).frame(maxWidth:.infinity).background(.white).clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Palette.line)) }
}

struct SettingsScreen: View {
    @EnvironmentObject var model: DeskModel
    @ObservedObject var voice: VoiceController
    @State var copied = false
    var body: some View {
        ScrollView { VStack(alignment:.leading,spacing:23) {
            VStack(alignment:.leading,spacing:8) { Text("Made for this Mac.").font(.system(size:31,weight:.medium,design:.rounded)).tracking(-0.8); Text("Apple M3 · 16 GB memory · Local inference").font(.system(size:13)).foregroundStyle(Palette.muted) }
            settingsCard("OLLAMA CONNECTION") {
                HStack { Label(model.online ? "Connected to 127.0.0.1:11434" : "Ollama is offline",systemImage:model.online ? "checkmark.circle.fill" : "exclamationmark.circle").foregroundStyle(model.online ? Palette.teal : .orange); Spacer(); Button("Start Ollama") { model.startOllama() }.buttonStyle(SubtleButton()); Button("Check") { Task { await model.checkConnection() } }.buttonStyle(SubtleButton()).disabled(model.checking) }.font(.system(size:12))
                Text("Only the loopback address is used. LocalDesk has no cloud endpoints, analytics, or API keys.").font(.system(size:11)).foregroundStyle(Palette.muted)
            }
            settingsCard("CHAT MODEL") {
                Picker("Installed model",selection:$model.chatModel) { if !model.availableModels.contains(model.chatModel) { Text(model.chatModel + " (unavailable)").tag(model.chatModel) }; ForEach(model.availableModels.filter{!$0.contains("embed")},id:\.self) { Text($0).tag($0) } }.font(.system(size:12))
                Text("qwen2.5:3b is the responsive everyday option for this fanless Mac. qwen3.5:9b gives a larger model at the cost of more memory and slower replies. Context is capped at 8,192 tokens.").font(.system(size:12)).foregroundStyle(Palette.muted).lineSpacing(4)
            }
            settingsCard("SEARCH ENGINE") {
                HStack { Label("nomic-embed-text",systemImage:"point.3.connected.trianglepath.dotted"); Spacer(); Text(model.embeddingReady ? "Installed" : "Missing").foregroundStyle(model.embeddingReady ? Palette.teal : .orange) }.font(.system(size:13))
                Text("Semantic similarity + keyword matching, with the strongest passage per file. English queries work best with this embedding model. Exact words can help with other languages.").font(.system(size:12)).foregroundStyle(Palette.muted).lineSpacing(4)
                if !model.embeddingReady { command("ollama pull nomic-embed-text") }
            }
            settingsCard("VOICE ENGINE") {
                HStack { Label("Whisper base · multilingual · on device",systemImage:"waveform"); Spacer(); Text(VoiceController.ready ? "Ready" : "Missing files").foregroundStyle(VoiceController.ready ? Palette.teal : .orange) }.font(.system(size:13))
                Picker("Speech language",selection:$model.language) { Text("English").tag("en"); Text("Italiano").tag("it"); Text("Português").tag("pt"); Text("Detect automatically").tag("auto") }.font(.system(size:12)).disabled(voice.recording || voice.transcribing)
                Toggle("Read replies aloud by default",isOn:$model.readAloud).font(.system(size:12))
                HStack { Button("Test voice") { voice.speak(model.language == "it" ? "Ciao, sono LocalDesk. La tua voce rimane sul tuo Mac." : model.language == "pt" ? "Olá, sou o LocalDesk. A sua voz fica no seu Mac." : "Hello, I’m LocalDesk. Your voice stays on your Mac.",language:model.language) }.buttonStyle(SubtleButton()); if voice.speaking { Button("Stop") { voice.stopSpeaking() }.buttonStyle(SubtleButton()) }; Button("Microphone settings") { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!) }.buttonStyle(SubtleButton()) }
                Text("Click to record, click to stop, review the transcript, then Send. Recordings are limited to two minutes and deleted after transcription. macOS supplies spoken replies using installed system voices.").font(.system(size:12)).foregroundStyle(Palette.muted).lineSpacing(4)
            }
            settingsCard("YOUR LOCAL DATA") {
                Text("Your folder list, index, and current conversation are saved in Library/Application Support/LocalDesk. Your conversation is retained between launches until you clear it in Assistant. Indexes and history are stored as ordinary local files, protected by your Mac account and disk settings.").font(.system(size:12)).foregroundStyle(Palette.muted).lineSpacing(4)
                HStack { Button("Open data folder") { NSWorkspace.shared.open(Paths.support) }.buttonStyle(SubtleButton()); Button("Open source project") { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Developer/LocalDesk")) }.buttonStyle(SubtleButton()) }
            }
            Text("LocalDesk 1.0 · Built for your Mac · ⌃⌥Space to open from anywhere").font(.system(size:11)).foregroundStyle(Palette.muted)
        }.padding(36) }
    }
    func settingsCard<Content: View>(_ title: String,@ViewBuilder content: () -> Content) -> some View { VStack(alignment:.leading,spacing:15) { Text(title).font(.system(size:10,weight:.bold)).tracking(1.4).foregroundStyle(Palette.muted); content() }.padding(22).frame(maxWidth:.infinity,alignment:.leading).background(.white).clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Palette.line)) }
    func command(_ text: String) -> some View { HStack { Text(text).font(.system(size:12,design:.monospaced)); Spacer(); Button("Copy command") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text,forType:.string) }.buttonStyle(SubtleButton()) } }
}

struct PreviewSheet: View {
    @EnvironmentObject var model: DeskModel
    @Environment(\.dismiss) var dismiss
    let hit: SearchHit
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack { VStack(alignment:.leading,spacing:5) { Text(hit.title).font(.system(size:20,weight:.semibold)); Text(hit.path).font(.system(size:10)).foregroundStyle(Palette.muted).textSelection(.enabled) }; Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
            HStack { Text(hit.location).font(.system(size:11,weight:.semibold)).foregroundStyle(Palette.teal); Spacer(); Button("Open original") { model.open(hit) }; Button("Show in Finder") { model.reveal(hit) } }.buttonStyle(SubtleButton())
            if hit.kind == "PDF", FileManager.default.fileExists(atPath:hit.path) { NativePDF(path:hit.path,page:hit.page).frame(minHeight:380) }
            else { ScrollView { Text(hit.text).font(.system(size:14)).lineSpacing(6).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(20) }.background(.white).clipShape(RoundedRectangle(cornerRadius:10)) }
            Text("This is the indexed passage. Refresh your library if the original has changed.").font(.system(size:11)).foregroundStyle(Palette.muted)
        }.padding(26).frame(width:800,height:620).background(Palette.paper).foregroundStyle(Palette.ink)
    }
}
struct NativePDF: NSViewRepresentable {
    let path: String; let page: Int
    func makeNSView(context:Context) -> PDFView { let v = PDFView(); v.autoScales = true; v.document = PDFDocument(url:URL(fileURLWithPath:path)); if let p = v.document?.page(at:max(0,page-1)) { v.go(to:p) }; return v }
    func updateNSView(_ view:PDFView,context:Context) { }
}
struct HelpSheet: View {
    @Environment(\.dismiss) var dismiss
    var body: some View { VStack(alignment:.leading,spacing:20) {
        HStack { Text("Meet LocalDesk.").font(.system(size:28,weight:.medium,design:.rounded)); Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
        Text("1. Add a folder in Library. Wait for indexing to finish.\n2. Search using a thought, topic, or a few exact words.\n3. Open a passage to inspect the original evidence.\n4. In Assistant, enable Use my library to ask about your documents.\n5. Tap the microphone, speak, stop, review, and Send.").font(.system(size:14)).lineSpacing(12)
        Divider()
        Text("⌃⌥Space  Open LocalDesk from any app\n⌘1  Search    ⌘2  Assistant    ⌘3  Library    ⌘4  Settings\n⌘Return  Search or send a message\n⌘Q  Quit completely (including the menu bar item)").font(.system(size:12,design:.monospaced)).lineSpacing(9)
        Text("Keep Ollama running. Refresh Library after editing files. Use Settings to choose a model or speech language. LocalDesk does not execute generated commands. Generated answers can be wrong; check cited passages.").font(.system(size:12)).foregroundStyle(Palette.muted).lineSpacing(5)
    }.padding(32).frame(width:620).background(Palette.paper).foregroundStyle(Palette.ink) }
}
