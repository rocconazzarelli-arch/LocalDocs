import Foundation
import AppKit
import CoreText
import Darwin

@main struct SimpleIntegration {
    static func expect(_ condition:Bool,_ message:String) throws { guard condition else { throw DeskError.message("TEST FAILED: "+message) }; print("PASS: "+message) }
    @MainActor static func main() async throws {
        setbuf(stdout,nil)
        let fm = FileManager.default
        let nonce = "OrchideaLocalDesk" + UUID().uuidString.replacingOccurrences(of:"-",with:"")
        let folder = fm.homeDirectoryForCurrentUser.appendingPathComponent("Documents/LocalDesk-verifica-\(UUID().uuidString)")
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:folder) }
        for i in 0..<31 { try "Documento di prova generato per la verifica della ricerca.".write(to:folder.appendingPathComponent("\(nonce)-\(i).txt"),atomically:true,encoding:.utf8) }
        let content = folder.appendingPathComponent("Appunti.txt")
        try "Questo documento contiene \(nonce) e la frase campione di botanica. La fotosintesi usa la luce del sole. Il caffè viene coltivato in climi tropicali.".write(to:content,atomically:true,encoding:.utf8)
        let word = folder.appendingPathComponent("Relazione.docx")
        let attributed = NSAttributedString(string:"Relazione di verifica. Questo file Word contiene \(nonce).")
        try attributed.data(from:NSRange(location:0,length:attributed.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.officeOpenXML]).write(to:word)
        let pdf = folder.appendingPathComponent("Biologia.pdf")
        var bounds = CGRect(x:0,y:0,width:600,height:800)
        let context = CGContext(consumer:CGDataConsumer(url:pdf as CFURL)!,mediaBox:&bounds,nil)!
        for line in ["Introduzione al documento di prova.","\(nonce) La fotosintesi avviene nelle foglie delle piante."] {
            context.beginPDFPage(nil); context.textPosition = CGPoint(x:25,y:700); CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string:line,attributes:[.font:NSFont.systemFont(ofSize:8)])),context); context.endPDFPage()
        }; context.closePDF()
        let importer = Process(); importer.executableURL = URL(fileURLWithPath:"/usr/bin/mdimport"); importer.arguments = ["-i",folder.path]; importer.standardOutput = FileHandle.nullDevice; importer.standardError = FileHandle.nullDevice; try importer.run(); importer.waitUntilExit()
        var found:[FoundDocument] = []
        for _ in 0..<30 {
            found = try await MacDocumentSearch.search(nonce,onlyIn:folder)
            if found.count == 34 { break }; try await Task.sleep(for:.seconds(1))
        }
        try expect(found.count == 34,"All 34 matching documents returned without a result cap (got \(found.count))")
        try expect(found.contains{$0.path == content.path},"Search matches text inside a file whose name does not contain the query")
        try expect(found.contains{$0.path == pdf.path},"Search matches text inside a PDF")
        try expect(found.contains{$0.path == word.path},"Search matches text inside a Word DOCX document")
        let global = try await MacDocumentSearch.search(nonce)
        try expect(Set(global.map(\.path)) == Set(found.map(\.path)),"Whole-Mac search returns every matching test document")
        let accents = try await MacDocumentSearch.search(nonce + " CAFFE",onlyIn:folder)
        try expect(accents.count == 1 && accents[0].path == content.path,"Search handles uppercase and accented Italian text")
        let conjunction = try await MacDocumentSearch.search(nonce + " botanica",onlyIn:folder)
        try expect(conjunction.count == 1 && conjunction[0].path == content.path,"All query terms are required across filename and document text")
        let phrase = try await MacDocumentSearch.search("\"campione di botanica\"",onlyIn:folder)
        try expect(phrase.count == 1 && phrase[0].path == content.path,"A phrase, including quoted text, is searched by its significant words")
        if let doc = found.first(where:{$0.path == pdf.path}) {
            let excerpt = await ExcerptLoader.shared.excerpt(doc,query:nonce)
            try expect(excerpt.page == 2 && excerpt.text.contains(nonce),"Result excerpt identifies the matching PDF page")
        }
        let empty = try await MacDocumentSearch.search("Assente" + UUID().uuidString,onlyIn:folder)
        try expect(empty.isEmpty,"Unmatched query returns no documents")
        try expect(!MacDocumentSearch.visibleDocument("/System/Library/file.txt") && !MacDocumentSearch.visibleDocument("/Users/test/.ssh/config") && MacDocumentSearch.visibleDocument("/Users/test/Documents/Contratto.pdf"),"System internals and hidden files are excluded; user documents are included")
        let unindexed = folder.appendingPathComponent("Cartella.noindex")
        try fm.createDirectory(at:unindexed,withIntermediateDirectories:true)
        try fm.copyItem(at:content,to:unindexed.appendingPathComponent("Testo.txt"))
        try fm.copyItem(at:pdf,to:unindexed.appendingPathComponent("Pagine.pdf"))
        try fm.copyItem(at:word,to:unindexed.appendingPathComponent("Documento.docx"))
        try "Formato non testuale".write(to:unindexed.appendingPathComponent(nonce+".custom"),atomically:true,encoding:.utf8)
        let entries = try FolderBrowser.list(unindexed)
        try expect(entries.count == 4,"Folder browsing shows every file, including unknown formats, without Spotlight")
        let coldStart = Date()
        let arrivals = ResultArrivals()
        let direct = try await FolderBrowser.search(nonce,in:unindexed,results: { batch in await arrivals.add(batch) }) { _,_ in }
        let coldDuration = Date().timeIntervalSince(coldStart)
        try expect(direct.count == 4,"Direct search finds text, PDF, Word, and filename matches in a non-indexed folder")
        let streamed = await arrivals.paths
        try expect(Set(streamed) == Set(direct.map(\.path)),"Incremental results contain all final matches without duplicates")
        let warmStart = Date()
        let warm = try await FolderBrowser.search(nonce,in:unindexed) { _,_ in }
        let warmDuration = Date().timeIntervalSince(warmStart)
        try expect(Set(warm.map(\.path)) == Set(direct.map(\.path)),"Cached text preserves complete results")
        print(String(format:"TIMING: folder cold %.3f s; cached %.3f s",coldDuration,warmDuration))
        let changed = unindexed.appendingPathComponent("Testo.txt")
        try "Il contenuto ora contiene una parola completamente diversa: girasoleAggiornato.".write(to:changed,atomically:true,encoding:.utf8)
        let updated = try await FolderBrowser.search("girasoleAggiornato",in:unindexed) { _,_ in }
        try expect(updated.map(\.path) == [changed.path],"Modified file invalidates cached text")
        let nameStart = Date()
        let names = try await MacDocumentSearch.search(nonce,onlyIn:folder,namesOnly:true)
        print(String(format:"TIMING: first indexed filename results %.3f s",Date().timeIntervalSince(nameStart)))
        try expect(names.count == 31,"Fast filename search supplies early matches")
        let cancelled = Task { try await FolderBrowser.search(nonce,in:unindexed) { _,_ in } }; cancelled.cancel()
        do { _ = try await cancelled.value; throw DeskError.message("Cancellation was ignored") } catch is CancellationError { print("PASS: Direct folder search supports cancellation") }
        let previousFolder = UserDefaults.standard.string(forKey:"lastBrowsedFolder")
        defer { UserDefaults.standard.set(previousFolder,forKey:"lastBrowsedFolder") }
        let model = SimpleSearchModel()
        try await Task.sleep(for:.milliseconds(50))
        model.showFolder(unindexed)
        while model.loadingFolder { try await Task.sleep(for:.milliseconds(10)) }
        model.query = nonce; model.queryChanged()
        try await Task.sleep(for:.milliseconds(40))
        model.query = "girasoleAggiornato"; model.queryChanged()
        for _ in 0..<300 {
            if model.searched && !model.searching { break }
            try await Task.sleep(for:.milliseconds(10))
        }
        try expect(model.completedQuery == "girasoleAggiornato" && model.documents.map(\.path) == [changed.path],"Typing starts search automatically and only the latest query wins")
        model.query = ""; model.queryChanged()
        try expect(model.documents.isEmpty && !model.searching && !model.searched,"Clearing input immediately cancels search and removes results")
        print("ALL SIMPLE SEARCH CHECKS PASSED")
    }
}

actor ResultArrivals {
    var paths:[String] = []
    func add(_ documents:[FoundDocument]) { paths.append(contentsOf:documents.map(\.path)) }
}
