import Foundation
import CryptoKit

struct SitePhoto: Codable, Equatable, Identifiable {
    var id = UUID()
    let bytes: Int
    let digest: String
    var caption = ""
    var marks: [SitePhotoMark]? = nil
    var createdAt = Date()
    var encoding: String? = nil
    var fileName: String { id.uuidString.lowercased() + (encoding == "png" ? ".png" : ".jpg") }
    var valid: Bool {
        (encoding == nil || encoding == "png") && (1...2_000_000).contains(bytes) && digest.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil && caption.count <= 1000 && SitePhotoMark.validList(marks)
    }
    static func validList(_ photos: [Self]?) -> Bool {
        let items = photos ?? []
        return items.count <= 20 && Set(items.map(\.id)).count == items.count && items.allSatisfy(\.valid)
    }
}
enum SitePhotoStore {
    static var directory: URL { SiteArchive.file.deletingLastPathComponent().appendingPathComponent("photos", isDirectory: true) }
    static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func write(_ data: Data, root: URL = directory, png: Bool = false) throws -> SitePhoto {
        var item = SitePhoto(bytes: data.count, digest: hash(data))
        if png {
            guard data.starts(with:[137,80,78,71,13,10,26,10] as [UInt8]) else { throw SiteDataError.invalid }
            item.encoding = "png"
        }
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

enum SiteMarkTool: String, Codable, CaseIterable {
    case free, arrow, line, rect, oval, text
    var label: Int { 290 + (Self.allCases.firstIndex(of: self) ?? 0) }
}
struct SiteMarkPoint: Codable, Equatable {
    var x: Double
    var y: Double
    var valid: Bool { x.isFinite && y.isFinite && (0...1).contains(x) && (0...1).contains(y) }
}
struct SitePhotoMark: Codable, Equatable, Identifiable {
    var id = UUID()
    var tool: SiteMarkTool
    var color: Int = 0
    var width: Double = 0.008
    var points: [SiteMarkPoint]
    var text = ""
    var valid: Bool {
        guard (0..<6).contains(color), width.isFinite, (0.002...0.04).contains(width),
              points.allSatisfy(\.valid) else { return false }
        switch tool {
        case .free: return (2...512).contains(points.count) && text.isEmpty
        case .text: return points.count == 1 && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            text.count <= 120 && !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        default: return points.count == 2 && text.isEmpty
        }
    }
    static func validList(_ marks: [Self]?) -> Bool {
        let list = marks ?? []
        return list.count <= 128 && Set(list.map(\.id)).count == list.count && list.allSatisfy(\.valid)
    }
    func moved(dx: Double, dy: Double) -> Self {
        guard valid, dx.isFinite, dy.isFinite else { return self }
        let x = min(max(dx, -(points.map(\.x).min() ?? 0)), 1 - (points.map(\.x).max() ?? 1))
        let y = min(max(dy, -(points.map(\.y).min() ?? 0)), 1 - (points.map(\.y).max() ?? 1))
        var copy = self
        copy.points = points.map { SiteMarkPoint(x: min(1,max(0,$0.x+x)), y: min(1,max(0,$0.y+y))) }
        return copy
    }
}
