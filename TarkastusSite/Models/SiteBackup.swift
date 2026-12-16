import Foundation

struct SiteBackupAttachment: Codable, Equatable {
    let path: String
    let data: Data
}
struct SiteBackup: Codable {
    static let maxBytes = 100 * 1024 * 1024
    static let rawLimit = 72 * 1024 * 1024
    var format = "TarkastusSite-iOS-private"
    var version = 1
    let state: Data
    let checksum: String
    let language: String
    let attachments: [SiteBackupAttachment]
    struct Reference: Equatable {
        let bytes: Int
        let hash: String
    }
    static func references(_ archive: SiteArchive) throws -> [String: Reference] {
        var result: [String: Reference] = [:]
        func add(_ path: String, _ bytes: Int, _ digest: String) throws {
            let ref = Reference(bytes: bytes, hash: digest)
            if let previous = result[path], previous != ref { throw SiteDataError.invalid }
            result[path] = ref
        }
        func photos(_ list: [SitePhoto]?) throws {
            for p in list ?? [] {
                guard p.valid else { throw SiteDataError.invalid }
                try add("photos/" + p.fileName, p.bytes, p.digest)
            }
        }
        func correction(_ c: SiteCorrection) throws {
            try photos(c.beforePhotos); try photos(c.afterPhotos)
        }
        for d in archive.diary { try photos(d.photos) }
        for e in archive.finance?.entries ?? [] { try photos(e.receipts) }
        for r in archive.safetyBook?.rounds ?? [] {
            for f in r.findings { try photos(f.beforePhotos); try photos(f.afterPhotos) }
        }
        for d in archive.safetyBook?.defects ?? [] { try photos(d.photos) }
        for h in archive.qualityBook?.handovers ?? [] { for c in h.defects { try correction(c) } }
        for w in archive.qualityBook?.warranties ?? [] { for e in w.events { try correction(e.correction) } }
        if let l = archive.profile.pdfLayout {
            try photos(l.logo)
            if let s = l.signature { try photos([s]) }
        }
        for d in archive.documents ?? [] { try add("pdf/" + d.fileName, d.bytes, d.digest) }
        guard result.count <= 20000 else { throw SiteDataError.invalid }
        return result
    }
    static func checkedPath(_ relative: String, root: URL) throws -> URL {
        guard relative.range(of: #"^(photos/[0-9a-f-]{36}\.(jpg|png)|pdf/[0-9a-f-]{36}\.pdf)$"#, options: .regularExpression) != nil else { throw SiteDataError.invalid }
        let url = root.appendingPathComponent(relative)
        let parent = url.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: parent.path) {
            let info = try parent.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink != true else { throw SiteDataError.invalid }
        }
        return url
    }
    static func create(archive: SiteArchive, language: String, root: URL = SiteArchive.file.deletingLastPathComponent()) throws -> Data {
        try archive.validate()
        // A running shift is device-clock dependent. Stop shifts explicitly before backup.
        guard (archive.timeBook?.timers ?? []).isEmpty else { throw NSError(domain:"SiteBackup",code:1,userInfo:[NSLocalizedDescriptionKey:"Finish running shifts before creating a backup."]) }
        let state = try JSONEncoder().encode(archive)
        let refs = try references(archive)
        var used = state.count
        var items: [SiteBackupAttachment] = []
        guard used <= rawLimit else { throw SiteDataError.invalid }
        for path in refs.keys.sorted() {
            guard let ref = refs[path], ref.bytes <= rawLimit-used else { throw NSError(domain:"SiteBackup",code:2,userInfo:[NSLocalizedDescriptionKey:"Backup exceeds the current iOS size limit."]) }
            let data = try SiteDocumentStore.checkedData(checkedPath(path, root: root))
            guard data.count == ref.bytes, SitePhotoStore.hash(data) == ref.hash else { throw SiteDataError.invalid }
            used += data.count
            items.append(.init(path:path,data:data))
        }
        let value = SiteBackup(state:state,checksum:SitePhotoStore.hash(state),language:language,attachments:items)
        let data = try JSONEncoder().encode(value)
        guard data.count <= maxBytes else { throw SiteDataError.invalid }
        _ = try read(data)
        return data
    }
    static func read(_ data: Data) throws -> (SiteBackup, SiteArchive) {
        guard (1...maxBytes).contains(data.count) else { throw SiteDataError.invalid }
        let backup = try JSONDecoder().decode(Self.self, from: data)
        guard backup.format == "TarkastusSite-iOS-private", backup.version == 1,
              SitePhotoStore.hash(backup.state) == backup.checksum, backup.state.count <= rawLimit,
              backup.language.range(of:"^[a-z]{2}$",options:.regularExpression) != nil else { throw SiteDataError.invalid }
        let archive = try JSONDecoder().decode(SiteArchive.self,from:backup.state)
        try archive.validate()
        guard (archive.timeBook?.timers ?? []).isEmpty else { throw SiteDataError.invalid }
        let refs = try references(archive)
        guard backup.attachments.count == refs.count else { throw SiteDataError.invalid }
        var seen = Set<String>(), used = backup.state.count
        for item in backup.attachments {
            guard seen.insert(item.path).inserted, let expected = refs[item.path],
                  item.data.count <= rawLimit-used, item.data.count == expected.bytes,
                  SitePhotoStore.hash(item.data) == expected.hash else { throw SiteDataError.invalid }
            used += item.data.count
        }
        return (backup,archive)
    }
    static func empty(_ a: SiteArchive) -> Bool {
        var b = a
        b.profile = SiteProfile()
        if b.timeBook == SiteTimeBook() { b.timeBook = nil }
        if b.plan == SitePlan() { b.plan = nil }
        if b.finance == SiteFinance() { b.finance = nil }
        if b.procurement == SiteProcurement() { b.procurement = nil }
        if b.safetyBook == SiteSafetyBook() { b.safetyBook = nil }
        if b.qualityBook == SiteQualityBook() { b.qualityBook = nil }
        if b.documents?.isEmpty == true { b.documents = nil }
        return b == SiteArchive()
    }
    // Roll back only files created by this restore if validation or the state commit fails.
    static func install(_ attachments: [SiteBackupAttachment], root: URL, commit: () throws -> Void) throws {
        let fm = FileManager.default
        var added: [URL] = []
        do {
            for item in attachments {
                let url = try checkedPath(item.path, root: root)
                if !fm.fileExists(atPath: url.path) {
                    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try item.data.write(to: url, options: .withoutOverwriting)
                    added.append(url)
                }
                guard try SiteDocumentStore.checkedData(url) == item.data else { throw SiteDataError.invalid }
            }
            try commit()
        } catch {
            for url in added.reversed() { try? fm.removeItem(at: url) }
            throw error
        }
    }
    // Never overwrite attachments. Commit archive only after all referenced files
    // are verified. Preserve previous state on any failure.
    static func restore(_ data: Data, current: SiteArchive, file: URL = SiteArchive.file) throws -> (SiteArchive,String) {
        guard empty(current) else { throw SiteDataError.referenced }
        let (backup,archive) = try read(data)
        let root = file.deletingLastPathComponent()
        let fm = FileManager.default
        if fm.fileExists(atPath:file.path) {
            guard try SiteArchive.read(from:file) == current else { throw SiteDataError.invalid }
        }
        // Check all conflicts before writing any file.
        for item in backup.attachments {
            let url = try checkedPath(item.path,root:root)
            if fm.fileExists(atPath:url.path) {
                guard try SiteDocumentStore.checkedData(url) == item.data else { throw SiteDataError.invalid }
            }
        }
        try install(backup.attachments, root: root) {
            // Save old personal settings before replacing state (even in empty archive).
            if fm.fileExists(atPath: file.path) {
                let recovery = root.appendingPathComponent("pre-restore-"+UUID().uuidString+".json")
                try fm.copyItem(at: file, to: recovery)
            }
            try archive.write(to: file)
        }
        return (archive,backup.language)
    }
}
