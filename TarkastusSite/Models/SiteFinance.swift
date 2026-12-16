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


// Port of the conservative Android receipt parser: no guessed tax or currency.
enum SiteReceiptParser {
    struct Suggestion: Equatable {
        var date: String?
        var gross: String?
        var vat: String?
        var net: String?
        var currency: String?
    }
    private static let total = #"^(?:grand\s+total|total\s+(?:due|incl\.?\s*vat)|total|yhteensä|maksettava|loppusumma|kokku|tasuda|summa|att betala|summa att betala|zu zahlen|gesamtbetrag|total ttc|importe total|totale|razem|suma|celkem|итого|разом)\s*[:=]?\s*(.*)$"#
    private static let tax = #"^(?:vat(?:\s+(?:total|amount))?|total\s+vat|alv(?:\s+(?:yhteensä|määrä))?|käibemaks|km|moms|mwst\.?|ust\.?|tva|iva|pdv|ddv|dph|pvm|pvn|ндс|пдв)\s*[:=]?\s*(.*)$"#
    private static func groups(_ pattern: String, _ text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { i in
                Range(match.range(at: i), in: text).map { String(text[$0]) } ?? ""
            }
        }
    }
    private static func amount(_ value: String) -> Decimal? {
        let currencies = SiteMoney.currencies.joined(separator: "|") + "|€|£|₽"
        let pattern = #"^\s*(?:"# + currencies + #")?\s*([0-9]{1,9}[.,][0-9]{2})\s*(?:"# + currencies + #")?\s*$"#
        guard let match = groups(pattern, value).first, match.count == 2 else { return nil }
        return SiteMoney.decimal(match[1])
    }
    private static func uniqueAmount(_ lines: [String], pattern: String) -> Decimal? {
        var values = Set<Decimal>()
        for i in lines.indices {
            guard let match = groups(pattern, lines[i]).first, match.count == 2 else { continue }
            let rest = match[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if let value = amount(rest.isEmpty && i + 1 < lines.count ? lines[i+1] : rest) { values.insert(value) }
        }
        return values.count == 1 ? values.first : nil
    }
    static func parse(_ text: String) -> Suggestion {
        let lines = Array(String(text.prefix(100_000)).components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(2000))
        var dates = Set<String>()
        for line in lines {
            for m in groups(#"(?<![0-9])([0-9]{4})-([0-9]{2})-([0-9]{2})(?![0-9])"#, line) {
                let value = m[0]
                if SiteDate.valid(value) { dates.insert(value) }
            }
            for m in groups(#"(?<![0-9])([0-9]{1,2})\.([0-9]{1,2})\.([0-9]{4})(?![0-9])"#, line) {
                guard let day = Int(m[1]), let month = Int(m[2]), let year = Int(m[3]) else { continue }
                let value = String(format: "%04d-%02d-%02d", year, month, day)
                if SiteDate.valid(value) { dates.insert(value) }
            }
        }
        let upper = lines.joined(separator: "\n").uppercased()
        var currencies = Set(SiteMoney.currencies.filter { !groups("(?<![A-Z])" + $0 + "(?![A-Z])", upper).isEmpty })
        if upper.contains("€") { currencies.insert("EUR") }
        if upper.contains("£") { currencies.insert("GBP") }
        if upper.contains("₽") { currencies.insert("RUB") }
        let gross = uniqueAmount(lines, pattern: total).flatMap { $0 > 0 ? $0 : nil }
        let vat = uniqueAmount(lines, pattern: tax).flatMap { value in gross.map { value >= 0 && value < $0 } == true ? value : nil }
        let net = gross.flatMap { g in vat.map { g - $0 } }
        func string(_ v: Decimal?) -> String? { v.map { NSDecimalNumber(decimal: $0).stringValue } }
        return Suggestion(date: dates.count == 1 ? dates.first : nil, gross: string(gross),
                          vat: string(vat), net: string(net), currency: currencies.count == 1 ? currencies.first : nil)
    }
}
