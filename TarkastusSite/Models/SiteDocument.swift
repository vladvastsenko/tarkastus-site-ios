import Foundation
import CryptoKit

enum SiteDocumentKind: String, Codable, CaseIterable {
    case plan, document, report
}
struct SitePlanMark: Codable, Equatable, Identifiable {
    var id = UUID()
    var number: Int
    var page: Int
    // PDF crop-box coordinates, normalized from bottom left, independent of screen zoom.
    var x: Double
    var y: Double
    var note = ""
    var taskID: UUID? = nil
    var defectID: UUID? = nil
    var areaID: UUID? = nil
    var valid: Bool {
        number > 0 && page >= 0 && x.isFinite && y.isFinite && (0...1).contains(x) && (0...1).contains(y) &&
        note.count <= 2000 && (taskID == nil || defectID == nil)
    }
}
struct SiteDocument: SiteRecord {
    static let maxBytes = 100 * 1024 * 1024
    var id = UUID()
    var projectID: UUID
    var kind: SiteDocumentKind
    var title: String
    let bytes: Int
    let digest: String
    let pageCount: Int
    var marks: [SitePlanMark] = []
    var nextMarkNumber: Int = 1
    var createdAt = Date()
    var modifiedAt = Date()
    var fileName: String { id.uuidString.lowercased() + ".pdf" }
    var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 200 &&
        (8...Self.maxBytes).contains(bytes) && (1...2000).contains(pageCount) &&
        digest.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil &&
        marks.count <= 10000 && (kind == .plan || marks.isEmpty) &&
        Set(marks.map(\.id)).count == marks.count && Set(marks.map(\.number)).count == marks.count &&
        marks.allSatisfy { $0.valid && $0.page < pageCount && $0.number < nextMarkNumber } && nextMarkNumber > 0
    }
    mutating func addMark(page: Int, x: Double, y: Double) {
        guard nextMarkNumber < Int.max, marks.count < 10000 else { return }
        let mark = SitePlanMark(number: nextMarkNumber, page: page, x: x, y: y)
        guard mark.valid, page < pageCount else { return }
        marks.append(mark); nextMarkNumber += 1
    }
}
enum SiteDocumentStore {
    static var directory: URL { SiteArchive.file.deletingLastPathComponent().appendingPathComponent("pdf", isDirectory: true) }
    static func checkedData(_ url: URL, max: Int = SiteDocument.maxBytes) throws -> Data {
        let v = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard v.isRegularFile == true, v.isSymbolicLink != true, let size = v.fileSize, size > 0, size <= max else { throw SiteDataError.invalid }
        let d = try Data(contentsOf: url, options: .mappedIfSafe)
        guard d.count == size else { throw SiteDataError.invalid }
        return d
    }
    static func persist(_ data: Data, title: String, project: UUID, kind: SiteDocumentKind, pages: Int, root: URL = directory) throws -> SiteDocument {
        guard data.starts(with: Data("%PDF-".utf8)) else { throw SiteDataError.invalid }
        let doc = SiteDocument(projectID: project, kind: kind, title: String(title.prefix(200)), bytes: data.count, digest: SitePhotoStore.hash(data), pageCount: pages)
        guard doc.valid else { throw SiteDataError.invalid }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try data.write(to: root.appendingPathComponent(doc.fileName), options: .withoutOverwriting)
        return doc
    }
    static func verifiedURL(_ doc: SiteDocument, root: URL = directory) throws -> URL {
        guard doc.valid else { throw SiteDataError.invalid }
        let url = root.appendingPathComponent(doc.fileName)
        let data = try checkedData(url)
        guard data.count == doc.bytes, SitePhotoStore.hash(data) == doc.digest else { throw SiteDataError.invalid }
        return url
    }
    // Export with the display title, never the private UUID storage name.
    // Unique temporary directory preserves immutable archive bytes and avoids collisions.
    static func shareURL(_ doc: SiteDocument, root: URL = directory, temporary: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let source = try verifiedURL(doc, root: root)
        let data = try checkedData(source)
        guard data.count == doc.bytes, SitePhotoStore.hash(data) == doc.digest else { throw SiteDataError.invalid }
        let folder = temporary.appendingPathComponent("TarkastusSite-share-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        let raw = doc.title.lowercased().hasSuffix(".pdf") ? String(doc.title.dropLast(4)) : doc.title
        var name=safeName(raw)
        if name.lowercased().hasPrefix("draft-") || name.lowercased().hasPrefix("tarkastus-pending-") || name.lowercased().hasPrefix("tarkastus-pdf-upload-") {name="PDF_"+name}
        let target=folder.appendingPathComponent(name+".pdf")
        do {try data.write(to:target,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]);return target}
        catch {try? FileManager.default.removeItem(at:folder);throw error}
    }
    static func reportName(site:String,detail:String,title:String,date:String)->String {
        var seen=Set<String>()
        return safeName([site,detail,title,date].map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{
            !$0.isEmpty && seen.insert($0.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))).inserted
        }.joined(separator:"_"))
    }
    static func safeName(_ raw: String) -> String {
        let value = raw.components(separatedBy: CharacterSet(charactersIn: "/\\:?*<>|\"").union(.controlCharacters)).joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        var stem = ""
        for character in value {
            if stem.utf8.count + String(character).utf8.count > 180 { break }
            stem.append(character)
        }
        let clean = stem.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return clean.isEmpty ? "TarkastusSite" : clean
    }
}
