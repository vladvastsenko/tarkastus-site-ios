import Foundation

enum SiteAreaKind: String, Codable, CaseIterable {
    case building, entrance, floor, apartment, room, zone
    var child: Self? {
        guard let i = Self.allCases.firstIndex(of: self), i + 1 < Self.allCases.count else { return nil }
        return Self.allCases[i + 1]
    }
}
struct SiteArea: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var parentID: UUID? = nil
    var kind: SiteAreaKind = .building
    var name = ""
    var createdAt = Date()
    var modifiedAt = Date()
}
enum SiteTaskStatus: String, Codable, CaseIterable {
    case planned, inProgress, blocked, done
    var label: Int {
        switch self { case .planned: return 66; case .inProgress: return 67; case .blocked: return 68; case .done: return 69 }
    }
}
struct SiteTask: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var areaID: UUID? = nil
    var workerID: UUID? = nil
    var title = ""
    var startDate = SiteDate.key(Date())
    var endDate = SiteDate.key(Date())
    var status: SiteTaskStatus = .planned
    var progress = 0
    var resources = ""
    var materials = ""
    var risks = ""
    var quality = ""
    var notes = ""
    var predecessorIDs: [UUID] = []
    var createdAt = Date()
    var modifiedAt = Date()
    var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        SiteDate.valid(startDate) && SiteDate.valid(endDate) && startDate <= endDate &&
        (0...100).contains(progress) && (status == .done) == (progress == 100)
    }
    func overdue(_ today: String) -> Bool { status != .done && endDate < today }
}
struct SitePlan: Codable, Equatable {
    var areas: [SiteArea] = []
    var tasks: [SiteTask] = []
    func validate(projects: Set<UUID>, workers: Set<UUID>) throws {
        guard Set(areas.map(\.id)).count == areas.count, Set(tasks.map(\.id)).count == tasks.count else { throw SiteDataError.invalid }
        let areaMap = Dictionary(uniqueKeysWithValues: areas.map { ($0.id, $0) })
        let taskMap = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        for area in areas {
            guard projects.contains(area.projectID), !area.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw SiteDataError.invalid }
            if let parent = area.parentID {
                guard let p = areaMap[parent], p.projectID == area.projectID, p.kind.child == area.kind else { throw SiteDataError.invalid }
            } else if area.kind != .building { throw SiteDataError.invalid }
        }
        for task in tasks {
            guard task.valid, projects.contains(task.projectID),
                  task.workerID.map({ workers.contains($0) }) ?? true,
                  task.areaID.map({ areaMap[$0]?.projectID == task.projectID }) ?? true,
                  Set(task.predecessorIDs).count == task.predecessorIDs.count,
                  task.predecessorIDs.allSatisfy({ taskMap[$0]?.projectID == task.projectID && $0 != task.id }) else { throw SiteDataError.invalid }
            var queue = task.predecessorIDs
            var seen = Set<UUID>()
            while let next = queue.popLast() {
                guard next != task.id else { throw SiteDataError.invalid }
                if seen.insert(next).inserted { queue += taskMap[next]?.predecessorIDs ?? [] }
            }
        }
    }
    func conflict(_ task: SiteTask) -> Bool {
        task.predecessorIDs.contains { id in
            guard let p = tasks.first(where: { $0.id == id }) else { return true }
            return p.endDate >= task.startDate
        }
    }
    func path(_ id: UUID) -> String {
        var current: UUID? = id
        var names: [String] = []
        var visited = Set<UUID>()
        while let key = current, visited.insert(key).inserted, let area = areas.first(where: { $0.id == key }) {
            names.insert(area.name, at: 0); current = area.parentID
        }
        return names.joined(separator: " / ")
    }
    mutating func removeArea(_ id: UUID) throws {
        guard !areas.contains(where: { $0.parentID == id }), !tasks.contains(where: { $0.areaID == id }) else { throw SiteDataError.referenced }
        areas.removeAll { $0.id == id }
    }
    mutating func removeTask(_ id: UUID) throws {
        guard !tasks.contains(where: { $0.predecessorIDs.contains(id) }) else { throw SiteDataError.referenced }
        tasks.removeAll { $0.id == id }
    }
    func deadlines(_ date: String) -> [SiteTask] {
        tasks.filter { $0.endDate == date && $0.status != .done }.sorted { $0.title < $1.title }
    }
}
