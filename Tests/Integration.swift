import Foundation
import AppKit
import CoreText
import PDFKit

actor Tokens {
    var text = ""
    func append(_ token:String) { text += token }
    func value() -> String { text }
}
@main struct Integration {
    static func expect(_ condition:Bool,_ message:String) throws { if !condition { throw DeskError.message("TEST FAILED: " + message) }; print("PASS: " + message) }
    @MainActor static func main() async throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("LocalDesk-tests-\(UUID().uuidString)")
        let folder = temp.appendingPathComponent("Fixtures")
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:temp) }
        let privacy = folder.appendingPathComponent("Privacy.md")
        try "All documents and conversations are confidential. Personal files remain on this computer. No private information is sent to cloud servers. Local processing protects your data and privacy.".write(to:privacy,atomically:true,encoding:.utf8)
        try "Research experiments compare language models using accuracy, latency, memory usage, and energy measurements. Keep the dataset and prompts consistent across evaluation runs.".write(to:folder.appendingPathComponent("Research.txt"),atomically:true,encoding:.utf8)
        try "Hidden credentials should never be indexed.".write(to:folder.appendingPathComponent(".secret.txt"),atomically:true,encoding:.utf8)
        let dependencies = folder.appendingPathComponent("node_modules"); try fm.createDirectory(at:dependencies,withIntermediateDirectories:true)
        try "This dependency should never be indexed.".write(to:dependencies.appendingPathComponent("dependency.txt"),atomically:true,encoding:.utf8)
        try fm.createSymbolicLink(at:folder.appendingPathComponent("linked.txt"),withDestinationURL:privacy)
        let attributed = NSAttributedString(string:"The meeting discussed project milestones and a weekly review of completed engineering work.")
        let docx = try attributed.data(from:NSRange(location:0,length:attributed.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.officeOpenXML])
        try docx.write(to:folder.appendingPathComponent("Meeting.docx"))
        let pdfURL = folder.appendingPathComponent("Biology.pdf")
        var box = CGRect(x:0,y:0,width:600,height:800)
        let context = CGContext(consumer:CGDataConsumer(url:pdfURL as CFURL)!,mediaBox:&box,nil)!
        for text in ["Ocean tides are driven primarily by the gravitational pull of the moon and sun.","Photosynthesis in plants uses chlorophyll to turn sunlight, water and carbon dioxide into sugars and oxygen."] {
            context.beginPDFPage(nil); context.textPosition = CGPoint(x:35,y:720)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[.font:NSFont.systemFont(ofSize:9)]))
            CTLineDraw(line,context); context.endPDFPage()
        }; context.closePDF()
        let extracted = try SearchEngine.extract(pdfURL)
        try expect(extracted.count == 2 && extracted[1].page == 2 && extracted[1].text.contains("chlorophyll"),"PDF text extraction preserves page numbers")
        let word = try SearchEngine.extract(folder.appendingPathComponent("Meeting.docx"))
        try expect(word.first?.text.contains("milestones") == true,"Word DOCX extraction")
        let engine = try SearchEngine(database:temp.appendingPathComponent("test.sqlite"))
        let report = try await engine.index(folders:[SourceFolder(path:folder.path)]) { _ in }
        try expect(report.indexed == 4,"Index four documents; skip hidden files, dependencies, and symlinks")
        let stats = try await engine.stats(); try expect(stats.files == 4 && stats.chunks == 5,"Persistent file and passage counts")
        let hits = try await engine.search("data confidentiality and keeping information on my computer")
        try expect(hits.first?.title == "Privacy.md","Semantic query ranks the relevant document first")
        let pdfHits = try await engine.search("chlorophyll photosynthesis sunlight",kind:"PDFs")
        try expect(pdfHits.count == 1 && pdfHits[0].page == 2,"PDF filter and best matching page")
        let grounded = Tokens()
        try await OllamaClient.chat(model:"qwen2.5:3b",messages:[["role":"system","content":ChatPrompt.system(context:pdfHits,retrieve:true)],["role":"user","content":"What does photosynthesis use to produce sugars? Include a source citation."]]) { token in await grounded.append(token) }
        let groundedAnswer = await grounded.value()
        try expect(groundedAnswer.contains("[1]") && groundedAnswer.lowercased().contains("sunlight"),"Document answer uses retrieved evidence and a numbered citation: \(groundedAnswer)")
        try expect(FilenameSearch.keywords("I would like to retrieve my rent contract in Milan").contains("contract"),"Filename queries remove conversational filler")
        let filenames = try await FilenameSearch.search("LocalDesk")
        try expect(filenames.allSatisfy{$0.isSpotlight && !$0.path.contains("/Library/") && !$0.path.contains(".app/")},"Spotlight returns labeled filename matches outside private app data")
        let repeatReport = try await engine.index(folders:[SourceFolder(path:folder.path)]) { _ in }
        try expect(repeatReport.unchanged == 4 && repeatReport.indexed == 0,"Unchanged files reuse embeddings")
        try "Updated privacy rules require local storage with no network uploads. Keep every personal document private on the computer.".write(to:privacy,atomically:true,encoding:.utf8)
        let update = try await engine.index(folders:[SourceFolder(path:folder.path)]) { _ in }
        try expect(update.indexed == 1 && update.unchanged == 3,"Incremental indexing updates only changed files")
        try fm.removeItem(at:folder.appendingPathComponent("Research.txt"))
        let removal = try await engine.index(folders:[SourceFolder(path:folder.path)]) { _ in }
        try expect(removal.deleted == 1,"Deleted files are pruned on refresh")
        let reopened = try SearchEngine(database:temp.appendingPathComponent("test.sqlite"))
        let reopenedStats = try await reopened.stats(); try expect(reopenedStats.files == 3,"Index survives reopening")
        try await engine.remove(folder:folder.path)
        let empty = try await engine.stats(); try expect(empty.files == 0 && empty.chunks == 0,"Removing a folder deletes its index and passages")
        try expect(fm.fileExists(atPath:privacy.path),"Removing an index preserves original documents")
        let tokens = Tokens()
        try await OllamaClient.chat(model:"qwen2.5:3b",messages:[["role":"user","content":"Reply with the exact words: LocalDesk is ready"]]) { token in await tokens.append(token) }
        let answer = await tokens.value(); try expect(answer.lowercased().contains("localdesk"),"Ollama streaming chat returns a real answer: \(answer)")
        let wav = URL(fileURLWithPath:"/tmp/localdesk-voice-test.wav")
        if fm.fileExists(atPath:wav.path) {
            let binary = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/LocalDocs.app/Contents/Resources/bin/whisper-cli")
            let transcript = try VoiceController.transcribe(wav,binary:binary,language:"en")
            try expect(transcript.lowercased().contains("research") && transcript.lowercased().contains("private"),"Bundled offline Whisper transcribes synthesized speech: \(transcript)")
        } else { throw DeskError.message("Voice fixture missing; generate it using the commands in README.") }
        print("ALL INTEGRATION CHECKS PASSED")
    }
}
