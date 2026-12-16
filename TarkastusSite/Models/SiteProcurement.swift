import Foundation
struct SiteSupplier: SiteRecord {
    var id = UUID()
    var name = ""
    var contact = ""
    var modifiedAt = Date()
}
enum SitePurchaseStatus: String, Codable, CaseIterable {
    case planned, ordered, canceled
    var label: Int { self == .planned ? 67 : self == .ordered ? 196 : 197 }
}
struct SiteDelivery: SiteRecord {
    var id = UUID()
    var date = SiteDate.key(Date())
    var accepted = ""
    var rejected = "0"
    var reference = ""
    var receivedBy = ""
    var notes = ""
    var modifiedAt = Date()
}
struct SitePurchase: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var supplierID: UUID
    var description = ""
    var quantity = ""
    var unit = ""
    var unitCost = ""
    var vat = ""
    var currency = "EUR"
    var date = SiteDate.key(Date())
    var expectedDate = ""
    var status: SitePurchaseStatus = .planned
    var reference = ""
    var notes = ""
    var deliveries: [SiteDelivery] = []
    var modifiedAt = Date()
    var amounts: SiteAmounts? {
        var line = SiteEstimateLine()
        line.description = description; line.quantity = quantity; line.unit = unit
        line.unitCost = unitCost; line.vat = vat
        return line.amounts(currency)
    }
    var remaining: Decimal {
        (SiteMoney.decimal(quantity) ?? 0) - deliveries.reduce(Decimal.zero) { $0 + (SiteMoney.decimal($1.accepted) ?? 0) }
    }
    var valid: Bool {
        guard amounts != nil, SiteDate.valid(date), expectedDate.isEmpty || (SiteDate.valid(expectedDate) && expectedDate >= date),
              Set(deliveries.map(\.id)).count == deliveries.count, deliveries.isEmpty || status == .ordered,
              let quantity = SiteMoney.decimal(quantity) else { return false }
        var rest = quantity
        for d in deliveries {
            guard SiteDate.valid(d.date), d.date >= date,
                  !d.reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !d.receivedBy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let a = SiteMoney.decimal(d.accepted), let r = SiteMoney.decimal(d.rejected), a+r > 0, a+r <= rest,
                  r == 0 || !d.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            rest -= a
        }
        return true
    }
}
struct SiteStockMove: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var material = ""
    var unit = ""
    var date = SiteDate.key(Date())
    var quantity = ""
    var receipt = true
    var notes = ""
    var modifiedAt = Date()
    var valid: Bool {
        !material.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && material.count <= 200 &&
        !unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && unit.count <= 40 &&
        SiteDate.valid(date) && (SiteMoney.decimal(quantity) ?? 0) > 0
    }
}
struct SiteStockKey: Hashable {
    let projectID: UUID
    let material: String
    let unit: String
    init(projectID: UUID, material: String, unit: String) {
        self.projectID = projectID
        func normalize(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() }
        self.material = normalize(material); self.unit = normalize(unit)
    }
}
struct SiteStockRule: Codable, Equatable, Identifiable {
    var id = UUID()
    var projectID: UUID
    var material = ""
    var unit = ""
    var minimum = ""
    var barcode = ""
    var key: SiteStockKey { SiteStockKey(projectID: projectID, material: material, unit: unit) }
    var valid: Bool {
        !key.material.isEmpty && material.count <= 200 &&
        !key.unit.isEmpty && unit.count <= 40 &&
        (minimum.isEmpty || SiteMoney.decimal(minimum) != nil) &&
        Self.validBarcode(barcode)
    }
    static func validBarcode(_ code: String) -> Bool {
        code.isEmpty || (code.count <= 256 && code == code.trimmingCharacters(in: .whitespacesAndNewlines) &&
            !code.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) })
    }
}
struct SiteStockBalance: Identifiable {
    var id: SiteStockKey { key }
    let key: SiteStockKey
    let quantity: Decimal
}
struct SiteProcurement: Codable, Equatable {
    var suppliers: [SiteSupplier] = []
    var purchases: [SitePurchase] = []
    var moves: [SiteStockMove] = []
    // Optional for compatibility with existing archives and backups.
    var stockRules: [SiteStockRule]? = nil
    private struct Movement {
        let key: SiteStockKey
        let date: String
        let quantity: Decimal
    }
    private var movements: [Movement] {
        let delivered = purchases.flatMap { p in
            p.deliveries.map { d in Movement(key: SiteStockKey(projectID: p.projectID, material: p.description, unit: p.unit), date: d.date, quantity: SiteMoney.decimal(d.accepted) ?? 0) }
        }
        return delivered + moves.map { m in
            Movement(key: SiteStockKey(projectID: m.projectID, material: m.material, unit: m.unit), date: m.date, quantity: (SiteMoney.decimal(m.quantity) ?? 0) * (m.receipt ? 1 : -1))
        }
    }
    func balances(project: UUID, through: String = SiteDate.key(Date())) -> [SiteStockBalance] {
        var quantities = Dictionary(grouping: movements.filter { $0.key.projectID == project && $0.date <= through }, by: \.key)
            .mapValues { $0.reduce(Decimal.zero) { $0 + $1.quantity } }
        for rule in stockRules ?? [] where rule.projectID == project {
            if quantities[rule.key] == nil { quantities[rule.key] = 0 }
        }
        return quantities.map { SiteStockBalance(key: $0.key, quantity: $0.value) }
            .sorted { ($0.key.material, $0.key.unit) < ($1.key.material, $1.key.unit) }
    }
    func rule(for key: SiteStockKey) -> SiteStockRule? {
        (stockRules ?? []).first { $0.key == key }
    }
    func rule(project: UUID, barcode: String) -> SiteStockRule? {
        guard !barcode.isEmpty else { return nil }
        return (stockRules ?? []).first { $0.projectID == project && $0.barcode == barcode }
    }
    func low(_ balance: SiteStockBalance) -> Bool {
        guard let rule = rule(for: balance.key), let minimum = SiteMoney.decimal(rule.minimum), minimum > 0 else { return false }
        return balance.quantity < minimum
    }
    mutating func saveRule(_ rule: SiteStockRule) throws {
        guard rule.valid else { throw SiteDataError.invalid }
        var rules = stockRules ?? []
        guard !rules.contains(where: {
            $0.id != rule.id && ($0.key == rule.key ||
                (!rule.barcode.isEmpty && $0.projectID == rule.projectID && $0.barcode == rule.barcode))
        }) else { throw SiteDataError.invalid }
        rules.removeAll { $0.id == rule.id }
        if !rule.barcode.isEmpty || !rule.minimum.isEmpty { rules.append(rule) }
        stockRules = rules.isEmpty ? nil : rules
    }
    func validate(projects: Set<UUID>) throws {
        let rules = stockRules ?? []
        guard Set(rules.map(\.id)).count == rules.count, Set(rules.map(\.key)).count == rules.count,
              rules.allSatisfy({ projects.contains($0.projectID) && $0.valid }) else { throw SiteDataError.invalid }
        for group in Dictionary(grouping: rules.filter { !$0.barcode.isEmpty }, by: \.projectID).values {
            guard Set(group.map(\.barcode)).count == group.count else { throw SiteDataError.invalid }
        }
        let supplierIDs = Set(suppliers.map(\.id))
        guard supplierIDs.count == suppliers.count, suppliers.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              Set(purchases.map(\.id)).count == purchases.count, Set(moves.map(\.id)).count == moves.count,
              purchases.allSatisfy({ projects.contains($0.projectID) && supplierIDs.contains($0.supplierID) && $0.valid }),
              moves.allSatisfy({ projects.contains($0.projectID) && $0.valid }) else { throw SiteDataError.invalid }
        for rows in Dictionary(grouping: movements, by: \.key).values {
            let days = Dictionary(grouping: rows, by: \.date)
            var balance = Decimal.zero
            for day in days.keys.sorted() {
                balance += (days[day] ?? []).reduce(Decimal.zero) { $0 + $1.quantity }
                guard balance >= 0 else { throw SiteDataError.invalid }
            }
        }
    }
    mutating func savePurchase(_ p: SitePurchase) throws {
        if let old = purchases.first(where: { $0.id == p.id }) {
            guard old.status != .canceled else { throw SiteDataError.invalid }
            if old.status == .ordered {
                var comparable = p
                comparable.status = old.status; comparable.expectedDate = old.expectedDate
                comparable.notes = old.notes; comparable.modifiedAt = old.modifiedAt
                comparable.deliveries = old.deliveries
                guard comparable == old, p.deliveries.starts(with: old.deliveries),
                      p.status != .planned, p.status != .canceled || p.deliveries.isEmpty else { throw SiteDataError.invalid }
            }
        } else if p.status != .planned || !p.deliveries.isEmpty { throw SiteDataError.invalid }
        SiteArchive.upsert(p, in: &purchases)
    }
    mutating func removeSupplier(_ id: UUID) throws {
        guard !purchases.contains(where: { $0.supplierID == id }) else { throw SiteDataError.referenced }
        suppliers.removeAll { $0.id == id }
    }
    mutating func removePurchase(_ id: UUID) throws {
        guard let p = purchases.first(where: { $0.id == id }), p.status == .planned, p.deliveries.isEmpty else { throw SiteDataError.referenced }
        purchases.removeAll { $0.id == id }
    }
}
