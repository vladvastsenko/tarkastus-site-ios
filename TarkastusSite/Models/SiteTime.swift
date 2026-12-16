import Foundation

struct SiteWorker: SiteRecord {
    var id = UUID()
    var name = ""
    var employer = ""
    var hourlyRate = ""
    var currency = "EUR"
    var createdAt = Date()
    var modifiedAt = Date()
}
struct SiteClock {
    let wall: Date
    let uptime: TimeInterval
    static var now: Self { Self(wall: Date(), uptime: ProcessInfo.processInfo.systemUptime) }
}
struct SiteShift: SiteRecord {
    var id = UUID()
    var workerID: UUID
    var projectID: UUID
    var areaID: UUID? = nil
    var taskID: UUID? = nil
    var start: Date
    var end: Date
    var breakSeconds: TimeInterval = 0
    var hourlyRate = ""
    var currency = "EUR"
    var notes = ""
    var autoStopped = false
    var createdAt = Date()
    var modifiedAt = Date()
    var worked: TimeInterval { end.timeIntervalSince(start) - breakSeconds }
    var valid: Bool {
        let span = end.timeIntervalSince(start)
        return span.isFinite && span > 0 && span <= 86400 && breakSeconds.isFinite &&
            breakSeconds >= 0 && breakSeconds <= span && SiteTimeBook.validRate(hourlyRate) &&
            SiteTimeBook.currencies.contains(currency)
    }
    func overlaps(_ other: Self) -> Bool {
        workerID == other.workerID && id != other.id && start < other.end && other.start < end
    }
}
struct SiteTimer: Codable, Equatable, Identifiable {
    static let maximum: TimeInterval = 12 * 3600
    var id = UUID()
    let workerID: UUID
    let projectID: UUID
    var areaID: UUID? = nil
    var taskID: UUID? = nil
    let start: Date
    var anchor: Date
    var uptime: TimeInterval
    var total: TimeInterval = 0
    var breaks: TimeInterval = 0
    var paused = false
    let hourlyRate: String
    let currency: String
    init(worker: SiteWorker, projectID: UUID, clock: SiteClock, areaID: UUID? = nil, taskID: UUID? = nil) {
        self.areaID = areaID; self.taskID = taskID
        workerID = worker.id; self.projectID = projectID; start = clock.wall
        anchor = clock.wall; uptime = clock.uptime; hourlyRate = worker.hourlyRate; currency = worker.currency
    }
    var valid: Bool {
        total.isFinite && breaks.isFinite && uptime.isFinite && uptime >= 0 && total >= 0 &&
        total <= Self.maximum && breaks >= 0 && breaks <= total &&
        SiteTimeBook.validRate(hourlyRate) && SiteTimeBook.currencies.contains(currency)
    }
    func duration(_ clock: SiteClock) throws -> (total: TimeInterval, breaks: TimeInterval) {
        let wall = clock.wall.timeIntervalSince(anchor)
        let monotonic = clock.uptime - uptime
        // Use monotonic time only when the boot-time estimate is consistent.
        // Across a device reboot use elapsed wall time; reject backward jumps.
        let delta = monotonic >= 0 && abs(wall - monotonic) < 10 ? monotonic : wall
        guard valid, delta.isFinite, delta >= 0 else { throw SiteDataError.invalid }
        let elapsed = min(delta, Self.maximum - total)
        return (total + elapsed, breaks + (paused ? elapsed : 0))
    }
    mutating func changePause(_ pause: Bool, clock: SiteClock) throws {
        let d = try duration(clock)
        total = d.total; breaks = d.breaks
        anchor = clock.wall; uptime = clock.uptime; paused = pause
    }
    func completed(_ clock: SiteClock) throws -> SiteShift {
        let d = try duration(clock)
        guard d.total > 0 else { throw SiteDataError.invalid }
        return SiteShift(id: id, workerID: workerID, projectID: projectID, areaID: areaID, taskID: taskID, start: start,
                         end: start.addingTimeInterval(d.total), breakSeconds: d.breaks,
                         hourlyRate: hourlyRate, currency: currency, autoStopped: d.total >= Self.maximum)
    }
}
struct SiteTimeBook: Codable, Equatable {
    static let currencies = SiteMoney.currencies
    var workers: [SiteWorker] = []
    var shifts: [SiteShift] = []
    var timers: [SiteTimer] = []
    // Optional for backwards-compatible decoding; older archives keep all saved shifts unchanged.
    var stoppedForReview: [SiteShift]? = nil
    var reviews: [SiteShift] { stoppedForReview ?? [] }
    static func validRate(_ raw: String) -> Bool {
        if raw.isEmpty { return true }
        let s = raw.replacingOccurrences(of: ",", with: ".")
        guard s.range(of: #"^[0-9]{1,9}(\.[0-9]{1,4})?$"#, options: .regularExpression) != nil,
              let n = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) else { return false }
        return n >= 0
    }
    static func time(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < 1e10 else { return "—" }
        let n = Int(seconds)
        return String(format: "%d:%02d:%02d", n / 3600, (n / 60) % 60, n % 60)
    }
    func validate(projects: Set<UUID>) throws {
        let ids = Set(workers.map(\.id))
        guard ids.count == workers.count,
              Set(shifts.map(\.id)).count == shifts.count,
              Set(timers.map(\.id)).count == timers.count,
              Set(timers.map(\.workerID)).count == timers.count,
              Set(shifts.map(\.id)).isDisjoint(with: timers.map(\.id)),
              Set(reviews.map(\.id)).count == reviews.count,
              Set(reviews.map(\.workerID)).count == reviews.count,
              Set(reviews.map(\.id)).isDisjoint(with: shifts.map(\.id)),
              Set(reviews.map(\.id)).isDisjoint(with: timers.map(\.id)),
              Set(reviews.map(\.workerID)).isDisjoint(with: timers.map(\.workerID)),
              workers.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && Self.validRate($0.hourlyRate) && Self.currencies.contains($0.currency) }),
              (shifts + reviews).allSatisfy({ ids.contains($0.workerID) && projects.contains($0.projectID) && $0.valid }),
              timers.allSatisfy({ ids.contains($0.workerID) && projects.contains($0.projectID) && $0.valid }) else { throw SiteDataError.invalid }
        let sorted = shifts.sorted { $0.start < $1.start }
        var ends: [UUID: Date] = [:]
        for s in sorted {
            if let end = ends[s.workerID], end > s.start { throw SiteDataError.invalid }
            ends[s.workerID] = s.end
        }
        for timer in timers {
            guard !shifts.contains(where: { $0.workerID == timer.workerID && $0.end > timer.start }) else { throw SiteDataError.invalid }
        }
    }
    mutating func start(_ ids: Set<UUID>, project: UUID, clock: SiteClock, areaID: UUID? = nil, taskID: UUID? = nil) throws {
        guard !ids.isEmpty else { throw SiteDataError.invalid }
        try reconcile(clock)
        guard ids.allSatisfy({ id in workers.contains(where: { $0.id == id }) && !timers.contains(where: { $0.workerID == id }) && !reviews.contains(where: { $0.workerID == id }) && !shifts.contains(where: { $0.workerID == id && $0.end > clock.wall }) }) else { throw SiteDataError.invalid }
        timers += workers.filter { ids.contains($0.id) }.map { SiteTimer(worker: $0, projectID: project, clock: clock, areaID: areaID, taskID: taskID) }
    }
    mutating func pause(_ id: UUID, clock: SiteClock) throws {
        try reconcile(clock)
        guard let i = timers.firstIndex(where: { $0.id == id }) else { return }
        let next = !timers[i].paused
        try timers[i].changePause(next, clock: clock)
    }
    mutating func stop(_ id: UUID, clock: SiteClock) throws {
        guard let i = timers.firstIndex(where: { $0.id == id }) else { return }
        let shift = try timers[i].completed(clock)
        stoppedForReview = reviews + [shift]
        timers.remove(at: i)
    }
    mutating func confirmReview(_ edited: SiteShift, projects: Set<UUID>) throws {
        guard let original = reviews.first(where: { $0.id == edited.id }),
              edited.workerID == original.workerID, edited.projectID == original.projectID,
              edited.areaID == original.areaID, edited.taskID == original.taskID,
              edited.hourlyRate == original.hourlyRate, edited.currency == original.currency,
              edited.autoStopped == original.autoStopped else { throw SiteDataError.invalid }
        var next = self
        next.stoppedForReview = next.reviews.filter { $0.id != edited.id }
        next.shifts.append(edited)
        try next.validate(projects: projects)
        self = next
    }
    mutating func discardReview(_ id: UUID) throws {
        guard reviews.contains(where: { $0.id == id }) else { throw SiteDataError.invalid }
        stoppedForReview = reviews.filter { $0.id != id }
    }
    mutating func reconcile(_ clock: SiteClock) throws {
        // A clock anomaly on one worker must not block automatic completion
        // of unrelated valid timers. Preserve the affected timer for review.
        let dueIDs = timers.compactMap { timer -> UUID? in
            guard let duration = try? timer.duration(clock), duration.total >= SiteTimer.maximum else { return nil }
            return timer.id
        }
        for id in dueIDs { try stop(id, clock: clock) }
    }
    func due(_ clock: SiteClock) -> Bool {
        timers.contains { ((try? $0.duration(clock).total) ?? 0) >= SiteTimer.maximum }
    }
    func validateLinks(plan: SitePlan?) throws {
        func valid(_ project: UUID, _ area: UUID?, _ task: UUID?) -> Bool {
            if let area, !(plan?.areas.contains { $0.id == area && $0.projectID == project } ?? false) { return false }
            if let task {
                guard let record = plan?.tasks.first(where: { $0.id == task && $0.projectID == project }) else { return false }
                if let area, let taskArea = record.areaID, area != taskArea { return false }
            }
            return true
        }
        guard (shifts + reviews).allSatisfy({ valid($0.projectID,$0.areaID,$0.taskID) }),
              timers.allSatisfy({ valid($0.projectID,$0.areaID,$0.taskID) }) else { throw SiteDataError.invalid }
    }
    func workersOnSite(day: String, calendar: Calendar = SiteDate.localGregorian, clock: SiteClock = .now) -> Int {
        let active = timers.filter { SiteDate.key($0.start,calendar:calendar) <= day && SiteDate.key(clock.wall,calendar:calendar) == day }.map(\.workerID)
        return Set(active).count
    }
    /// One local transaction for all chosen workers; partial overlap failures write nothing.
    mutating func addManualCrewShift(_ template: SiteShift, workerIDs: Set<UUID>, newWorker: SiteWorker?,
                                     projects: Set<UUID>) throws {
        var next = self
        var selected = workerIDs
        if let newWorker {
            guard !next.workers.contains(where: { $0.id == newWorker.id }) else { throw SiteDataError.invalid }
            next.workers.append(newWorker)
            selected.insert(newWorker.id)
        }
        let members = next.workers.filter { selected.contains($0.id) }
        guard !selected.isEmpty, members.count == selected.count else { throw SiteDataError.invalid }
        for worker in members {
            var shift = template
            shift.id = UUID()
            shift.workerID = worker.id
            shift.hourlyRate = worker.hourlyRate
            shift.currency = worker.currency
            shift.autoStopped = false
            next.shifts.append(shift)
        }
        try next.validate(projects: projects)
        self = next
    }
    mutating func removeWorker(_ id: UUID) throws {
        guard !shifts.contains(where: { $0.workerID == id }), !reviews.contains(where: { $0.workerID == id }), !timers.contains(where: { $0.workerID == id }) else { throw SiteDataError.referenced }
        workers.removeAll { $0.id == id }
    }
}
