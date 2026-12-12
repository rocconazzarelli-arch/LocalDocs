import SwiftUI
import AppKit
import Carbon

@main struct LocalDocsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject var model = SimpleSearchModel()
    var body: some Scene {
        WindowGroup("LocalDocs",id:"main") { SimpleSearchView(voice:model.voice).environmentObject(model).environmentObject(delegate.shortcut).onAppear { delegate.model = model }.background(WindowCapture { delegate.adopt($0) }) }.defaultSize(width:940,height:710).windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing:.newItem) { Button("Cerca") { delegate.show(); NotificationCenter.default.post(name:.focusLocalDeskSearch,object:nil) }.keyboardShortcut("f"); Button("Seleziona ricerca") { delegate.show(); NotificationCenter.default.post(name:.focusLocalDeskSearch,object:nil) }.keyboardShortcut("l") }
            CommandGroup(replacing:.help) { Button("Informazioni su LocalDocs") { model.help = true } }
        }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var model: SimpleSearchModel?
    var statusItem: NSStatusItem?
    let shortcut = DesktopShortcut()
    var mainWindow: NSWindow?
    var isVerifying:Bool { CommandLine.arguments.contains("--verify-search") || CommandLine.arguments.contains("--verify-folder") }
    func adopt(_ window:NSWindow) { mainWindow = window; window.delegate = self; if isVerifying { window.orderOut(nil) } }
    func applicationDidFinishLaunching(_ notification:Notification) {
        if let index = CommandLine.arguments.firstIndex(of:"--verify-search"),CommandLine.arguments.indices.contains(index+1) {
            NSApp.setActivationPolicy(.prohibited)
            let query = CommandLine.arguments[index+1]
            Task {
                var report:[String:Any] = [:]
                do {
                    let raw = try await Task.detached { try MacDocumentSearch.indexedPaths(query) }.value
                    let documents = try await MacDocumentSearch.search(query)
                    report = ["indexedMatches":raw.count,"rawPaths":raw,"documents":documents.map(\.path),"count":documents.count,"readableMatches":raw.filter{FileManager.default.isReadableFile(atPath:$0)}.count,"accessibility":shortcut.permissionGranted]
                } catch { report = ["error":error.localizedDescription] }
                self.saveVerification(report)
                NSApp.terminate(nil)
            }
            return
        }
        if let index = CommandLine.arguments.firstIndex(of:"--verify-folder"),CommandLine.arguments.indices.contains(index+1) {
            NSApp.setActivationPolicy(.prohibited)
            let folder = URL(fileURLWithPath:CommandLine.arguments[index+1])
            Task {
                var report:[String:Any] = [:]
                do {
                    let entries = try await Task.detached { try FolderBrowser.list(folder) }.value
                    report = ["folder":folder.path,"count":entries.count,"entries":entries.map{["name":$0.name,"folder":$0.directory] as [String:Any]},"accessibility":shortcut.permissionGranted]
                    if let searchIndex = CommandLine.arguments.firstIndex(of:"--query"),CommandLine.arguments.indices.contains(searchIndex+1) {
                        let found = try await FolderBrowser.search(CommandLine.arguments[searchIndex+1],in:folder) { _,_ in }
                        report["matchedDocuments"] = found.map(\.path); report["matchedCount"] = found.count
                    }
                } catch { report = ["error":error.localizedDescription] }
                self.saveVerification(report); NSApp.terminate(nil)
            }
            return
        }
        NSApp.setActivationPolicy(.regular)
        statusItem = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        statusItem?.button?.image = NSImage(systemSymbolName:"doc.text.magnifyingglass",accessibilityDescription:"LocalDocs")
        let menu = NSMenu()
        for (title,selector,key) in [("Apri LocalDocs",#selector(search),""),("Detta una ricerca",#selector(assistant),""),("Attiva Spazio dalla Scrivania…",#selector(enableDesktopSpace),"")] { let item = NSMenuItem(title:title,action:selector,keyEquivalent:key); item.target = self; menu.addItem(item) }
        menu.addItem(.separator()); let quit = NSMenuItem(title:"Esci da LocalDocs",action:#selector(quit),keyEquivalent:"q"); quit.target = self; menu.addItem(quit); statusItem?.menu = menu
        shortcut.onOpen = { [weak self] in self?.search() }; shortcut.start()
        show()
        NSApp.windows.first(where:{$0.canBecomeMain})?.delegate = self
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { false }
    private func saveVerification(_ report:[String:Any]) {
        do {
            try Paths.prepare()
            let directory = Paths.support.appendingPathComponent("Diagnostics.noindex",isDirectory:true)
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:directory.appendingPathComponent("verification.json"),options:.atomic)
        } catch { NSLog("LocalDocs verification: %@",error.localizedDescription) }
    }
    func applicationWillTerminate(_ notification:Notification) { shortcut.stop() }
    func windowShouldClose(_ sender:NSWindow) -> Bool { sender.orderOut(nil); return false }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool { show(); return true }
    @objc func show() { NSApp.activate(ignoringOtherApps:true); if let window = mainWindow ?? NSApp.windows.first(where:{$0.canBecomeMain}) { window.deminiaturize(nil); window.makeKeyAndOrderFront(nil) } }
    @objc func search() { show(); NotificationCenter.default.post(name:.focusLocalDeskSearch,object:nil) }
    @objc func assistant() { show(); if let model { Task { await model.voice.start(language:model.language) } } }
    @objc func enableDesktopSpace() { shortcut.requestPermission() }
    @objc func quit() { model?.voice.discard(); model?.voice.stopSpeaking(); NSApp.terminate(nil) }
}

private struct WindowCapture:NSViewRepresentable {
    var receive:(NSWindow)->Void
    final class Reader:NSView {
        var receive:((NSWindow)->Void)?
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if let window { DispatchQueue.main.async { [weak self] in self?.receive?(window) } } }
    }
    func makeNSView(context:Context)->Reader { let view = Reader(); view.receive = receive; return view }
    func updateNSView(_ view:Reader,context:Context) { view.receive = receive }
}
