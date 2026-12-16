import Foundation

enum SiteReportKind: String, CaseIterable {
    case diary, time, tasks, finance, estimates, purchases, stock, safety, defects, handover, warranty, checklists, meetings
    var label: Int {
        switch self {
        case .diary: return 3
        case .time: return 43
        case .tasks: return 64
        case .finance: return 129
        case .estimates: return 105
        case .purchases: return 191
        case .stock: return 382
        case .safety: return 154
        case .defects: return 390
        case .handover: return 208
        case .warranty: return 218
        case .checklists: return 376
        case .meetings: return -1
        }
    }
    func title(language: String, label: (Int) -> String) -> String {
        if self == .meetings { return SitePDFWords.text(4,language) }
        return label(self.label)
    }
}
struct SiteReportContent {
    struct Photos {
        var title: String
        var items: [SitePhoto]
    }
    var title: String
    var lines: [String] = []
    var photos: [Photos] = []
}
enum SiteReportBuilder {
    static func build(_ kind: SiteReportKind, archive: SiteArchive, projectID: UUID, language: String, currency: String,
                      from: String = "", to: String = "", includePhotos: Bool = true, includeProfile: Bool = false,
                      label: (Int) -> String) throws -> SiteReportContent {
        guard let project = archive.projects.first(where: { $0.id == projectID }),
              (from.isEmpty || SiteDate.valid(from)), (to.isEmpty || SiteDate.valid(to)),
              (from.isEmpty || to.isEmpty || from <= to), SiteMoney.currencies.contains(currency) else { throw SiteDataError.invalid }
        let title = kind.title(language: language, label: label)
        var content = SiteReportContent(title: title)
        func present(_ value:String)->Bool { !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
        func add(_ value: String) { if present(value) { content.lines.append(value) } }
        func namedField(_ name:String,_ value:String) { if present(value) { add(name+": "+value) } }
        func field(_ key: Int, _ value: String) { namedField(label(key),value) }
        func joined(_ values:[String],separator:String=" · ")->String { values.filter(present).joined(separator:separator) }
        func money(_ n: Decimal) -> String { SiteMoney.display(n, currency) }
        func number(_ n: Decimal) -> String { NSDecimalNumber(decimal: n).stringValue }
        func inPeriod(_ day: String) -> Bool { (from.isEmpty || day >= from) && (to.isEmpty || day <= to) }
        func worker(_ id: UUID?) -> String { archive.timeBook?.workers.first(where: { $0.id == id })?.name ?? "" }
        func evidence(_ list: [SitePhoto]?, _ name: String) {
            guard includePhotos, let items = list, !items.isEmpty else { return }
            let n = content.photos.count + 1
            content.photos.append(.init(title: joined(["#\(n)",name],separator:" "), items: items))
            add(joined([label(33) + " #\(n)",name],separator:": "))
            for (i,p) in items.enumerated() where present(p.caption) { add("\(n).\(i+1) " + p.caption) }
        }
        func correction(_ c: SiteCorrection, context: String) {
            field(157, c.location); field(177, c.description); field(178, c.action); field(31, c.responsible)
            field(179, c.dueDate); field(66, c.closedDate.isEmpty ? label(183) : label(70))
            field(181, c.closedDate); field(215, c.verifiedBy); field(182, c.closureNote)
            evidence(c.beforePhotos, joined([context,c.location,label(187)]))
            evidence(c.afterPhotos, joined([context,c.location,label(188)]))
        }
        add(title)
        field(6, project.name)
        add(joined([project.street,project.city],separator:", "))
        field(5, archive.clients.first(where: { $0.id == project.clientID })?.name ?? "")
        if includeProfile {
            let p = archive.profile
            field(331, joined([p.firstName,p.lastName],separator:" "))
            field(334, p.role); add(p.company); add(p.businessID); add(p.address); add(p.phone); add(p.email)
        }
        if kind == .diary || kind == .time {
            field(39, from); field(40, to)
        }
        var records = 0
        switch kind {
        case .diary:
            for d in archive.diary.filter({ $0.projectID == projectID && inPeriod($0.date) }).sorted(by: { $0.date < $1.date }) {
                records += 1; add("\n" + d.date); field(25,d.weather)
                field(26,d.workerCount.map(String.init) ?? ""); field(31,d.responsible); field(27,d.workPerformed)
                field(28,d.deliveries); field(29,d.interruptions); field(30,d.safety); field(21,d.notes)
                evidence(d.photos, d.date)
            }
        case .time:
            let shifts = (archive.timeBook?.shifts ?? []).filter { $0.projectID == projectID && inPeriod(SiteDate.key($0.start)) }.sorted { $0.start < $1.start }
            records = shifts.count
            let f = DateFormatter(); f.locale = Locale(identifier: language); f.dateStyle = .medium; f.timeStyle = .short
            for s in shifts {
                add("\n" + worker(s.workerID)); field(47,f.string(from:s.start)); field(48,f.string(from:s.end))
                field(49,SiteTimeBook.time(s.breakSeconds)); field(51,SiteTimeBook.time(s.worked)); field(21,s.notes)
                if let id=s.areaID {field(157,archive.plan?.path(id) ?? "")}
                if let id=s.taskID {field(64,archive.plan?.tasks.first(where:{$0.id==id})?.title ?? "")}
            }
            field(63, SiteTimeBook.time(shifts.reduce(0) { $0+$1.worked }))
        case .tasks:
            for s in (archive.plan?.tasks ?? []).filter({ $0.projectID == projectID }).sorted(by: { $0.startDate < $1.startDate }) {
                records += 1; add("\n" + s.title); field(73,s.startDate); field(74,s.endDate); field(66,label(s.status.label)); field(80,String(s.progress)+"%")
                field(31,worker(s.workerID)); if let id=s.areaID { field(157,archive.plan?.path(id) ?? "") }
                field(76,s.resources); field(77,s.materials); field(78,s.risks); field(79,s.quality); field(21,s.notes)
                field(84,s.predecessorIDs.compactMap { id in archive.plan?.tasks.first(where: { $0.id == id })?.title }.joined(separator: ", "))
                if archive.plan?.conflict(s) == true { add(label(85)) }
            }
        case .finance:
            let finance = archive.finance ?? SiteFinance()
            let entries = finance.entries.filter { $0.projectID == projectID && $0.currency == currency }.sorted { $0.date < $1.date }
            records = entries.count
            let b = finance.balance(project: projectID, currency: currency)
            field(130,money(b.income.net)); field(131,money(b.expense.net)); field(132,money(b.net)); field(133,money(b.gross)); add(label(142))
            for e in entries {
                add("\n" + e.date + " · " + e.description); field(66,label(e.direction.label)); field(110,label(e.category.label))
                field(143,e.counterparty); field(144,e.reference); field(100,money(SiteMoney.decimal(e.net) ?? 0)); field(101,money(SiteMoney.decimal(e.vat) ?? 0))
                evidence(e.receipts,e.description)
            }
        case .estimates:
            for e in (archive.finance?.estimates ?? []).filter({ $0.projectID == projectID && $0.currency == currency }) {
                records += 1; add("\n" + e.title); field(13,e.date); field(108,e.validUntil); field(109,e.terms)
                for l in e.lines {
                    add(l.description); field(110,label(l.category.label)); field(95,l.quantity+" "+l.unit); field(97,l.unitCost); field(98,l.markup); field(99,l.vat)
                    if let a=l.amounts(currency) { field(102,money(a.gross)) }
                }
                field(97,money(e.total.cost)); field(100,money(e.total.net)); field(101,money(e.total.vat)); field(102,money(e.total.gross)); field(103,money(e.total.profit))
            }
        case .purchases:
            let procurement = archive.procurement ?? SiteProcurement()
            for p in procurement.purchases.filter({ $0.projectID == projectID && $0.currency == currency }) {
                records += 1; add("\n" + p.description); field(192,procurement.suppliers.first(where: { $0.id == p.supplierID })?.name ?? "")
                field(13,p.date); field(203,p.expectedDate); field(66,label(p.status.label)); field(95,p.quantity+" "+p.unit); field(202,number(p.remaining)+" "+p.unit)
                if let a=p.amounts { field(102,money(a.gross)) }
                field(204,p.reference); field(21,p.notes)
                for d in p.deliveries { add(d.date); field(198,d.accepted); field(199,d.rejected); field(204,d.reference); field(205,d.receivedBy); field(21,d.notes) }
            }
            add(label(206))
        case .stock:
            let p = archive.procurement ?? SiteProcurement()
            for b in p.balances(project: projectID) { records += 1; add(b.key.material+" · "+number(b.quantity)+" "+b.key.unit) }
            for m in p.moves.filter({ $0.projectID == projectID }).sorted(by: { $0.date < $1.date }) {
                add(m.date+" · "+m.material+" · "+(m.receipt ? "+" : "−")+m.quantity+" "+m.unit); field(21,m.notes)
            }
        case .safety:
            for r in (archive.safetyBook?.rounds ?? []).filter({ $0.projectID == projectID }) {
                records += 1; add("\n"+r.date+" · "+r.method.rawValue); field(175,r.participants); field(176,r.scope); field(21,r.notes)
                field(158,String(r.correct)); field(159,String(r.incorrect)); field(160,r.score.map { number($0)+"%" } ?? "")
                for c in r.counts { add(c.zone+" · "+label(r.method.label(c.category))+" · "+String(c.correct)+" / "+String(c.incorrect)) }
                for f in r.findings {
                    field(110,label(r.method.label(f.category))); field(157,f.zone); field(177,f.description); field(178,f.action); field(31,f.responsible)
                    if f.immediateDanger { add(label(180)) }
                    field(179,f.dueDate); field(181,f.closedDate); field(182,f.closureNote)
                    evidence(f.beforePhotos,joined([f.zone,label(187)])); evidence(f.afterPhotos,joined([f.zone,label(188)]))
                }
            }
            add(label(185))
        case .defects:
            for d in (archive.safetyBook?.defects ?? []).filter({ $0.projectID == projectID }) {
                records += 1; add("\n"+d.date+" · "+label(d.kind.label)); field(157,d.location)
                if let id=d.areaID { field(157,archive.plan?.path(id) ?? "") }
                field(177,d.description); field(178,d.action); field(31,worker(d.workerID)); field(179,d.dueDate); field(181,d.closedDate); field(215,d.verifiedBy); field(182,d.closureNote)
                evidence(d.photos,d.description)
            }
        case .handover:
            for h in (archive.qualityBook?.handovers ?? []).filter({ $0.projectID == projectID }) {
                records += 1; add("\n"+h.title); field(13,h.date); field(175,h.participants); field(176,h.scope); field(21,h.notes)
                field(66,label(h.decision.label)); field(121,h.decisionDate); field(122,h.decidedBy); field(123,h.reference)
                for c in h.defects {
                    if h.decision != .draft { field(216,h.openAtDecision.contains(c.id) ? label(183) : label(70)) }
                    correction(c,context:h.title)
                }
            }
        case .warranty:
            for w in (archive.qualityBook?.warranties ?? []).filter({ $0.projectID == projectID }) {
                records += 1; add("\n"+w.title); field(176,w.scope); field(223,w.provider); field(123,w.reference); field(73,w.startDate); field(74,w.endDate); field(21,w.notes)
                for e in w.events { add(e.date+" · "+label(e.kind.label)); correction(e.correction,context:w.title) }
            }
            add(label(228))
        case .checklists:
            for c in (archive.qualityBook?.checklists ?? []).filter({ $0.projectID == projectID }) {
                records += 1; add("\n"+c.title+" · "+c.date); field(70,"\(c.checks.filter{$0}.count)/\(c.items.count)")
                for i in c.items.indices { add("\(i+1). "+c.items[i]+" — "+label(c.checks[i] ? 70 : 381)) }
                field(21,c.notes)
            }
        case .meetings:
            for m in (archive.qualityBook?.meetings ?? []).filter({ $0.projectID == projectID }) {
                records += 1; add("\n"+m.title+" · "+m.date); field(175,m.participants)
                namedField(SitePDFWords.text(5,language),m.agenda)
                namedField(SitePDFWords.text(6,language),m.decisions); field(21,m.notes)
            }
        }
        guard records > 0 else { throw SiteDataError.invalid }
        return content
    }
}


// The customer package deliberately excludes internal estimates, time and expense
// records. No signatures or personal profile fields are added automatically.
enum SiteBundlePolicy {
    struct Choice: Identifiable {
        let kind: SiteReportKind
        let currency: String
        var recordID: UUID? = nil
        var recordTitle: String = ""
        var id: String { kind.rawValue + "-" + currency + (recordID.map { "-" + $0.uuidString } ?? "") }
    }
    static func choices(_ archive: SiteArchive, project: UUID, internalArchive: Bool) -> [Choice] {
        let quality = archive.qualityBook ?? SiteQualityBook()
        var result = quality.handovers.filter { $0.projectID == project && (internalArchive || $0.decision != .draft) }.map {
            Choice(kind:.handover,currency:"EUR",recordID:$0.id,recordTitle:$0.title)
        }
        result += quality.warranties.filter { $0.projectID == project }.map {
            Choice(kind:.warranty,currency:"EUR",recordID:$0.id,recordTitle:$0.title)
        }
        guard internalArchive else { return result }
        func add(_ kind: SiteReportKind, _ present: Bool) {
            if present { result.append(Choice(kind:kind,currency:"EUR")) }
        }
        add(.diary,archive.diary.contains{$0.projectID==project})
        add(.time,(archive.timeBook?.shifts ?? []).contains{$0.projectID==project})
        add(.tasks,(archive.plan?.tasks ?? []).contains{$0.projectID==project})
        add(.safety,(archive.safetyBook?.rounds ?? []).contains{$0.projectID==project})
        add(.defects,(archive.safetyBook?.defects ?? []).contains{$0.projectID==project})
        add(.stock,!(archive.procurement?.balances(project:project) ?? []).isEmpty)
        add(.checklists,quality.checklists.contains{$0.projectID==project})
        add(.meetings,quality.meetings.contains{$0.projectID==project})
        for currency in SiteMoney.currencies {
            if (archive.finance?.entries ?? []).contains(where:{$0.projectID==project && $0.currency==currency}) { result.append(Choice(kind:.finance,currency:currency)) }
            if (archive.finance?.estimates ?? []).contains(where:{$0.projectID==project && $0.currency==currency}) { result.append(Choice(kind:.estimates,currency:currency)) }
            if (archive.procurement?.purchases ?? []).contains(where:{$0.projectID==project && $0.currency==currency}) { result.append(Choice(kind:.purchases,currency:currency)) }
        }
        return result
    }
    static func report(_ choice: Choice, archive: SiteArchive, project: UUID, internalArchive: Bool,
                       language: String, photos: Bool, label: (Int) -> String) throws -> SiteReportContent {
        guard choices(archive,project:project,internalArchive:internalArchive).contains(where:{$0.id==choice.id}) else {throw SiteDataError.invalid}
        var filtered = archive
        if let id=choice.recordID {
            if choice.kind == .handover { filtered.qualityBook?.handovers.removeAll { $0.id != id } }
            if choice.kind == .warranty { filtered.qualityBook?.warranties.removeAll { $0.id != id } }
        }
        return try SiteReportBuilder.build(choice.kind,archive:filtered,projectID:project,language:language,currency:choice.currency,includePhotos:photos,label:label)
    }
}


// Project dashboard: recorded values only, never combine different currencies.
struct SiteProjectMetrics {
    struct Day: Identifiable {
        let date: String
        let hours: Double
        var id: String { date }
    }
    struct CashDay: Identifiable {
        let date: String
        let expense: Decimal
        var id: String { date }
    }
    struct Finance {
        let currency: String
        let income: Decimal
        let expense: Decimal
        let categories: [SiteCostCategory:Decimal]
        let week: [CashDay]
    }
    let tasks: [SiteTaskStatus:Int]
    let overdueTasks: Int
    let openSafety: Int
    let overduePurchases: Int
    let openHandover: Int
    let openWarranty: Int
    let lowStock: Int
    let week: [Day]
    let finances: [Finance]

    static func calculate(_ a: SiteArchive, project: UUID, today: Date = Date(),
                          calendar suppliedCalendar: Calendar = SiteDate.localGregorian) -> Self {
        var calendar = suppliedCalendar
        calendar.firstWeekday = 2
        let end = calendar.startOfDay(for:today)
        let weekday = calendar.component(.weekday,from:end)
        let offset = (weekday+5)%7
        let dates = (0...offset).compactMap { calendar.date(byAdding:.day,value:$0-offset,to:end) }.map { SiteDate.key($0,calendar:calendar) }
        let day = SiteDate.key(end,calendar:calendar)
        let tasks=(a.plan?.tasks ?? []).filter{$0.projectID==project}
        let shifts=(a.timeBook?.shifts ?? []).filter{$0.projectID==project && $0.valid}
        let finance=(a.finance?.entries ?? []).filter{$0.projectID==project && $0.valid}
        let safety=(a.safetyBook?.rounds ?? []).filter{$0.projectID==project}
        let defects=(a.safetyBook?.defects ?? []).filter{$0.projectID==project}
        let handovers=(a.qualityBook?.handovers ?? []).filter{$0.projectID==project}
        let warranties=(a.qualityBook?.warranties ?? []).filter{$0.projectID==project}
        let procurement=a.procurement ?? SiteProcurement()
        func sum(_ entries:[SiteFinanceEntry])->Decimal {
            entries.reduce(Decimal.zero) { $0 + (SiteMoney.amount($1.net,currency:$1.currency) ?? 0) }
        }
        let finances=Dictionary(grouping:finance,by:\.currency).keys.sorted().map { currency in
            let rows=finance.filter{$0.currency==currency}
            let expense=rows.filter{$0.direction == .expense}
            return Finance(currency:currency,income:sum(rows.filter{$0.direction == .income}),expense:sum(expense),
                categories:Dictionary(uniqueKeysWithValues:SiteCostCategory.allCases.map { cat in (cat,sum(expense.filter{$0.category==cat})) }),
                week:dates.map { date in CashDay(date:date,expense:sum(expense.filter{$0.date==date})) })
        }
        return Self(tasks:Dictionary(uniqueKeysWithValues:SiteTaskStatus.allCases.map { status in (status,tasks.filter{$0.status==status}.count) }),
                    overdueTasks:tasks.filter{$0.overdue(day)}.count,
                    openSafety:safety.flatMap(\.findings).filter{$0.closedDate.isEmpty}.count+defects.filter{$0.closedDate.isEmpty}.count,
                    overduePurchases:procurement.purchases.filter{$0.projectID==project && $0.status == .ordered && !$0.expectedDate.isEmpty && $0.expectedDate<day && $0.remaining>0}.count,
                    openHandover:handovers.flatMap(\.defects).filter{$0.closedDate.isEmpty}.count,
                    openWarranty:warranties.flatMap(\.events).filter{$0.correction.closedDate.isEmpty}.count,
                    lowStock:procurement.balances(project:project,through:day).filter{procurement.low($0)}.count,
                    week:dates.map { date in
                        Day(date:date,hours:shifts.filter{SiteDate.key($0.start,calendar:calendar)==date}.reduce(0){$0+$1.worked}/3600)
                    },finances:finances)
    }
}
