import SwiftUI
import UniformTypeIdentifiers

struct SiteTimeView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var project: UUID?
    @State private var selected: Set<UUID> = []
    @State private var areaID: UUID?
    @State private var taskID: UUID?
    @State private var editing: SiteWorker?
    @State private var editingShift: SiteShift?
    @State private var manualShift: SiteManualCrewEntry?
    @State private var reviewing: SiteShift?
    @State private var discarding: SiteShift?
    @State private var confirmGroup = false
    @State private var groupProject: UUID?
    @State private var groupTimerIDs: Set<UUID> = []
    @State private var exportDocument: SiteXLSXDocument?
    @State private var exporting = false
    private var exportTitle: String {
        if language == "nl" { return "XLSX exporteren" }
        let codes = ["en","fi","sv","nb","da","et","lv","lt","ru","fr","es","it","de","pl","pt","cs","ro","hu","el","sk","bg","hr","sl","uk","is"]
        let titles = ["Export XLSX","Vie XLSX","Exportera XLSX","Eksporter XLSX","Eksportér XLSX","Ekspordi XLSX","Eksportēt XLSX","Eksportuoti XLSX","Экспорт XLSX","Exporter XLSX","Exportar XLSX","Esporta XLSX","XLSX exportieren","Eksportuj XLSX","Exportar XLSX","Exportovat XLSX","Exportă XLSX","XLSX exportálása","Εξαγωγή XLSX","Exportovať XLSX","Експорт XLSX","Izvezi XLSX","Izvozi XLSX","Експорт XLSX","Flytja út XLSX"]
        return titles[codes.firstIndex(of: language) ?? 0]
    }
    private var book: SiteTimeBook { store.archive.timeBook ?? SiteTimeBook() }
    private var selectableWorkers: Set<UUID> {
        Set(book.workers.map(\.id)).subtracting(book.timers.map(\.workerID)).subtracting(book.reviews.map(\.workerID))
    }
    private var selectedAvailable: Set<UUID> { selected.intersection(selectableWorkers) }
    private var effectiveProject: UUID? { project ?? store.archive.activeProjectID ?? store.archive.projects.first?.id }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    private func reviewText(_ label: SiteShiftReviewText) -> String { label.text(language) }
    private func name(_ id: UUID) -> String { book.workers.first(where: { $0.id == id })?.name ?? "—" }
    private func site(_ id: UUID) -> String { store.archive.projects.first(where: { $0.id == id })?.name ?? "—" }
    var body: some View {
        List {
            Section(t(44)) {
                ForEach(book.workers) { worker in
                    HStack {
                        Button { editing = worker } label: { Text(worker.name) }
                        Spacer()
                        if book.timers.contains(where: { $0.workerID == worker.id }) {
                            Image(systemName: "clock.fill").foregroundStyle(.green)
                        } else if book.reviews.contains(where: { $0.workerID == worker.id }) {
                            Image(systemName: "checklist").foregroundStyle(.secondary)
                                .accessibilityLabel(reviewText(.pending))
                        } else {
                            Button {
                                if selected.contains(worker.id) { selected.remove(worker.id) }
                                else { selected.insert(worker.id) }
                            } label: { Image(systemName: selected.contains(worker.id) ? "checkmark.circle.fill" : "circle") }
                        }
                    }.buttonStyle(.borderless)
                }
                Button(t(328)) {
                    var worker = SiteWorker()
                    worker.currency = store.archive.profile.currency
                    editing = worker
                }.disabled(!store.available)
            }
            Section(t(273)) {
                Picker(t(6), selection: Binding(get: { effectiveProject }, set: { project = $0 })) {
                    Text("—").tag(UUID?.none)
                    ForEach(store.archive.projects) { Text($0.name).tag(Optional($0.id)) }
                }
                SiteShiftLinks(project: effectiveProject, areaID: $areaID, taskID: $taskID)
                Button {
                    if let id = effectiveProject, store.update({ try $0.editTime { try $0.start(selectedAvailable, project: id, clock: .now, areaID: areaID, taskID: taskID) } }) { selected.removeAll() }
                } label: { Label("Start selected workers", systemImage: "play.fill") }
                    .disabled(selectedAvailable.isEmpty || effectiveProject == nil || !store.available)
            }
            Section("Active timers") {
                ForEach(book.timers) { timer in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(name(timer.workerID)).font(.headline)
                        Text(site(timer.projectID)).font(.caption)
                        if let area = timer.areaID { Text(store.archive.plan?.path(area) ?? "").font(.caption) }
                        if let task = timer.taskID, let record = store.archive.plan?.tasks.first(where: { $0.id == task }) { Text(record.title).font(.caption) }
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            if let d = try? timer.duration(.now) {
                                Text(SiteTimeBook.time(d.total - d.breaks)).font(.title2.monospacedDigit())
                                Text(t(49) + ": " + SiteTimeBook.time(d.breaks)).font(.caption)
                            } else { Text("Clock changed — verify time").foregroundStyle(.red) }
                        }
                        HStack {
                            Button(timer.paused ? "Resume" : "Break") {
                                store.update { try $0.editTime { try $0.pause(timer.id, clock: .now) } }
                            }
                            Spacer()
                            Button(reviewText(.finish)) {
                                store.update { try $0.editTime { try $0.stop(timer.id, clock: .now) } }
                            }.accessibilityIdentifier("site.time.finish." + timer.workerID.uuidString)
                                .disabled(!store.available)
                        }.buttonStyle(.borderless)
                    }
                }
                if !book.timers.isEmpty {
                    Button("Finish all on selected project", role: .destructive) {
                        guard let project = effectiveProject else { return }
                        groupProject = project
                        groupTimerIDs = Set(book.timers.filter { $0.projectID == project }.map(\.id))
                        confirmGroup = !groupTimerIDs.isEmpty
                    }.disabled(effectiveProject == nil || !book.timers.contains { $0.projectID == effectiveProject })
                }
                Text("Timers stop at 12 hours. When iOS suspends the app, the final time is saved on the next launch or return.").font(.caption)
            }
            if !book.reviews.isEmpty {
                Section(reviewText(.pending)) {
                    ForEach(book.reviews.sorted { $0.start > $1.start }) { draft in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(name(draft.workerID) + " · " + site(draft.projectID)).font(.headline)
                            Text(t(51) + ": " + SiteTimeBook.time(draft.worked)).font(.caption)
                            Button(reviewText(.review)) { reviewing = draft }.buttonStyle(.bordered)
                                .accessibilityIdentifier("site.time.review." + draft.workerID.uuidString)
                            Button(reviewText(.discard), role: .destructive) { discarding = draft }.buttonStyle(.borderless)
                        }
                    }
                }
            }
            Section(t(46)) {
                Button { prepareXLSX() } label: { Label(exportTitle, systemImage: "tablecells") }
                    .disabled(!store.available || effectiveProject == nil || !book.shifts.contains(where: { $0.projectID == effectiveProject }))
                Button(t(330)) {
                    if let project = effectiveProject { manualShift = SiteManualCrewEntry(project: project) }
                }.disabled(effectiveProject == nil || !store.available)
                    .accessibilityIdentifier("site.time.manualCrew")
                ForEach(book.shifts.sorted { $0.start > $1.start }) { shift in
                    Button { editingShift = shift } label: {
                        VStack(alignment: .leading) {
                            Text(name(shift.workerID) + " · " + site(shift.projectID))
                            Text(shift.start.formatted(date: .abbreviated, time: .shortened) + " · " + SiteTimeBook.time(shift.worked)).font(.caption)
                            if shift.autoStopped { Text("12 h · Auto stop").font(.caption2) }
                        }
                    }
                }
            }
        }.navigationTitle(t(43))
            .onChange(of: selectableWorkers) { available in selected.formIntersection(available) }
            .fileExporter(isPresented: $exporting, document: exportDocument, contentType: SiteXLSXDocument.contentType, defaultFilename: "TarkastusSite_Time_" + SiteDate.key(Date())) { result in
                if case .failure(let error) = result { store.error = error.localizedDescription }
                exportDocument = nil
            }
            .sheet(item: $editing) { SiteWorkerEditor(worker: $0) }
            .sheet(item: $editingShift) { SiteShiftEditor(shift: $0) }
            .sheet(item: $manualShift) { entry in
                SiteManualCrewEditor(project: entry.project, currency: store.archive.profile.currency)
            }
            .sheet(item: $reviewing) { SiteShiftEditor(shift: $0, reviewDraft: true) }
            .confirmationDialog(reviewText(.discard) + "?", isPresented: Binding(get: { discarding != nil }, set: { if !$0 { discarding = nil } })) {
                Button(reviewText(.discard), role: .destructive) {
                    if let draft = discarding { store.update { try $0.editTime { try $0.discardReview(draft.id) } } }
                    discarding = nil
                }
                Button(t(15), role: .cancel) { discarding = nil }
            }
            .confirmationDialog("Finish all active shifts for this project?", isPresented: $confirmGroup) {
                Button("Finish", role: .destructive) {
                    let clock = SiteClock.now
                    let ids = book.timers.filter { $0.projectID == groupProject && groupTimerIDs.contains($0.id) }.map(\.id)
                    if !ids.isEmpty { store.update { try $0.editTime { b in for id in ids { try b.stop(id, clock: clock) } } } }
                    groupProject = nil
                    groupTimerIDs = []
                }
            }
    }
    private func prepareXLSX() {
        guard let project = effectiveProject else { return }
        do {
            let headings = [t(44), t(54), t(6), t(47), t(48), t(49) + " (min)", t(51) + " (h)", t(107), t(21)]
            var rows: [[SiteXLSX.Cell]] = [headings.map { .text($0) }]
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "yyyy-MM-dd HH:mm:ss"
            for shift in book.shifts.filter({ $0.projectID == project }).sorted(by: { $0.start < $1.start }) {
                guard shift.valid else { throw SiteDataError.invalid }
                let worker = book.workers.first(where: { $0.id == shift.workerID })
                rows.append([
                    .text(worker?.name ?? ""), .text(worker?.employer ?? ""), .text(site(project)),
                    .text(format.string(from: shift.start)), .text(format.string(from: shift.end)),
                    .number(shift.breakSeconds / 60), .number(shift.worked / 3600),
                    .text(shift.currency), .text(shift.notes)
                ])
            }
            exportDocument = SiteXLSXDocument(data: try SiteXLSX.make(rows: rows))
            exporting = true
        } catch { store.error = error.localizedDescription }
    }
}

private struct SiteManualCrewEntry: Identifiable {
    let id = UUID()
    let project: UUID
}

private struct SiteManualCrewEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State private var selected: Set<UUID> = []
    @State private var addNew = false
    @State private var worker: SiteWorker
    @State private var projectID: UUID
    @State private var areaID: UUID?
    @State private var taskID: UUID?
    @State private var start: Date
    @State private var end: Date
    @State private var breakMinutes = 0
    @State private var notes = ""

    init(project: UUID, currency: String) {
        let now = Date()
        _projectID = State(initialValue: project)
        _start = State(initialValue: now.addingTimeInterval(-3600))
        _end = State(initialValue: now)
        var draft = SiteWorker()
        draft.currency = currency
        _worker = State(initialValue: draft)
    }

    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    private var workers: [SiteWorker] { store.archive.timeBook?.workers ?? [] }
    private var projectIDs: Set<UUID> { Set(store.archive.projects.map(\.id)) }
    private var choices: Set<UUID> { selected.intersection(workers.map(\.id)) }
    private var duration: TimeInterval { end.timeIntervalSince(start) }
    private var valid: Bool {
        guard projectIDs.contains(projectID), duration.isFinite, duration > 0, duration <= 86_400,
              Double(breakMinutes * 60) <= duration else { return false }
        if addNew {
            return !worker.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                SiteTimeBook.validRate(worker.hourlyRate) && SiteTimeBook.currencies.contains(worker.currency)
        }
        return !choices.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                roster
                Section(t(46)) {
                    Picker(t(6), selection: $projectID) {
                        ForEach(store.archive.projects) { Text($0.name).tag($0.id) }
                    }
                    SiteShiftLinks(project: projectID, areaID: $areaID, taskID: $taskID)
                    DatePicker(t(47), selection: $start)
                    DatePicker(t(48), selection: $end)
                    Stepper(t(49) + ": " + String(breakMinutes), value: $breakMinutes, in: 0...1440)
                    TextField(t(21), text: $notes, axis: .vertical)
                    Text(t(51) + ": " + SiteTimeBook.time(duration - Double(breakMinutes * 60)))
                }
            }
            .navigationTitle(t(46))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(t(14), action: save).disabled(!valid || !store.available)
                        .accessibilityIdentifier("site.time.manualCrew.save")
                }
            }
        }
    }

    private var roster: some View {
        Section(t(44)) {
            ForEach(workers) { member in
                Toggle(member.name, isOn: Binding(get: { selected.contains(member.id) }, set: {
                    if $0 { selected.insert(member.id) } else { selected.remove(member.id) }
                })).accessibilityIdentifier("site.time.manualCrew.worker." + member.id.uuidString)
            }
            Toggle(t(328), isOn: $addNew)
                .accessibilityIdentifier("site.time.manualCrew.newWorker")
            if addNew {
                TextField(t(8), text: $worker.name)
                    .accessibilityIdentifier("site.time.manualCrew.workerName")
                TextField(t(54), text: $worker.employer)
                TextField("Hourly rate", text: $worker.hourlyRate).keyboardType(.decimalPad)
                Picker(t(107), selection: $worker.currency) {
                    ForEach(SiteTimeBook.currencies, id: \.self) { Text($0).tag($0) }
                }
            }
        }
    }

    private func save() {
        guard valid, store.available else { return }
        var staged = worker
        staged.name = staged.name.trimmingCharacters(in: .whitespacesAndNewlines)
        staged.employer = staged.employer.trimmingCharacters(in: .whitespacesAndNewlines)
        let stagedWorker = addNew ? staged : nil
        let ids = choices
        let shift = SiteShift(workerID: staged.id, projectID: projectID, areaID: areaID, taskID: taskID,
                              start: start, end: end, breakSeconds: Double(breakMinutes * 60), notes: notes)
        if store.update({ archive in
            let projects = Set(archive.projects.map(\.id))
            try archive.editTime { try $0.addManualCrewShift(shift, workerIDs: ids, newWorker: stagedWorker, projects: projects) }
        }) { dismiss() }
    }
}

private struct SiteXLSXDocument: FileDocument {
    static let contentType = UTType(filenameExtension: "xlsx") ?? .data
    static var readableContentTypes: [UTType] { [contentType] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw SiteDataError.invalid }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
struct SiteWorkerEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var worker: SiteWorker
    @State private var deleting = false
    var body: some View {
        NavigationStack {
            Form {
                TextField(SiteLabels.text(8, language), text: $worker.name)
                TextField(SiteLabels.text(54, language), text: $worker.employer)
                TextField("Hourly rate", text: $worker.hourlyRate).keyboardType(.decimalPad)
                Picker(SiteLabels.text(107, language), selection: $worker.currency) {
                    ForEach(SiteTimeBook.currencies, id: \.self) { Text($0).tag($0) }
                }
                if store.archive.timeBook?.workers.contains(where: { $0.id == worker.id }) == true {
                    Button(SiteLabels.text(35, language), role: .destructive) { deleting = true }
                }
            }.navigationTitle(SiteLabels.text(45, language))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(SiteLabels.text(15, language)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(SiteLabels.text(14, language)) {
                            if store.update({ $0.editTime { SiteArchive.upsert(worker, in: &$0.workers) } }) { dismiss() }
                        }
                    }
                }
                .confirmationDialog(SiteLabels.text(35, language) + "?", isPresented: $deleting) {
                    Button(SiteLabels.text(35, language), role: .destructive) {
                        if store.update({ try $0.editTime { try $0.removeWorker(worker.id) } }) { dismiss() }
                    }
                }
        }
    }
}
struct SiteShiftEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var shift: SiteShift
    var reviewDraft = false
    @State private var deleting = false
    private var book: SiteTimeBook { store.archive.timeBook ?? SiteTimeBook() }
    var body: some View {
        NavigationStack {
            Form {
                Picker(SiteLabels.text(44, language), selection: $shift.workerID) { ForEach(book.workers) { Text($0.name).tag($0.id) } }
                    .disabled(reviewDraft)
                Picker(SiteLabels.text(6, language), selection: $shift.projectID) { ForEach(store.archive.projects) { Text($0.name).tag($0.id) } }
                    .disabled(reviewDraft)
                if !reviewDraft { SiteShiftLinks(project: shift.projectID, areaID: $shift.areaID, taskID: $shift.taskID) }
                DatePicker(SiteLabels.text(47, language), selection: $shift.start)
                DatePicker(SiteLabels.text(48, language), selection: $shift.end)
                Stepper(SiteLabels.text(49, language) + ": " + String(Int(shift.breakSeconds / 60)), value: Binding(get: { Int(shift.breakSeconds / 60) }, set: { shift.breakSeconds = Double($0 * 60) }), in: 0...1440)
                TextField("Hourly rate", text: $shift.hourlyRate).keyboardType(.decimalPad).disabled(reviewDraft)
                Picker(SiteLabels.text(107, language), selection: $shift.currency) { ForEach(SiteTimeBook.currencies, id: \.self) { Text($0).tag($0) } }
                    .disabled(reviewDraft)
                TextField(SiteLabels.text(21, language), text: $shift.notes, axis: .vertical)
                Text(SiteLabels.text(51, language) + ": " + SiteTimeBook.time(shift.worked))
                if book.shifts.contains(where: { $0.id == shift.id }) { Button(SiteLabels.text(35, language), role: .destructive) { deleting = true } }
            }.navigationTitle(reviewDraft ? SiteShiftReviewText.review.text(language) : SiteLabels.text(46, language))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(SiteLabels.text(15, language)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(SiteLabels.text(14, language)) {
                            if reviewDraft {
                                if store.update({ archive in
                                    let projects = Set(archive.projects.map(\.id))
                                    try archive.editTime { try $0.confirmReview(shift, projects: projects) }
                                }) { dismiss() }
                            } else {
                                shift.autoStopped = false
                                if store.update({ $0.editTime { SiteArchive.upsert(shift, in: &$0.shifts) } }) { dismiss() }
                            }
                        }.disabled(!shift.valid)
                    }
                }
                .confirmationDialog(SiteLabels.text(35, language) + "?", isPresented: $deleting) {
                    Button(SiteLabels.text(35, language), role: .destructive) {
                        if store.update({ $0.editTime { $0.shifts.removeAll { $0.id == shift.id } } }) { dismiss() }
                    }
                }
        }
    }
}

private enum SiteShiftReviewText: Int {
    case finish, pending, review, discard

    func text(_ language: String) -> String {
        let translations: [String: [String]] = [
            "en": ["Finish", "Shifts awaiting review", "Review shift", "Discard draft"],
            "fi": ["Lopeta", "Tarkistettavat työvuorot", "Tarkista työvuoro", "Hylkää luonnos"],
            "ru": ["Завершить", "Смены на проверке", "Проверить смену", "Удалить черновик"],
            "et": ["Lõpeta", "Kontrollimist ootavad vahetused", "Kontrolli vahetust", "Loobu mustandist"],
            "sv": ["Avsluta", "Skift att granska", "Granska skift", "Kassera utkast"],
            "nb": ["Avslutt", "Skift til gjennomgang", "Se over skiftet", "Forkast utkast"],
            "da": ["Afslut", "Vagter til gennemgang", "Gennemgå vagt", "Kassér kladde"],
            "it": ["Termina", "Turni da verificare", "Verifica turno", "Elimina bozza"],
            "fr": ["Terminer", "Services à vérifier", "Vérifier le service", "Supprimer le brouillon"],
            "es": ["Finalizar", "Turnos por revisar", "Revisar turno", "Descartar borrador"],
            "de": ["Beenden", "Schichten zur Prüfung", "Schicht prüfen", "Entwurf verwerfen"],
            "pl": ["Zakończ", "Zmiany do sprawdzenia", "Sprawdź zmianę", "Odrzuć szkic"],
            "lt": ["Baigti", "Tikrinamos pamainos", "Patikrinti pamainą", "Atmesti juodraštį"],
            "lv": ["Pabeigt", "Pārbaudāmās maiņas", "Pārbaudīt maiņu", "Atmest melnrakstu"],
            "nl": ["Beëindigen", "Diensten ter controle", "Dienst controleren", "Concept verwijderen"],
            "pt": ["Terminar", "Turnos a rever", "Rever turno", "Descartar rascunho"],
            "cs": ["Ukončit", "Směny ke kontrole", "Zkontrolovat směnu", "Zahodit koncept"],
            "sk": ["Ukončiť", "Zmeny na kontrolu", "Skontrolovať zmenu", "Zahodiť koncept"],
            "hu": ["Befejezés", "Ellenőrzésre váró műszakok", "Műszak ellenőrzése", "Piszkozat elvetése"],
            "ro": ["Încheie", "Ture de verificat", "Verifică tura", "Elimină ciorna"],
            "bg": ["Приключи", "Смени за преглед", "Прегледай смяната", "Изхвърли черновата"],
            "hr": ["Završi", "Smjene za pregled", "Pregledaj smjenu", "Odbaci skicu"],
            "sl": ["Končaj", "Izmene za pregled", "Preglej izmeno", "Zavrzi osnutek"],
            "el": ["Λήξη", "Βάρδιες προς έλεγχο", "Έλεγχος βάρδιας", "Απόρριψη προχείρου"],
            "uk": ["Завершити", "Зміни на перевірці", "Перевірити зміну", "Видалити чернетку"],
            "is": ["Ljúka", "Vaktir til yfirferðar", "Fara yfir vakt", "Fleygja drögum"]
        ]
        return (translations[language] ?? ["Finish", "Shifts awaiting review", "Review shift", "Discard draft"])[rawValue]
    }
}
