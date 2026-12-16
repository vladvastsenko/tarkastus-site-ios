import Foundation

struct DriveItem: Decodable {
    let id: String
    let name: String
    let mimeType: String
    let md5Checksum: String?
}
private struct DrivePage: Decodable {
    let files: [DriveItem]
    let nextPageToken: String?
}
// Fail closed if Drive repeats a continuation token or a listing is unreasonably large.
// Never return a partial listing to a caller that may publish a new file.
struct DriveListingGuard {
    private var seen = Set<String>()
    private var count = 0

    mutating func accept(_ next: String?) throws {
        count += 1
        guard count <= 100 else { throw DriveError.invalidResponse }
        if let next {
            guard !next.isEmpty, count < 100, seen.insert(next).inserted else {
                throw DriveError.invalidResponse
            }
        }
    }
}

enum DriveError: LocalizedError {
    case invalidResponse, http(Int), ambiguousName, invalidName
    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Invalid Google Drive response."
        case .http(let code): return String(format: "Google Drive request failed (HTTP %d).", code)
        case .ambiguousName: return "Duplicate file or folder name in Google Drive."
        case .invalidName: return "Invalid file name."
        }
    }
}
struct DriveClient {
    let accessToken: String
    private let base = "https://www.googleapis.com/drive/v3"
    private func request(_ path: String, query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil, type: String? = nil) async throws -> Data {
        guard var components = URLComponents(string: path) else { throw DriveError.invalidResponse }
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw DriveError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer " + accessToken, forHTTPHeaderField: "Authorization")
        if let type { request.setValue(type, forHTTPHeaderField: "Content-Type") }
        request.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw DriveError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw DriveError.http(http.statusCode) }
        return data
    }
    private func escaped(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
    }
    func children(of parent: String) async throws -> [DriveItem] {
        var items: [DriveItem] = []
        var token: String?
        var listing = DriveListingGuard()
        repeat {
            try Task.checkCancellation()
            var query = [URLQueryItem(name: "q", value: "'\(escaped(parent))' in parents and trashed = false"),
                         URLQueryItem(name: "fields", value: "nextPageToken,files(id,name,mimeType,md5Checksum)"),
                         URLQueryItem(name: "pageSize", value: "1000"),
                         URLQueryItem(name: "supportsAllDrives", value: "true"),
                         URLQueryItem(name: "includeItemsFromAllDrives", value: "true")]
            if let token { query.append(URLQueryItem(name: "pageToken", value: token)) }
            let page = try JSONDecoder().decode(DrivePage.self, from: await request(base + "/files", query: query))
            try listing.accept(page.nextPageToken)
            items += page.files
            token = page.nextPageToken
        } while token != nil
        return items
    }
    struct SharedFolder: Decodable {
        let id: String
        let name: String
        let mimeType: String
        let trashed: Bool?
        let capabilities: Capabilities?
        struct Capabilities: Decodable {
            let canAddChildren: Bool?
        }
    }

    // Only folders the user can actually add documents to are accepted.
    func writableCompanyFolder(_ id: String) async throws -> SharedFolder {
        guard id.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil,
              id != "root" else { throw DriveError.invalidName }
        let fields = [URLQueryItem(name: "fields", value: "id,name,mimeType,trashed,capabilities(canAddChildren)"),
                      URLQueryItem(name: "supportsAllDrives", value: "true")]
        let folder = try JSONDecoder().decode(SharedFolder.self,
            from: await request(base + "/files/" + id, query: fields))
        let root = try JSONDecoder().decode(SharedFolder.self,
            from: await request(base + "/files/root", query: fields))
        guard folder.id != root.id, folder.mimeType == "application/vnd.google-apps.folder",
              folder.trashed != true, folder.capabilities?.canAddChildren == true else {
            throw DriveError.invalidName
        }
        return folder
    }

    func sharedFolders() async throws -> [DriveItem] {
        var items: [DriveItem] = []
        var token: String?
        var listing = DriveListingGuard()
        repeat {
            try Task.checkCancellation()
            var query = [URLQueryItem(name: "q", value: "sharedWithMe and trashed = false and mimeType = 'application/vnd.google-apps.folder'"),
                         URLQueryItem(name: "fields", value: "nextPageToken,files(id,name,mimeType,md5Checksum)"),
                         URLQueryItem(name: "pageSize", value: "1000"),
                         URLQueryItem(name: "supportsAllDrives", value: "true"),
                         URLQueryItem(name: "includeItemsFromAllDrives", value: "true")]
            if let token { query.append(.init(name: "pageToken", value: token)) }
            let page = try JSONDecoder().decode(DrivePage.self, from: await request(base + "/files", query: query))
            try listing.accept(page.nextPageToken)
            items += page.files
            token = page.nextPageToken
        } while token != nil
        return items
    }

    private struct FolderPrivacy: Decodable {
        let mimeType: String
        let ownedByMe: Bool?
        let shared: Bool?
        let parents: [String]?
        let trashed: Bool?
    }
    private func privacy(_ id: String) async throws -> FolderPrivacy {
        guard id.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else {
            throw DriveError.invalidName
        }
        let data = try await request(base + "/files/" + id, query: [
            .init(name: "fields", value: "mimeType,ownedByMe,shared,parents,trashed"),
            .init(name: "supportsAllDrives", value: "true")
        ])
        return try JSONDecoder().decode(FolderPrivacy.self, from: data)
    }

    private func ancestorIDs(_ id: String) async throws -> Set<String> {
        var pending = [id]
        var visited = Set<String>()
        while let next = pending.popLast() {
            guard visited.insert(next).inserted else { continue }
            guard visited.count <= 64 else { throw DriveError.invalidName }
            let item = try await privacy(next)
            guard item.trashed != true else { throw DriveError.invalidName }
            pending.append(contentsOf: item.parents ?? [])
        }
        return visited
    }

    static let privateBackupFolderName = "TarkastusSite_Private_iOS"

    func excludePrivateBackupFolder(_ company: String) async throws {
        let folders = try await children(of: "root").filter { $0.name == Self.privateBackupFolderName }
        let ancestors = try await ancestorIDs(company)
        guard !folders.contains(where: { ancestors.contains($0.id) }) else { throw DriveError.invalidName }
    }

    func privateBackupFolder(excluding company: String) async throws -> String {
        let id = try await ensureFolder(name: Self.privateBackupFolderName, parent: "root")
        try await validatePrivateFolder(id, excluding: company)
        return id
    }

    func validatePrivateFolder(_ id: String, excluding company: String) async throws {
        guard !id.isEmpty, id != "root", id != company else { throw DriveError.invalidName }
        let fields = [URLQueryItem(name: "fields", value: "id,name,mimeType,trashed,capabilities(canAddChildren)")]
        let root = try JSONDecoder().decode(SharedFolder.self,
            from: await request(base + "/files/root", query: fields))
        guard id != root.id else { throw DriveError.invalidName }
        let ancestors = try await ancestorIDs(id)
        guard company.isEmpty || !ancestors.contains(company) else { throw DriveError.invalidName }
        if !company.isEmpty {
            let companyAncestors = try await ancestorIDs(company)
            guard !companyAncestors.contains(id) else { throw DriveError.invalidName }
        }
        // Every non-root ancestor must be private and owned by the connected user.
        for next in ancestors where next != root.id {
            let item = try await privacy(next)
            guard item.mimeType == "application/vnd.google-apps.folder",
                  item.ownedByMe == true, item.shared == false, item.trashed != true else {
                throw NSError(domain: "PrivateBackup", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Choose a private folder owned only by you, outside the company folder."
                ])
            }
        }
    }

    func validatePrivateBackupFile(_ id: String, in folder: String) async throws {
        let item = try await privacy(id)
        guard item.mimeType == "application/json", item.ownedByMe == true,
              item.shared == false, item.trashed != true, item.parents == [folder] else {
            throw DriveError.invalidName
        }
    }
    func download(id: String) async throws -> Data {
        guard id.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil,
              var components = URLComponents(string: base + "/files/" + id) else { throw DriveError.invalidName }
        components.queryItems = [.init(name:"alt",value:"media"),.init(name:"supportsAllDrives",value:"true")]
        guard let url=components.url else { throw DriveError.invalidResponse }
        var request=URLRequest(url:url)
        request.setValue("Bearer "+accessToken,forHTTPHeaderField:"Authorization")
        let (file,response)=try await URLSession.shared.download(for:request)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http=response as? HTTPURLResponse else { throw DriveError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw DriveError.http(http.statusCode) }
        return try SiteDocumentStore.checkedData(file,max:SiteDocument.maxBytes)
    }
    func ensureFolder(name: String, parent: String) async throws -> String {
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else { throw DriveError.invalidName }
        let matches = try await children(of: parent).filter { $0.name == name }
        if matches.count > 1 { throw DriveError.ambiguousName }
        if let item = matches.first {
            guard item.mimeType == "application/vnd.google-apps.folder" else { throw DriveError.ambiguousName }
            return item.id
        }
        let body = try JSONSerialization.data(withJSONObject: ["name": name, "parents": [parent], "mimeType": "application/vnd.google-apps.folder"])
        let data = try await request(base + "/files", query: [.init(name: "fields", value: "id,name,mimeType"), .init(name: "supportsAllDrives", value: "true")], method: "POST", body: body, type: "application/json")
        return try JSONDecoder().decode(DriveItem.self, from: data).id
    }
    // Rename only the newly uploaded staging file. Never replace another document.
    func publishStagedPDF(id: String, parent: String, pendingName: String, finalName: String) async throws {
        guard SiteDrivePolicy.isPDF(finalName),
              pendingName.hasPrefix("tarkastus-pending-"),
              id.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else {
            throw DriveError.invalidName
        }
        let items = try await children(of: parent)
        guard items.contains(where: { $0.id == id && $0.name == pendingName && $0.mimeType == "application/pdf" }),
              !items.contains(where: { $0.name == finalName }) else { throw DriveError.ambiguousName }
        let body = try JSONSerialization.data(withJSONObject: ["name": finalName])
        let response = try await request(base + "/files/" + id, query: [
            .init(name: "supportsAllDrives", value: "true"),
            .init(name: "fields", value: "id,name,mimeType")
        ], method: "PATCH", body: body, type: "application/json")
        let result = try JSONDecoder().decode(DriveItem.self, from: response)
        guard result.id == id, result.name == finalName else { throw DriveError.invalidResponse }
        let matches = try await children(of: parent).filter { $0.name == finalName }
        guard matches.count == 1, matches.first?.id == id else { throw DriveError.ambiguousName }
    }
    func upload(name: String, parent: String, data: Data, mimeType: String, existingID: String? = nil) async throws -> String {
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else { throw DriveError.invalidName }
        let boundary = "tarkastus-" + UUID().uuidString
        var metadata: [String: Any] = ["name": name, "mimeType": mimeType]
        if existingID == nil { metadata["parents"] = [parent] }
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8))
        body.append(try JSONSerialization.data(withJSONObject: metadata))
        body.append(Data("\r\n--\(boundary)\r\nContent-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let endpoint = "https://www.googleapis.com/upload/drive/v3/files" + (existingID.map { "/" + $0 } ?? "")
        let response = try await request(endpoint, query: [
            .init(name: "uploadType", value: "multipart"),
            .init(name: "supportsAllDrives", value: "true"),
            .init(name: "fields", value: "id,name,mimeType")
        ], method: existingID == nil ? "POST" : "PATCH", body: body, type: "multipart/related; boundary=" + boundary)
        return try JSONDecoder().decode(DriveItem.self, from: response).id
    }
}
