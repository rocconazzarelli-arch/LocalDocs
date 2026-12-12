import Foundation
import AppKit

// Reuse extracted text across queries; a changed file gets a new cache key.
// NSCache releases memory under pressure and has a fixed total cost limit.
enum DocumentTextCache {
    private static let cache: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()
    static func text(_ url: URL, modified: Date, size: Int) throws -> String {
        let key = "\(url.path)|\(modified.timeIntervalSince1970)|\(size)" as NSString
        if let value = cache.object(forKey: key) { return value as String }
        let text = try SearchEngine.extract(url).map(\.text).joined(separator: "\n")
        cache.setObject(text as NSString, forKey: key, cost: text.utf8.count)
        return text
    }
}

enum FolderAccess {
    private static var file:URL { Paths.support.appendingPathComponent("folder-access.plist") }
    static func restore() -> [URL] {
        guard let data = try? Data(contentsOf:file),let bookmarks = try? PropertyListDecoder().decode([Data].self,from:data) else { return [] }
        return bookmarks.compactMap { bookmark in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData:bookmark,options:[.withSecurityScope,.withoutUI,.withoutMounting],relativeTo:nil,bookmarkDataIsStale:&stale),url.startAccessingSecurityScopedResource() else { return nil }
            return url
        }
    }
    static func save(_ urls:[URL]) throws {
        try Paths.prepare()
        var seen = Set<String>()
        let bookmarks = try urls.filter{seen.insert($0.path).inserted}.map { try $0.bookmarkData(options:.withSecurityScope,includingResourceValuesForKeys:nil,relativeTo:nil) }
        try PropertyListEncoder().encode(bookmarks).write(to:file,options:.atomic)
    }
}

struct FolderEntry:Identifiable,Equatable {
    let url:URL
    let directory:Bool
    let modified:Date
    var id:String { url.path }
    var name:String { url.lastPathComponent }
    var document:FoundDocument { FoundDocument(path:url.path,name:name,type:url.pathExtension.uppercased(),modified:modified,nameMatches:0) }
}

enum FolderBrowser {
    static func list(_ folder:URL) throws -> [FolderEntry] {
        let files = try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.isDirectoryKey,.isPackageKey,.contentModificationDateKey],options:[.skipsHiddenFiles])
        return files.compactMap { url in
            guard let info = try? url.resourceValues(forKeys:[.isDirectoryKey,.isPackageKey,.contentModificationDateKey]) else { return nil }
            return FolderEntry(url:url,directory:info.isDirectory == true && info.isPackage != true,modified:info.contentModificationDate ?? .distantPast)
        }.sorted { a,b in a.directory != b.directory ? a.directory : a.name.localizedStandardCompare(b.name) == .orderedAscending }
    }
    static func search(_ query:String,in folder:URL,results resultsCallback: @escaping @Sendable ([FoundDocument]) async -> Void = { _ in },progress:@escaping @Sendable(Int,Int) async -> Void) async throws -> [FoundDocument] {
        let words = MacDocumentSearch.terms(query)
        guard !words.isEmpty else { return [] }
        var scanError:Error?
        guard let enumerator = FileManager.default.enumerator(at:folder,includingPropertiesForKeys:[.isRegularFileKey,.isPackageKey,.isSymbolicLinkKey,.fileSizeKey,.contentModificationDateKey],options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{ _,error in scanError = error; return true }) else { throw DeskError.message("Non riesco a leggere questa cartella. Selezionala con Apri cartella per concedere l’accesso.") }
        struct Candidate {
            let url: URL
            let size: Int
            let modified: Date
            let package: Bool
        }
        var candidates:[Candidate] = []
        var found:[FoundDocument] = []
        var pendingNames:[FoundDocument] = []
        // Enumerate first, then inspect text in parallel. This keeps the UI responsive
        // on large folders while retaining the complete, uncapped result set.
        while let url = enumerator.nextObject() as? URL {
            try Task.checkCancellation()
            guard let info = try? url.resourceValues(forKeys:[.isRegularFileKey,.isPackageKey,.isSymbolicLinkKey,.fileSizeKey,.contentModificationDateKey]), info.isSymbolicLink != true, info.isRegularFile == true || info.isPackage == true else { continue }
            let modified = info.contentModificationDate ?? .distantPast
            let name = url.lastPathComponent
            if words.allSatisfy({ name.range(of:$0,options:[.caseInsensitive,.diacriticInsensitive]) != nil }) {
                let document = FoundDocument(path:url.path,name:name,type:url.pathExtension.uppercased(),modified:modified,nameMatches:words.count)
                found.append(document); pendingNames.append(document)
                if pendingNames.count >= 20 { await resultsCallback(pendingNames); pendingNames = [] }
            } else {
                candidates.append(Candidate(url:url,size:info.fileSize ?? Int.max,modified:modified,package:info.isPackage == true))
            }
        }
        if !pendingNames.isEmpty { await resultsCallback(pendingNames) }
        if candidates.isEmpty && found.isEmpty,let scanError { throw scanError }
        let workerCount = max(2, min(6, ProcessInfo.processInfo.activeProcessorCount))
        for offset in stride(from: 0, to: candidates.count, by: workerCount) {
            try Task.checkCancellation()
            let batch = Array(candidates[offset..<min(offset + workerCount, candidates.count)])
            let results = try await withThrowingTaskGroup(of: FoundDocument?.self, returning: [FoundDocument].self) { group in
                for candidate in batch {
                    group.addTask {
                        try Task.checkCancellation()
                        let name = candidate.url.lastPathComponent
                        let matches = words.filter { name.range(of:$0,options:[.caseInsensitive,.diacriticInsensitive]) != nil }.count
                        var matched = matches == words.count
                        if !matched && !candidate.package && candidate.size <= 20_000_000 && SearchEngine.extensions.contains(candidate.url.pathExtension.lowercased()) {
                            if let text = try? DocumentTextCache.text(candidate.url,modified:candidate.modified,size:candidate.size) {
                                matched = words.allSatisfy { name.range(of:$0,options:[.caseInsensitive,.diacriticInsensitive]) != nil || text.range(of:$0,options:[.caseInsensitive,.diacriticInsensitive]) != nil }
                            }
                        }
                        return matched ? FoundDocument(path:candidate.url.path,name:name,type:candidate.url.pathExtension.uppercased(),modified:candidate.modified,nameMatches:matches) : nil
                    }
                }
                var collected:[FoundDocument] = []
                for try await result in group { if let result { collected.append(result) } }
                return collected
            }
            found.append(contentsOf: results)
            if !results.isEmpty { await resultsCallback(results) }
            await progress(min(offset + batch.count, candidates.count),found.count)
        }
        return found.sorted { a,b in a.nameMatches != b.nameMatches ? a.nameMatches > b.nameMatches : a.name.localizedStandardCompare(b.name) == .orderedAscending }
    }
}
