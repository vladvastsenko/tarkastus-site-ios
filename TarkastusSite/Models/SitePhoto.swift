import Foundation
import CryptoKit

struct SitePhoto: Codable, Equatable, Identifiable {
    var id = UUID()
    let bytes: Int
    let digest: String
    var caption = ""
    var createdAt = Date()
    var fileName: String { id.uuidString.lowercased() + ".jpg" }
    var valid: Bool {
        (1...2_000_000).contains(bytes) && digest.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil && caption.count <= 1000
    }
    static func validList(_ photos: [Self]?) -> Bool {
        let items = photos ?? []
        return items.count <= 20 && Set(items.map(\.id)).count == items.count && items.allSatisfy(\.valid)
    }
}
enum SitePhotoStore {
    static var directory: URL { SiteArchive.file.deletingLastPathComponent().appendingPathComponent("photos", isDirectory: true) }
    static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func write(_ data: Data, root: URL = directory) throws -> SitePhoto {
        let item = SitePhoto(bytes: data.count, digest: hash(data))
        guard item.valid else { throw SiteDataError.invalid }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try data.write(to: root.appendingPathComponent(item.fileName), options: .withoutOverwriting)
        return item
    }
    static func read(_ item: SitePhoto, root: URL = directory) throws -> Data {
        guard item.valid else { throw SiteDataError.invalid }
        let url = root.appendingPathComponent(item.fileName)
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, info.fileSize == item.bytes else { throw SiteDataError.invalid }
        let data = try Data(contentsOf: url)
        guard data.count == item.bytes, hash(data) == item.digest else { throw SiteDataError.invalid }
        return data
    }
    // Removing a reference never deletes the bytes; old saved versions and
    // failed edits cannot lose their images. Orphan cleanup is a separate task.
}
