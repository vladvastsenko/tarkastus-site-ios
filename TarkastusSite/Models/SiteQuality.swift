import Foundation

private func filled(_ s: String) -> Bool { !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
private func optionalDay(_ s: String, from: String) -> Bool { s.isEmpty || (SiteDate.valid(s) && s >= from) }

enum SiteHandoverDecision: String, Codable, CaseIterable {
    case draft, accepted, reserved, rejected
    var label: Int { 211 + (Self.allCases.firstIndex(of: self) ?? 0) }
}
struct SiteCorrection: SiteRecord {
    var id = UUID()
    var location = ""
    var description = ""
    var action = ""
    var responsible = ""
    var dueDate = ""
    var beforePhotos: [SitePhoto]? = nil
    var afterPhotos: [SitePhoto]? = nil
    var closedDate = ""
    var verifiedBy = ""
    var closureNote = ""
    var modifiedAt = Date()
    func valid(from date: String) -> Bool {
        guard SitePhoto.validList(beforePhotos), SitePhoto.validList(afterPhotos),
              [location, description, action, responsible].allSatisfy(filled),
              optionalDay(dueDate, from: date), optionalDay(closedDate, from: date) else { return false }
        return closedDate.isEmpty ? !filled(verifiedBy) && !filled(closureNote) : filled(verifiedBy) && filled(closureNote)
    }
}
struct SiteHandover: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var title = ""
    var date = SiteDate.key(Date())
    var participants = ""
    var scope = ""
    var notes = ""
    var decision: SiteHandoverDecision = .draft
    var decisionDate = ""
    var decidedBy = ""
    var reference = ""
    var defects: [SiteCorrection] = []
    // Frozen list of defects open when the decision was recorded.
    var openAtDecision: [UUID] = []
    var modifiedAt = Date()
    var valid: Bool {
        guard SiteDate.valid(date), [title, participants, scope].allSatisfy(filled),
              Set(defects.map(\.id)).count == defects.count, defects.allSatisfy({ $0.valid(from: date) }) else { return false }
        if decision == .draft { return decisionDate.isEmpty && !filled(decidedBy) && !filled(reference) && openAtDecision.isEmpty }
        guard !decisionDate.isEmpty, optionalDay(decisionDate, from: date), filled(decidedBy), filled(reference),
              Set(openAtDecision).count == openAtDecision.count,
              Set(openAtDecision).isSubset(of: Set(defects.map(\.id))) else { return false }
        return (decision != .accepted || openAtDecision.isEmpty) && (decision != .reserved || !openAtDecision.isEmpty)
    }
}
enum SiteWarrantyKind: String, Codable, CaseIterable {
    case claim, inspection
    var label: Int { self == .claim ? 221 : 222 }
}
struct SiteWarrantyEvent: SiteRecord {
    var id = UUID()
    var kind: SiteWarrantyKind = .claim
    var date = SiteDate.key(Date())
    var correction = SiteCorrection()
    var modifiedAt = Date()
    var valid: Bool { SiteDate.valid(date) && correction.valid(from: date) }
}
struct SiteWarranty: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var title = ""
    var scope = ""
    var provider = ""
    var reference = ""
    var startDate = SiteDate.key(Date())
    var endDate = SiteDate.key(Date())
    var notes = ""
    var events: [SiteWarrantyEvent] = []
    var modifiedAt = Date()
    var valid: Bool {
        [title,scope,provider,reference].allSatisfy(filled) && SiteDate.valid(startDate) && SiteDate.valid(endDate) && startDate <= endDate &&
        Set(events.map(\.id)).count == events.count && events.allSatisfy(\.valid)
    }
    func period(_ day: String) -> Int { day < startDate ? 225 : day > endDate ? 227 : 226 }
}
struct SiteChecklistTemplate: SiteRecord {
    var id = UUID()
    var title = ""
    var raw = ""
    var modifiedAt = Date()
    var items: [String] { raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
    var valid: Bool { filled(title) && title.count <= 200 && (1...100).contains(items.count) && items.allSatisfy { $0.count <= 400 } }
}
struct SiteChecklist: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var title: String
    var date = SiteDate.key(Date())
    var items: [String]
    var checks: [Bool]
    var notes = ""
    var modifiedAt = Date()
    init(projectID: UUID, template: SiteChecklistTemplate) {
        self.projectID = projectID; title = template.title; items = template.items
        checks = Array(repeating: false, count: items.count)
    }
    var valid: Bool {
        filled(title) && title.count <= 200 && SiteDate.valid(date) && (1...100).contains(items.count) &&
        items.allSatisfy { filled($0) && $0.count <= 400 } && checks.count == items.count && notes.count <= 4000
    }
}
struct SiteMeeting: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var title = ""
    var date = SiteDate.key(Date())
    var participants = ""
    var agenda = ""
    var decisions = ""
    var notes = ""
    var modifiedAt = Date()
    var valid: Bool { SiteDate.valid(date) && filled(title) && filled(participants) }
}
struct SiteQualityBook: Codable, Equatable {
    var handovers: [SiteHandover] = []
    var warranties: [SiteWarranty] = []
    var templates: [SiteChecklistTemplate] = []
    var checklists: [SiteChecklist] = []
    var meetings: [SiteMeeting] = []
    func validate(projects: Set<UUID>) throws {
        func unique<T: SiteRecord>(_ a: [T]) -> Bool { Set(a.map(\.id)).count == a.count }
        guard unique(handovers), unique(warranties), unique(templates), unique(checklists), unique(meetings),
              handovers.allSatisfy({ projects.contains($0.projectID) && $0.valid }),
              warranties.allSatisfy({ projects.contains($0.projectID) && $0.valid }),
              templates.allSatisfy(\.valid), checklists.allSatisfy({ projects.contains($0.projectID) && $0.valid }),
              meetings.allSatisfy({ projects.contains($0.projectID) && $0.valid }) else { throw SiteDataError.invalid }
    }
    mutating func saveHandover(_ value: SiteHandover) throws {
        var next = value
        if let old = handovers.first(where: { $0.id == next.id }) {
            guard old.projectID == next.projectID, old.date == next.date else { throw SiteDataError.invalid }
            if old.decision != .draft {
                var comparable = next
                comparable.defects = old.defects; comparable.modifiedAt = old.modifiedAt
                guard comparable == old, next.defects.map(\.id) == old.defects.map(\.id) else { throw SiteDataError.invalid }
                for (before, after) in zip(old.defects, next.defects) where before != after {
                    var copy = after
                    copy.closedDate = before.closedDate; copy.verifiedBy = before.verifiedBy
                    copy.closureNote = before.closureNote; copy.modifiedAt = before.modifiedAt
                    copy.afterPhotos = before.afterPhotos
                    guard before.closedDate.isEmpty, !after.closedDate.isEmpty, after.closedDate >= old.decisionDate, copy == before else { throw SiteDataError.invalid }
                }
            } else if next.decision != .draft {
                next.openAtDecision = next.defects.filter { $0.closedDate.isEmpty || $0.closedDate > next.decisionDate }.map(\.id)
            }
        } else if next.decision != .draft { throw SiteDataError.invalid }
        guard next.valid else { throw SiteDataError.invalid }
        SiteArchive.upsert(next, in: &handovers)
    }
    mutating func saveWarranty(_ value: SiteWarranty) throws {
        if let old = warranties.first(where: { $0.id == value.id }) {
            guard old.projectID == value.projectID else { throw SiteDataError.invalid }
            for before in old.events {
                guard let after = value.events.first(where: { $0.id == before.id }) else {
                    // Android permits deleting open warranty events only.
                    guard before.correction.closedDate.isEmpty else { throw SiteDataError.referenced }
                    continue
                }
                guard before.kind == after.kind, before.date == after.date,
                      before.correction.closedDate.isEmpty || before == after else { throw SiteDataError.invalid }
            }
        }
        guard value.valid else { throw SiteDataError.invalid }
        SiteArchive.upsert(value, in: &warranties)
    }
    mutating func removeHandover(_ id: UUID) throws {
        guard let item = handovers.first(where: { $0.id == id }), item.decision == .draft else { throw SiteDataError.referenced }
        handovers.removeAll { $0.id == id }
    }

    mutating func removeWarranty(_ id: UUID) throws {
        guard let item = warranties.first(where: { $0.id == id }), !item.events.contains(where: { !$0.correction.closedDate.isEmpty }) else { throw SiteDataError.referenced }
        warranties.removeAll { $0.id == id }
    }

    func deadlines(_ day: String) -> [String] {
        let h = handovers.flatMap(\.defects).filter { $0.dueDate == day && $0.closedDate.isEmpty }.map(\.description)
        let w = warranties.flatMap(\.events).map(\.correction).filter { $0.dueDate == day && $0.closedDate.isEmpty }.map(\.description)
        return h + w + meetings.filter { $0.date == day }.map(\.title)
    }
}
