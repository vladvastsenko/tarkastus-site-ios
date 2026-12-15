import SwiftUI

struct SiteQualityView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var selectedProject: UUID?
    @State private var handover: SiteHandover?
    @State private var warranty: SiteWarranty?
    @State private var template: SiteChecklistTemplate?
    @State private var checklist: SiteChecklist?
    @State private var meeting: SiteMeeting?
    private var book: SiteQualityBook { store.archive.qualityBook ?? SiteQualityBook() }
    private var project: UUID? { selectedProject ?? store.archive.activeProjectID ?? store.archive.projects.first?.id }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        List {
            Picker(t(6), selection: Binding(get: { project }, set: { selectedProject = $0 })) {
                Text("—").tag(UUID?.none)
                ForEach(store.archive.projects) { Text($0.name).tag(Optional($0.id)) }
            }
            if let project {
                Section(t(208)) {
                    ForEach(book.handovers.filter { $0.projectID == project }) { item in
                        Button { handover = item } label: { VStack(alignment: .leading) { Text(item.title); Text(t(item.decision.label)).font(.caption) } }
                    }
                    Button(t(209)) { handover = SiteHandover(projectID: project) }.disabled(!store.available)
                }
                Section(t(218)) {
                    ForEach(book.warranties.filter { $0.projectID == project }) { item in
                        Button { warranty = item } label: { VStack(alignment: .leading) { Text(item.title); Text(t(item.period(SiteDate.key(Date())))).font(.caption) } }
                    }
                    Button(t(219)) { warranty = SiteWarranty(projectID: project) }.disabled(!store.available)
                }
                Section(t(376)) {
                    ForEach(book.checklists.filter { $0.projectID == project }) { item in
                        Button { checklist = item } label: { VStack(alignment: .leading) { Text(item.title); Text("\(item.checks.filter { $0 }.count)/\(item.items.count)").font(.caption) } }
                    }
                    Menu(t(380)) {
                        ForEach(book.templates) { item in Button(item.title) { checklist = SiteChecklist(projectID: project, template: item) } }
                    }.disabled(book.templates.isEmpty || !store.available)
                }
                Section(language == "ru" ? "Совещания" : language == "fi" ? "Kokoukset" : "Meetings") {
                    ForEach(book.meetings.filter { $0.projectID == project }) { item in Button(item.date + " · " + item.title) { meeting = item } }
                    Button(t(8) + " +") { meeting = SiteMeeting(projectID: project) }.disabled(!store.available)
                }
            }
            Section(t(377)) {
                ForEach(book.templates) { item in Button(item.title) { template = item } }
                Button(t(378)) { template = SiteChecklistTemplate() }.disabled(!store.available)
            }
        }.navigationTitle(t(208))
            .sheet(item: $handover) { SiteHandoverEditor(value: $0) }
            .sheet(item: $warranty) { SiteWarrantyEditor(value: $0) }
            .sheet(item: $template) { SiteTemplateEditor(value: $0) }
            .sheet(item: $checklist) { SiteChecklistEditor(value: $0) }
            .sheet(item: $meeting) { SiteMeetingEditor(value: $0) }
    }
}
struct SiteCorrectionFields: View {
    @AppStorage("siteLanguage") private var language = "en"
    @Binding var value: SiteCorrection
    var locked = false
    var closedLocked = false
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        Group {
            TextField(t(157), text: $value.location)
            TextField(t(177), text: $value.description, axis: .vertical)
            TextField(t(178), text: $value.action, axis: .vertical)
            TextField(t(31), text: $value.responsible)
            TextField(t(179), text: $value.dueDate)
        }.disabled(locked || closedLocked)
        Group {
            TextField(t(181), text: $value.closedDate)
            TextField(t(215), text: $value.verifiedBy)
            TextField(t(182), text: $value.closureNote, axis: .vertical)
        }.disabled(closedLocked)
        SitePhotoField(photos: $value.beforePhotos, label: 187, locked: locked || closedLocked)
        SitePhotoField(photos: $value.afterPhotos, label: 188, locked: closedLocked)
    }
}
struct SiteHandoverEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var value: SiteHandover
    @State private var confirming = false
    @State private var deleting: UUID?
    private var old: SiteHandover? { store.archive.qualityBook?.handovers.first { $0.id == value.id } }
    private var locked: Bool { old.map { $0.decision != .draft } ?? false }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                Group {
                    TextField(t(8), text: $value.title)
                    TextField(t(13), text: $value.date).disabled(old != nil)
                    TextField(t(175), text: $value.participants)
                    TextField(t(176), text: $value.scope, axis: .vertical)
                    TextField(t(21), text: $value.notes, axis: .vertical)
                }.disabled(locked)
                ForEach($value.defects) { $defect in
                    Section(t(210)) {
                        SiteCorrectionFields(value: $defect, locked: locked, closedLocked: locked && (old?.defects.first(where: { $0.id == defect.id })?.closedDate.isEmpty == false))
                        if locked && value.openAtDecision.contains(defect.id) { Text(t(216) + ": " + t(183)).font(.caption) }
                        if !locked { Button(t(35), role: .destructive) { deleting = defect.id } }
                    }
                }
                if !locked { Button(t(210)) { value.defects.append(SiteCorrection()) } }
                Section(t(216)) {
                    Picker(t(66), selection: $value.decision) {
                        ForEach(old == nil ? [SiteHandoverDecision.draft] : SiteHandoverDecision.allCases, id: \.self) { Text(t($0.label)).tag($0) }
                    }.disabled(locked)
                    if value.decision != .draft {
                        Group {
                            TextField(t(121), text: $value.decisionDate)
                            TextField(t(122), text: $value.decidedBy)
                            TextField(t(123), text: $value.reference)
                        }.disabled(locked)
                    }
                    Text(t(217)).font(.caption)
                }
            }.navigationTitle(t(209))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(t(14)) { if value.decision != .draft && !locked { confirming = true } else { save() } } }
                }
                .confirmationDialog(t(217), isPresented: $confirming) { Button(t(14)) { save() } }
                .confirmationDialog(t(35) + "?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                    Button(t(35), role: .destructive) { if let id = deleting { value.defects.removeAll { $0.id == id } }; deleting = nil }
                }
        }
    }
    private func save() {
        if value.decision == .draft { value.decisionDate = ""; value.decidedBy = ""; value.reference = "" }
        if store.update({ try $0.editQuality { try $0.saveHandover(value) } }) { dismiss() }
    }
}
struct SiteWarrantyEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var value: SiteWarranty
    private var old: SiteWarranty? { store.archive.qualityBook?.warranties.first { $0.id == value.id } }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                TextField(t(8), text: $value.title)
                TextField(t(176), text: $value.scope)
                TextField(t(223), text: $value.provider)
                TextField(t(123), text: $value.reference)
                TextField(t(73), text: $value.startDate)
                TextField(t(74), text: $value.endDate)
                TextField(t(21), text: $value.notes, axis: .vertical)
                Text(t(228)).font(.caption)
                ForEach($value.events) { $event in
                    Section(t(220)) {
                        let previous = old?.events.first { $0.id == event.id }
                        Group {
                            Picker(t(110), selection: $event.kind) { ForEach(SiteWarrantyKind.allCases, id: \.self) { Text(t($0.label)).tag($0) } }
                            TextField(t(13), text: $event.date)
                        }.disabled(previous != nil)
                        SiteCorrectionFields(value: $event.correction, closedLocked: previous?.correction.closedDate.isEmpty == false)
                    }
                }
                Button(t(220)) { value.events.append(SiteWarrantyEvent()) }
            }.navigationTitle(t(219))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(t(14)) { if store.update({ try $0.editQuality { try $0.saveWarranty(value) } }) { dismiss() } }.disabled(!value.valid) }
                }
        }
    }
}
struct SiteTemplateEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var value: SiteChecklistTemplate
    var body: some View {
        NavigationStack {
            Form {
                TextField(SiteLabels.text(8, language), text: $value.title)
                Text(SiteLabels.text(379, language))
                TextEditor(text: $value.raw).frame(minHeight: 180)
            }.navigationTitle(SiteLabels.text(378, language))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(SiteLabels.text(15, language)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(SiteLabels.text(14, language)) { if store.update({ $0.editQuality { SiteArchive.upsert(value, in: &$0.templates) } }) { dismiss() } }.disabled(!value.valid) }
                }
        }
    }
}
struct SiteChecklistEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var value: SiteChecklist
    var body: some View {
        NavigationStack {
            Form {
                TextField(SiteLabels.text(13, language), text: $value.date)
                ForEach(value.items.indices, id: \.self) { i in Toggle(value.items[i], isOn: $value.checks[i]) }
                TextField(SiteLabels.text(21, language), text: $value.notes, axis: .vertical)
            }.navigationTitle(value.title)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(SiteLabels.text(15, language)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(SiteLabels.text(14, language)) { if store.update({ $0.editQuality { SiteArchive.upsert(value, in: &$0.checklists) } }) { dismiss() } }.disabled(!value.valid) }
                }
        }
    }
}
struct SiteMeetingEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var value: SiteMeeting
    private var deletingTitle: String { SiteLabels.text(35, language) + "?" }
    @State private var deleting = false
    var body: some View {
        NavigationStack {
            Form {
                TextField(SiteLabels.text(8, language), text: $value.title)
                TextField(SiteLabels.text(13, language), text: $value.date)
                TextField(SiteLabels.text(175, language), text: $value.participants)
                TextField(language == "ru" ? "Повестка" : language == "fi" ? "Asialista" : "Agenda", text: $value.agenda, axis: .vertical)
                TextField(language == "ru" ? "Решения" : language == "fi" ? "Päätökset" : "Decisions", text: $value.decisions, axis: .vertical)
                TextField(SiteLabels.text(21, language), text: $value.notes, axis: .vertical)
                if store.archive.qualityBook?.meetings.contains(where: { $0.id == value.id }) == true {
                    Button(SiteLabels.text(35, language), role: .destructive) { deleting = true }
                }
            }.navigationTitle(language == "ru" ? "Протокол совещания" : language == "fi" ? "Kokouspöytäkirja" : "Meeting minutes")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(SiteLabels.text(15, language)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(SiteLabels.text(14, language)) { if store.update({ $0.editQuality { SiteArchive.upsert(value, in: &$0.meetings) } }) { dismiss() } }.disabled(!value.valid) }
                }
                .confirmationDialog(deletingTitle, isPresented: $deleting) {
                    Button(SiteLabels.text(35, language), role: .destructive) {
                        if store.update({ $0.editQuality { $0.meetings.removeAll { $0.id == value.id } } }) { dismiss() }
                    }
                }
        }
    }
}
