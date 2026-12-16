import Foundation

// Local civil dates are stored independently of UTC modification timestamps.
enum SiteDate {
    static var localGregorian: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }
    static func key(_ date: Date, calendar: Calendar = localGregorian) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }
    static func valid(_ value: String) -> Bool {
        guard value.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else { return false }
        let p = value.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1900...2100).contains(p[0]) else { return false }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = c.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return false }
        return key(date, calendar: c) == value
    }
}
protocol SiteRecord: Codable, Identifiable, Equatable where ID == UUID {
    var id: UUID { get }
    var modifiedAt: Date { get set }
}
struct SiteClient: SiteRecord {
    var id = UUID()
    var name = ""
    var contact = ""
    var createdAt = Date()
    var modifiedAt = Date()
}
struct SiteProject: SiteRecord {
    var id = UUID()
    var clientID: UUID
    var name = ""
    var street = ""
    var city = ""
    var country = "FI"
    var createdAt = Date()
    var modifiedAt = Date()
}
struct SiteDiary: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var date = SiteDate.key(Date())
    var weather = ""
    var workerCount: Int? = nil
    var photos: [SitePhoto]? = nil
    var responsible = ""
    var workPerformed = ""
    var deliveries = ""
    var interruptions = ""
    var safety = ""
    var notes = ""
    var createdAt = Date()
    var modifiedAt = Date()
}
struct SiteEvent: SiteRecord {
    var id = UUID()
    var title = ""
    var date = SiteDate.key(Date())
    var minute = 9 * 60
    var notes = ""
    var reminderMinutes: Int? = nil
    var createdAt = Date()
    var modifiedAt = Date()
    var time: String { String(format: "%02d:%02d", minute / 60, minute % 60) }
}
struct SiteProfile: Codable, Equatable {
    var firstName = ""
    var lastName = ""
    var role = ""
    var company = ""
    var businessID = ""
    var phone = ""
    var email = ""
    var address = ""
    var documentLanguage = "en"
    var currency = "EUR"
    var pdfLayout: SitePDFLayout? = nil
}
enum SiteDataError: LocalizedError {
    case invalid, referenced, unavailable
    var errorDescription: String? {
        switch self {
        case .invalid: return "Invalid data or missing reference."
        case .referenced: return "This record is used by other records."
        case .unavailable: return "Archive unavailable. Existing data has not been overwritten."
        }
    }
}
struct SiteArchive: Codable, Equatable {
    var version = 1
    var clients: [SiteClient] = []
    var projects: [SiteProject] = []
    var diary: [SiteDiary] = []
    var events: [SiteEvent] = []
    var profile = SiteProfile()
    var timeBook: SiteTimeBook? = nil
    var plan: SitePlan? = nil
    var finance: SiteFinance? = nil
    var procurement: SiteProcurement? = nil
    var safetyBook: SiteSafetyBook? = nil
    var qualityBook: SiteQualityBook? = nil
    var documents: [SiteDocument]? = nil
    var activeProjectID: UUID? = nil

    static func upsert<T: SiteRecord>(_ record: T, in records: inout [T]) {
        var next = record
        next.modifiedAt = Date()
        if let i = records.firstIndex(where: { $0.id == record.id }) { records[i] = next }
        else { records.append(next) }
    }
    func validate() throws {
        func unique<T: SiteRecord>(_ values: [T]) -> Bool { Set(values.map(\.id)).count == values.count }
        func filled(_ s: String) -> Bool { !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let ids = Set(clients.map(\.id)), projectIDs = Set(projects.map(\.id))
        guard version == 1, unique(clients), unique(projects), unique(diary), unique(events),
              clients.allSatisfy({ filled($0.name) }),
              projects.allSatisfy({ ids.contains($0.clientID) && filled($0.name) && $0.country.range(of: "^[A-Z]{2}$", options: .regularExpression) != nil }),
              diary.allSatisfy({ projectIDs.contains($0.projectID) && SiteDate.valid($0.date) && ($0.workerCount.map { $0 >= 0 } ?? true) && SitePhoto.validList($0.photos) }),
              events.count <= 1000, events.allSatisfy({ filled($0.title) && $0.title.count <= 200 && $0.notes.count <= 2000 && SiteDate.valid($0.date) && (0..<1440).contains($0.minute) && ($0.reminderMinutes.map { (0...43200).contains($0) } ?? true) }),
              activeProjectID.map({ projectIDs.contains($0) }) ?? true else { throw SiteDataError.invalid }
        guard profile.pdfLayout?.valid ?? true else { throw SiteDataError.invalid }
        try timeBook?.validate(projects: projectIDs)
        try timeBook?.validateLinks(plan: plan)
        try plan?.validate(projects: projectIDs, workers: Set((timeBook?.workers ?? []).map(\.id)))
        try finance?.validate(projects: projectIDs)
        try procurement?.validate(projects: projectIDs)
        try safetyBook?.validate(projects: projectIDs, workers: Set((timeBook?.workers ?? []).map(\.id)), areas: plan?.areas ?? [])
        try qualityBook?.validate(projects: projectIDs)
        let docs = documents ?? []
        guard unique(docs), docs.allSatisfy({ doc in
            doc.valid && projectIDs.contains(doc.projectID) && doc.marks.allSatisfy { mark in
                (mark.taskID.map { id in plan?.tasks.contains { $0.id == id && $0.projectID == doc.projectID } ?? false } ?? true) &&
                (mark.defectID.map { id in safetyBook?.defects.contains { $0.id == id && $0.projectID == doc.projectID } ?? false } ?? true) &&
                (mark.areaID.map { id in plan?.areas.contains { $0.id == id && $0.projectID == doc.projectID } ?? false } ?? true)
            }
        }) else { throw SiteDataError.invalid }
    }
    mutating func saveDocument(_ doc: SiteDocument) {
        var next = documents ?? []
        Self.upsert(doc, in: &next)
        documents = next
    }
    mutating func editQuality(_ edit: (inout SiteQualityBook) throws -> Void) rethrows {
        var next = qualityBook ?? SiteQualityBook()
        try edit(&next)
        qualityBook = next
    }
    mutating func editSafety(_ edit: (inout SiteSafetyBook) throws -> Void) rethrows {
        var next = safetyBook ?? SiteSafetyBook()
        try edit(&next)
        safetyBook = next
    }
    mutating func editProcurement(_ edit: (inout SiteProcurement) throws -> Void) rethrows {
        var next = procurement ?? SiteProcurement()
        try edit(&next)
        procurement = next
    }
    mutating func editFinance(_ edit: (inout SiteFinance) throws -> Void) rethrows {
        var next = finance ?? SiteFinance()
        try edit(&next)
        finance = next
    }
    mutating func editPlan(_ edit: (inout SitePlan) throws -> Void) rethrows {
        var next = plan ?? SitePlan()
        try edit(&next)
        plan = next
    }
    mutating func editTime(_ edit: (inout SiteTimeBook) throws -> Void) rethrows {
        var next = timeBook ?? SiteTimeBook()
        try edit(&next)
        timeBook = next
    }
    mutating func removeClient(_ id: UUID) throws {
        guard !projects.contains(where: { $0.clientID == id }) else { throw SiteDataError.referenced }
        clients.removeAll { $0.id == id }
    }
    mutating func removeProject(_ id: UUID) throws {
        guard !diary.contains(where: { $0.projectID == id }), !(timeBook?.shifts.contains(where: { $0.projectID == id }) ?? false), !(timeBook?.timers.contains(where: { $0.projectID == id }) ?? false), !(timeBook?.reviews.contains(where: { $0.projectID == id }) ?? false), !(plan?.areas.contains(where: { $0.projectID == id }) ?? false), !(plan?.tasks.contains(where: { $0.projectID == id }) ?? false), !(finance?.estimates.contains(where: { $0.projectID == id }) ?? false), !(finance?.entries.contains(where: { $0.projectID == id }) ?? false), !(procurement?.purchases.contains(where: { $0.projectID == id }) ?? false), !(procurement?.moves.contains(where: { $0.projectID == id }) ?? false), !((procurement?.stockRules ?? []).contains(where: { $0.projectID == id })), !(safetyBook?.rounds.contains(where: { $0.projectID == id }) ?? false), !(safetyBook?.defects.contains(where: { $0.projectID == id }) ?? false) else { throw SiteDataError.referenced }
        guard !(documents ?? []).contains(where: { $0.projectID == id }),
              !(qualityBook?.handovers.contains(where: { $0.projectID == id }) ?? false),
              !(qualityBook?.warranties.contains(where: { $0.projectID == id }) ?? false),
              !(qualityBook?.checklists.contains(where: { $0.projectID == id }) ?? false),
              !(qualityBook?.meetings.contains(where: { $0.projectID == id }) ?? false) else {
            throw SiteDataError.referenced
        }
        projects.removeAll { $0.id == id }
        if activeProjectID == id { activeProjectID = nil }
    }
    func events(on date: String) -> [SiteEvent] { events.filter { $0.date == date }.sorted { ($0.minute, $0.id.uuidString) < ($1.minute, $1.id.uuidString) } }
    static var file: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TarkastusSite/state-v1.json") }
    static func read(from file: URL = SiteArchive.file) throws -> Self {
        guard FileManager.default.fileExists(atPath: file.path) else { return Self() }
        let state = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        try state.validate()
        return state
    }
    func write(to file: URL = SiteArchive.file) throws {
        try validate()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}
