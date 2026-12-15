import Foundation

enum SiteMoney {
    static let currencies = ["EUR","USD","GBP","SEK","NOK","DKK","PLN","CZK","RON","HUF","CHF","BGN","ISK","UAH","RUB"]
    static func decimal(_ raw: String) -> Decimal? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard s.range(of: #"^[0-9]{1,9}(\.[0-9]{1,4})?$"#, options: .regularExpression) != nil else { return nil }
        return Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))
    }
    static func round(_ value: Decimal, currency: String) -> Decimal {
        var input = value, output = Decimal()
        NSDecimalRound(&output, &input, currency == "ISK" ? 0 : 2, .plain)
        return output
    }
    static func amount(_ raw: String, currency: String) -> Decimal? {
        guard currencies.contains(currency), let n = decimal(raw), round(n, currency: currency) == n else { return nil }
        return n
    }
    static func display(_ n: Decimal, _ currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = currency == "ISK" ? 0 : 2
        formatter.maximumFractionDigits = formatter.minimumFractionDigits
        return (formatter.string(from: NSDecimalNumber(decimal: round(n, currency: currency))) ?? NSDecimalNumber(decimal: n).stringValue) + " " + currency
    }
}
enum SiteCostCategory: String, Codable, CaseIterable {
    case labor, material, equipment, subcontract, other
    var label: Int { 90 + (Self.allCases.firstIndex(of: self) ?? 4) }
}
struct SiteAmounts: Equatable {
    var cost: Decimal = 0
    var net: Decimal = 0
    var vat: Decimal = 0
    var gross: Decimal { net + vat }
    var profit: Decimal { net - cost }
    static func + (a: Self, b: Self) -> Self { Self(cost: a.cost+b.cost, net: a.net+b.net, vat: a.vat+b.vat) }
}
struct SiteEstimateLine: SiteRecord {
    var id = UUID()
    var description = ""
    var category: SiteCostCategory = .material
    var quantity = "1"
    var unit = ""
    var unitCost = ""
    var markup = "0"
    var vat = ""
    var modifiedAt = Date()
    func amounts(_ currency: String) -> SiteAmounts? {
        guard SiteMoney.currencies.contains(currency), !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let q = SiteMoney.decimal(quantity), q > 0, let p = SiteMoney.decimal(unitCost),
              let m = SiteMoney.decimal(markup), m <= 10000, let tax = SiteMoney.decimal(vat), tax <= 100 else { return nil }
        let raw = q*p
        let net = SiteMoney.round(raw*(1+m/100), currency: currency)
        return SiteAmounts(cost: SiteMoney.round(raw, currency: currency), net: net, vat: SiteMoney.round(net*tax/100, currency: currency))
    }
}
struct SiteEstimate: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var title = ""
    var currency = "EUR"
    var date = SiteDate.key(Date())
    var validUntil = ""
    var terms = ""
    var lines: [SiteEstimateLine] = []
    var modifiedAt = Date()
    var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && SiteMoney.currencies.contains(currency) &&
        SiteDate.valid(date) && (validUntil.isEmpty || (SiteDate.valid(validUntil) && validUntil >= date)) &&
        Set(lines.map(\.id)).count == lines.count && lines.allSatisfy { $0.amounts(currency) != nil }
    }
    var total: SiteAmounts { lines.compactMap { $0.amounts(currency) }.reduce(SiteAmounts(), +) }
}
enum SiteFinanceDirection: String, Codable, CaseIterable { case income, expense
    var label: Int { self == .income ? 130 : 131 }
}
struct SiteFinanceEntry: SiteRecord {
    var id = UUID()
    var projectID: UUID
    var direction: SiteFinanceDirection = .expense
    var category: SiteCostCategory = .material
    var date = SiteDate.key(Date())
    var description = ""
    var receipts: [SitePhoto]? = nil
    var counterparty = ""
    var reference = ""
    var currency = "EUR"
    var net = ""
    var vat = ""
    var modifiedAt = Date()
    var valid: Bool {
        guard SitePhoto.validList(receipts), SiteDate.valid(date), !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let n = SiteMoney.amount(net, currency: currency), n > 0,
              let v = SiteMoney.amount(vat, currency: currency), v <= n else { return false }
        return true
    }
}
struct SiteFinanceBalance {
    var income = SiteAmounts()
    var expense = SiteAmounts()
    var net: Decimal { income.net - expense.net }
    var gross: Decimal { income.gross - expense.gross }
}
struct SiteFinance: Codable, Equatable {
    var estimates: [SiteEstimate] = []
    var entries: [SiteFinanceEntry] = []
    func validate(projects: Set<UUID>) throws {
        guard Set(estimates.map(\.id)).count == estimates.count, Set(entries.map(\.id)).count == entries.count,
              estimates.allSatisfy({ projects.contains($0.projectID) && $0.valid }),
              entries.allSatisfy({ projects.contains($0.projectID) && $0.valid }) else { throw SiteDataError.invalid }
    }
    func balance(project: UUID, currency: String) -> SiteFinanceBalance {
        var b = SiteFinanceBalance()
        for e in entries where e.projectID == project && e.currency == currency && e.valid {
            let a = SiteAmounts(net: SiteMoney.amount(e.net, currency: currency) ?? 0, vat: SiteMoney.amount(e.vat, currency: currency) ?? 0)
            if e.direction == .income { b.income = b.income + a } else { b.expense = b.expense + a }
        }
        return b
    }
}
