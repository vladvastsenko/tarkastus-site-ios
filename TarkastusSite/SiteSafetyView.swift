import SwiftUI
import Charts

struct SiteSafetyView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var selectedProject: UUID?
    @State private var method: SiteSafetyMethod = .tr
    @State private var editing: SiteSafetyRound?
    @State private var defect: SiteDefect?
    let defectsOnly: Bool
    private var book: SiteSafetyBook { store.archive.safetyBook ?? SiteSafetyBook() }
    private var project: UUID? { selectedProject ?? store.archive.activeProjectID ?? store.archive.projects.first?.id }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        List {
            Picker(t(6), selection: Binding(get: { project }, set: { selectedProject = $0 })) {
                Text("—").tag(UUID?.none)
                ForEach(store.archive.projects) { Text($0.name).tag(Optional($0.id)) }
            }
            if let project {
                if defectsOnly {
                    Section(t(390)) {
                        ForEach(book.defects.filter { $0.projectID == project }.sorted { $0.date > $1.date }) { item in
                            Button { defect = item } label: {
                                VStack(alignment: .leading) {
                                    Text(item.description).lineLimit(2)
                                    Text(t(item.kind.label) + " · " + item.date).font(.caption)
                                    Text(item.closedDate.isEmpty ? t(183) : t(70)).font(.caption)
                                    if item.closedDate.isEmpty && !item.dueDate.isEmpty && item.dueDate < SiteDate.key(Date()) { Text(t(75)).foregroundStyle(.red).font(.caption) }
                                }
                            }
                        }
                        Button(t(390) + " +") { defect = SiteDefect(projectID: project) }.disabled(!store.available)
                    }
                } else {
                    Picker(t(184), selection: $method) { ForEach(SiteSafetyMethod.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    let rounds = book.rounds.filter { $0.projectID == project && $0.method == method }.sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
                    Section(t(189)) {
                        let scored = rounds.filter { $0.score != nil }
                        if !scored.isEmpty {
                            Chart {
                                ForEach(scored) { r in
                                    let x = scored.firstIndex(where: { $0.id == r.id }) ?? 0
                                    let y = NSDecimalNumber(decimal: r.score ?? 0).doubleValue
                                    LineMark(x: .value("Inspection", x + 1), y: .value("Index", y)).foregroundStyle(.green)
                                    PointMark(x: .value("Inspection", x + 1), y: .value("Index", y)).foregroundStyle(.green)
                                }
                            }.chartYScale(domain: 0...100).frame(height: 160)
                        }
                        Text(t(185)).font(.caption)
                        ForEach(rounds.reversed()) { r in
                            Button { editing = r } label: {
                                VStack(alignment: .leading) {
                                    Text(r.date + " · " + r.method.rawValue)
                                    Text(r.score.map { NSDecimalNumber(decimal: $0).stringValue + "%" } ?? "—").font(.headline)
                                    Text(t(190) + ": " + String(r.findings.filter { $0.closedDate.isEmpty }.count)).font(.caption)
                                }
                            }
                        }
                        Button(t(155)) { editing = SiteSafetyRound(projectID: project, method: method) }.disabled(!store.available)
                    }
                    Section(t(190)) {
                        ForEach(rounds) { round in
                            ForEach(round.findings.filter { $0.closedDate.isEmpty }) { finding in
                                Button { editing = round } label: {
                                    VStack(alignment: .leading) {
                                        Text(finding.description)
                                        Text(finding.responsible + " · " + finding.dueDate).font(.caption)
                                        if finding.immediateDanger { Text(t(180)).foregroundStyle(.red).font(.caption) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }.navigationTitle(t(defectsOnly ? 390 : 154))
            .sheet(item: $editing) { SiteSafetyRoundEditor(round: $0) }
            .sheet(item: $defect) { SiteDefectEditor(defect: $0) }
    }
}
struct SiteSafetyRoundEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var round: SiteSafetyRound
    @State private var deleting = false
    @State private var removeCount: UUID?
    @State private var removeFinding: UUID?
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                Picker(t(184), selection: $round.method) { ForEach(SiteSafetyMethod.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .disabled(!round.counts.isEmpty || !round.findings.isEmpty)
                TextField(t(13), text: $round.date)
                TextField(t(175), text: $round.participants)
                TextField(t(176), text: $round.scope)
                TextField(t(21), text: $round.notes, axis: .vertical)
                Section(t(160)) {
                    LabeledContent(t(158), value: String(round.correct))
                    LabeledContent(t(159), value: String(round.incorrect))
                    LabeledContent(t(160), value: round.score.map { NSDecimalNumber(decimal: $0).stringValue + "%" } ?? "—")
                    Text(t(185)).font(.caption)
                }
                ForEach($round.counts) { $count in
                    Section(t(156)) {
                        TextField(t(157), text: $count.zone)
                        Picker(t(110), selection: $count.category) { ForEach(round.method.categories, id: \.self) { Text(t(round.method.label($0))).tag($0) } }
                        Stepper(t(158) + ": " + String(count.correct), value: $count.correct, in: 0...1000000)
                        Stepper(t(159) + ": " + String(count.incorrect), value: $count.incorrect, in: 0...1000000)
                        Button(t(35), role: .destructive) { removeCount = count.id }
                    }
                }
                Button(t(156)) { round.counts.append(SiteSafetyCount(category: round.method.categories[0])) }
                ForEach($round.findings) { $finding in
                    Section(t(173)) {
                        Picker(t(110), selection: $finding.category) { ForEach(round.method.categories, id: \.self) { Text(t(round.method.label($0))).tag($0) } }
                        TextField(t(157), text: $finding.zone)
                        TextField(t(177), text: $finding.description, axis: .vertical)
                        TextField(t(178), text: $finding.action, axis: .vertical)
                        TextField(t(31), text: $finding.responsible)
                        Toggle(t(180), isOn: Binding(get: { finding.immediateDanger }, set: { value in
                            finding.immediateDanger = value
                            if value { finding.dueDate = round.date }
                        }))
                        if finding.immediateDanger { Text(t(186)).foregroundStyle(.red).font(.caption) }
                        TextField(t(179), text: $finding.dueDate).disabled(finding.immediateDanger)
                        TextField(t(181), text: $finding.closedDate)
                        TextField(t(182), text: $finding.closureNote, axis: .vertical)
                        SitePhotoField(photos: $finding.beforePhotos, label: 187)
                        SitePhotoField(photos: $finding.afterPhotos, label: 188)
                        Button(t(35), role: .destructive) { removeFinding = finding.id }
                    }
                }
                Button(t(173)) { round.findings.append(SiteSafetyFinding(category: round.method.categories[0])) }
                if store.archive.safetyBook?.rounds.contains(where: { $0.id == round.id }) == true {
                    Button(t(35), role: .destructive) { deleting = true }
                }
            }.navigationTitle(t(155))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(t(14)) { if store.update({ $0.editSafety { SiteArchive.upsert(round, in: &$0.rounds) } }) { dismiss() } }.disabled(!round.valid)
                    }
                }
                .confirmationDialog(t(35) + "?", isPresented: $deleting) {
                    Button(t(35), role: .destructive) { if store.update({ $0.editSafety { $0.rounds.removeAll { $0.id == round.id } } }) { dismiss() } }
                }
                .confirmationDialog(t(35) + "?", isPresented: Binding(get: { removeCount != nil || removeFinding != nil }, set: { if !$0 { removeCount = nil; removeFinding = nil } })) {
                    Button(t(35), role: .destructive) {
                        if let id = removeCount { round.counts.removeAll { $0.id == id } }
                        if let id = removeFinding { round.findings.removeAll { $0.id == id } }
                        removeCount = nil; removeFinding = nil
                    }
                }
        }
    }
}
struct SiteDefectEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var defect: SiteDefect
    @State private var deleting = false
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                Picker(t(391), selection: $defect.kind) { ForEach(SiteDefectKind.allCases, id: \.self) { Text(t($0.label)).tag($0) } }
                TextField(t(13), text: $defect.date)
                TextField(t(157), text: $defect.location)
                Picker(t(157), selection: $defect.areaID) {
                    Text("—").tag(UUID?.none)
                    ForEach((store.archive.plan?.areas ?? []).filter { $0.projectID == defect.projectID }) { area in
                        Text(store.archive.plan?.path(area.id) ?? area.name).tag(Optional(area.id))
                    }
                }
                Picker(t(31), selection: $defect.workerID) {
                    Text("—").tag(UUID?.none)
                    ForEach(store.archive.timeBook?.workers ?? []) { Text($0.name).tag(Optional($0.id)) }
                }
                TextField(t(177), text: $defect.description, axis: .vertical)
                TextField(t(178), text: $defect.action, axis: .vertical)
                TextField(t(179), text: $defect.dueDate)
                TextField(t(181), text: $defect.closedDate)
                if !defect.closedDate.isEmpty {
                    TextField("Verified by", text: $defect.verifiedBy)
                    TextField(t(182), text: $defect.closureNote, axis: .vertical)
                }
                SitePhotoField(photos: $defect.photos)
                if store.archive.safetyBook?.defects.contains(where: { $0.id == defect.id }) == true { Button(t(35), role: .destructive) { deleting = true } }
            }.navigationTitle(t(390))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(t(14)) { if store.update({ $0.editSafety { SiteArchive.upsert(defect, in: &$0.defects) } }) { dismiss() } }.disabled(!defect.valid) }
                }
                .confirmationDialog(t(35) + "?", isPresented: $deleting) {
                    Button(t(35), role: .destructive) { if store.update({ $0.editSafety { $0.defects.removeAll { $0.id == defect.id } } }) { dismiss() } }
                }
        }
    }
}
