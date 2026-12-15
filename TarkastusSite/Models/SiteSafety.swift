import Foundation

enum SiteSafetyMethod: String, Codable, CaseIterable {
    case tr = "TR2010", mvr = "MVR2017"
    var categories: [String] {
        self == .tr ? ["work","scaffold","tools","fall","electric","order","dust"] :
                       ["machine_work","equipment","protection","traffic","storage"]
    }
    func label(_ category: String) -> Int {
        (self == .tr ? 161 : 168) + (categories.firstIndex(of: category) ?? 0)
    }
}
struct SiteSafetyCount: SiteRecord {
    var id = UUID()
    var zone = ""
    var category = "work"
    var correct = 0
    var incorrect = 0
    var modifiedAt = Date()
}
struct SiteSafetyFinding: SiteRecord {
    var id = UUID()
    var category = "work"
    var zone = ""
    var description = ""
    var action = ""
    var responsible = ""
    var dueDate = ""
    var immediateDanger = false
    var beforePhotos: [SitePhoto]? = nil
    var afterPhotos: [SitePhoto]? = nil
    var closedDate = ""
    var closureNote = ""
    var modifiedAt = Date()
    func valid(method: SiteSafetyMethod, roundDate: String) -> Bool {
        func filled(_ s: String) -> Bool { !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return SitePhoto.validList(beforePhotos) && SitePhoto.validList(afterPhotos) && method.categories.contains(category) && [zone, description, action, responsible].allSatisfy(filled) &&
            (dueDate.isEmpty || (SiteDate.valid(dueDate) && dueDate >= roundDate)) &&
            (!immediateDanger || dueDate == roundDate) &&
            (closedDate.isEmpty || (SiteDate.valid(closedDate) && closedDate >= roundDate)) &&
            (closedDate.isEmpty == !filled(closureNote))
    }
}
struct SiteSafetyRound: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var method: SiteSafetyMethod = .tr
    var date = SiteDate.key(Date())
    var participants = ""
    var scope = ""
    var notes = ""
    var counts: [SiteSafetyCount] = []
    var findings: [SiteSafetyFinding] = []
    var modifiedAt = Date()
    var correct: Int { counts.reduce(0) { $0 + $1.correct } }
    var incorrect: Int { counts.reduce(0) { $0 + $1.incorrect } }
    var score: Decimal? {
        guard correct + incorrect > 0 else { return nil }
        var input = Decimal(correct) * 100 / Decimal(correct + incorrect), output = Decimal()
        NSDecimalRound(&output, &input, 1, .plain)
        return output
    }
    var valid: Bool {
        func filled(_ s: String) -> Bool { !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard SiteDate.valid(date), filled(participants), filled(scope), counts.count <= 10000, findings.count <= 10000,
              Set(counts.map(\.id)).count == counts.count, Set(findings.map(\.id)).count == findings.count,
              counts.allSatisfy({ filled($0.zone) && method.categories.contains($0.category) && (0...1000000).contains($0.correct) && (0...1000000).contains($0.incorrect) }),
              findings.allSatisfy({ $0.valid(method: method, roundDate: date) }) else { return false }
        let keys = counts.map { [$0.zone.trimmingCharacters(in: .whitespacesAndNewlines), $0.category] }
        return Set(keys).count == keys.count
    }
}
enum SiteDefectKind: String, Codable, CaseIterable {
    case defect, violation
    var label: Int { self == .defect ? 392 : 393 }
}
struct SiteDefect: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var workerID: UUID? = nil
    var areaID: UUID? = nil
    var kind: SiteDefectKind = .defect
    var date = SiteDate.key(Date())
    var location = ""
    var description = ""
    var action = ""
    var dueDate = ""
    var closedDate = ""
    var photos: [SitePhoto]? = nil
    var verifiedBy = ""
    var closureNote = ""
    var modifiedAt = Date()
    var valid: Bool {
        SitePhoto.validList(photos) && SiteDate.valid(date) && location.count <= 200 &&
        !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        description.count <= 4000 && action.count <= 4000 &&
        (dueDate.isEmpty || (SiteDate.valid(dueDate) && dueDate >= date)) &&
        (closedDate.isEmpty || (SiteDate.valid(closedDate) && closedDate >= date && !verifiedBy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !closureNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
    }
}
struct SiteSafetyBook: Codable, Equatable {
    var rounds: [SiteSafetyRound] = []
    var defects: [SiteDefect] = []
    func validate(projects: Set<UUID>, workers: Set<UUID>, areas: [SiteArea]) throws {
        guard Set(rounds.map(\.id)).count == rounds.count, Set(defects.map(\.id)).count == defects.count,
              rounds.allSatisfy({ projects.contains($0.projectID) && $0.valid }),
              defects.allSatisfy({ d in
                  projects.contains(d.projectID) && d.valid &&
                  (d.workerID.map { workers.contains($0) } ?? true) &&
                  (d.areaID.map { id in areas.contains { $0.id == id && $0.projectID == d.projectID } } ?? true)
              }) else { throw SiteDataError.invalid }
    }
    func deadlines(_ date: String) -> [String] {
        let findings = rounds.flatMap(\.findings).filter { $0.dueDate == date && $0.closedDate.isEmpty }.map(\.description)
        return findings + defects.filter { $0.dueDate == date && $0.closedDate.isEmpty }.map(\.description)
    }
}
