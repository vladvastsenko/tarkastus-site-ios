import SwiftUI

struct SiteMonthCalendar: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var month = Date()
    @State private var selected = Date()
    @State private var editing: SiteEvent?
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: language); return c }
    private var days: [Date?] {
        let c = calendar
        guard let interval = c.dateInterval(of: .month, for: month), let range = c.range(of: .day, in: .month, for: month) else { return [] }
        let offset = (c.component(.weekday, from: interval.start) - c.firstWeekday + 7) % 7
        return Array(repeating: nil, count: offset) + range.compactMap { c.date(byAdding: .day, value: $0 - 1, to: interval.start) }.map(Optional.some)
    }
    private var weekdays: [String] {
        let names = calendar.shortStandaloneWeekdaySymbols
        let n = calendar.firstWeekday - 1
        return Array(names[n...] + names[..<n])
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(SiteLabels.text(346, language)).font(.headline)
            todayAgenda
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(.borderless)
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: language)))).font(.headline)
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(.borderless)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 6) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, day in Text(day).font(.caption2).foregroundStyle(.secondary) }
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    if let day {
                        let key = SiteDate.key(day)
                        Button { selected = day } label: {
                            VStack(spacing: 2) {
                                Text(String(calendar.component(.day, from: day))).font(.callout)
                                Circle().fill(store.archive.events(on: key).isEmpty && (store.archive.plan?.deadlines(key).isEmpty ?? true) && (store.archive.safetyBook?.deadlines(key).isEmpty ?? true) && (store.archive.qualityBook?.deadlines(key).isEmpty ?? true) ? Color.clear : .green).frame(width: 4, height: 4)
                            }.frame(maxWidth: .infinity, minHeight: 34)
                                .background(calendar.isDate(day, inSameDayAs: selected) ? Color.green.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                        }.buttonStyle(.borderless)
                    } else { Color.clear.frame(height: 34) }
                }
            }
            HStack {
                Text(selected.formatted(.dateTime.day().month().locale(Locale(identifier: language)))).font(.headline)
                Spacer()
                Button { editing = SiteEvent(date: SiteDate.key(selected)) } label: { Image(systemName: "plus.circle.fill").font(.title2) }.buttonStyle(.borderless).disabled(!store.available)
            }
            ForEach(store.archive.plan?.deadlines(SiteDate.key(selected)) ?? []) { task in
                Label(task.title, systemImage: "checklist").font(.caption)
            }
            ForEach(Array((store.archive.safetyBook?.deadlines(SiteDate.key(selected)) ?? []).enumerated()), id: \.offset) { _, title in
                Label(title, systemImage: "exclamationmark.triangle").font(.caption)
            }
            ForEach(Array((store.archive.qualityBook?.deadlines(SiteDate.key(selected)) ?? []).enumerated()), id: \.offset) { _, title in
                Label(title, systemImage: "doc.text").font(.caption)
            }
            ForEach(store.archive.events(on: SiteDate.key(selected))) { event in
                Button { editing = event } label: {
                    HStack { Text(event.time); Text(event.title); Spacer(); Image(systemName: "pencil") }
                }.buttonStyle(.borderless)
            }
        }
        .sheet(item: $editing) { SiteEventEditor(event: $0) }
    }
    // Android Home promotes only user-entered events for today. Project deadlines
    // are still visible as grid dots and in the selected day's details below.
    @ViewBuilder private var todayAgenda: some View {
        let events = store.archive.events(on: SiteDate.key(Date()))
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(SiteLabels.text(57, language)).font(.subheadline.bold())
                    .accessibilityAddTraits(.isHeader)
                ForEach(events) { event in
                    Button { editing = event } label: {
                        HStack(spacing: 8) {
                            Text(event.time).monospacedDigit()
                            Text(event.title)
                            Spacer()
                            if event.reminderMinutes != nil {
                                Image(systemName: "clock").accessibilityHidden(true)
                            }
                            Image(systemName: "pencil").accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                }
            }
            .accessibilityIdentifier("site-home-today-agenda")
        }
    }

    private func move(_ step: Int) { month = calendar.date(byAdding: .month, value: step, to: month) ?? month }
}
struct SiteEventEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var event: SiteEvent
    @State private var deleting = false
    @State private var reminderNotice = false
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                TextField(t(348), text: $event.title)
                TextField(t(13), text: $event.date)
                Stepper(event.time, value: $event.minute, in: 0...1439, step: 5)
                Toggle(t(349),isOn:Binding(get:{event.reminderMinutes != nil},set:{event.reminderMinutes=$0 ? 15 : nil}))
                if event.reminderMinutes != nil {
                    TextField(t(350),value:Binding(get:{event.reminderMinutes ?? 15},set:{event.reminderMinutes=$0}),format:.number).keyboardType(.numberPad)
                    Button(t(352)){Task{reminderNotice = !(await SiteReminders.authorize());await SiteReminders.synchronize(store.archive.events)}}
                    if reminderNotice{Text(t(351)).font(.caption)}
                }
                TextField(t(21), text: $event.notes, axis: .vertical)
                if store.archive.events.contains(where: { $0.id == event.id }) {
                    Button(t(35), role: .destructive) { deleting = true }
                }
            }
            .navigationTitle(t(347))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(t(14)) {
                    if store.update({ SiteArchive.upsert(event, in: &$0.events) }) {
                        let wantsReminder=event.reminderMinutes != nil
                        Task { if wantsReminder { _ = await SiteReminders.authorize() }; await SiteReminders.synchronize(store.archive.events) }
                        dismiss()
                    }
                } }
            }
            .confirmationDialog(t(35) + "?", isPresented: $deleting) {
                Button(t(35), role: .destructive) { if store.update({ $0.events.removeAll { $0.id == event.id } }) { dismiss() } }
            }
        }
    }
}
struct SiteClientsView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var editing: SiteClient?
    var body: some View {
        List {
            ForEach(store.archive.clients) { client in
                Button { editing = client } label: { HStack { Text(client.name); Spacer(); Image(systemName: "pencil") } }
            }
        }.navigationTitle(SiteLabels.text(1, language))
            .toolbar { Button { editing = SiteClient() } label: { Image(systemName: "plus") }.disabled(!store.available).accessibilityIdentifier("add-client") }
            .sheet(item: $editing) { SiteClientEditor(client: $0) }
    }
}
struct SiteClientEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var client: SiteClient
    @State private var deleting = false
    var body: some View {
        NavigationStack {
            Form {
                TextField(SiteLabels.text(8, language), text: $client.name).accessibilityIdentifier("client-name-field")
                TextField(SiteLabels.text(9, language), text: $client.contact)
                if store.archive.clients.contains(where: { $0.id == client.id }) {
                    Button(SiteLabels.text(35, language), role: .destructive) { deleting = true }
                }
            }
            .navigationTitle(SiteLabels.text(5, language))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(SiteLabels.text(15, language)) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(SiteLabels.text(14, language)) { if store.update({ SiteArchive.upsert(client, in: &$0.clients) }) { dismiss() } }.accessibilityIdentifier("save-client") }
            }
            .confirmationDialog(SiteLabels.text(35, language) + "?", isPresented: $deleting) {
                Button(SiteLabels.text(35, language), role: .destructive) { if store.update({ try $0.removeClient(client.id) }) { dismiss() } }
            }
        }
    }
}
struct SiteProjectsView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var editing: SiteProject?
    var body: some View {
        List {
            ForEach(store.archive.projects) { project in
                VStack(alignment:.leading,spacing:8) {
                    Button { editing = project } label: {
                        VStack(alignment: .leading) { Text(project.name); Text([project.street, project.city].filter { !$0.isEmpty }.joined(separator: ", ")).font(.caption) }
                    }.buttonStyle(.borderless)
                    NavigationLink { SiteProjectMetricsView(projectID:project.id) } label: { SiteModuleLabel(title:SiteLabels.text(274,language),module:8) }
                }
            }
        }.navigationTitle(SiteLabels.text(2, language))
            .toolbar { Button { if let client = store.archive.clients.first { editing = SiteProject(clientID: client.id) } } label: { Image(systemName: "plus") }.disabled(!store.available || store.archive.clients.isEmpty) }
            .sheet(item: $editing) { SiteProjectEditor(project: $0) }
    }
}
struct SiteProjectEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var project: SiteProject
    @State private var deleting = false
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                Picker(t(5), selection: $project.clientID) { ForEach(store.archive.clients) { Text($0.name).tag($0.id) } }
                TextField(t(8), text: $project.name)
                TextField(t(10), text: $project.street)
                TextField(t(11), text: $project.city)
                TextField(t(12), text: $project.country).textInputAutocapitalization(.characters)
                if store.archive.projects.contains(where: { $0.id == project.id }) {
                    Button(t(35), role: .destructive) { deleting = true }
                }
            }.navigationTitle(t(6))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(t(14)) { if store.update({ SiteArchive.upsert(project, in: &$0.projects) }) { dismiss() } } }
            }
            .confirmationDialog(t(35) + "?", isPresented: $deleting) {
                Button(t(35), role: .destructive) { if store.update({ try $0.removeProject(project.id) }) { dismiss() } }
            }
        }
    }
}
struct SiteDiaryList: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var editing: SiteDiary?
    private var selected: UUID? { store.archive.activeProjectID }
    var body: some View {
        List {
            ForEach(store.archive.diary.filter { selected == nil || $0.projectID == selected }.sorted { $0.date > $1.date }) { entry in
                Button { editing = entry } label: {
                    VStack(alignment: .leading) {
                        Text(entry.date)
                        Text(entry.workPerformed).lineLimit(2).font(.caption)
                    }
                }
            }
        }.navigationTitle(SiteLabels.text(3, language))
            .toolbar { Button { if let project = selected ?? store.archive.projects.first?.id { editing = SiteDiary(projectID: project) } } label: { Image(systemName: "plus") }.disabled(!store.available || store.archive.projects.isEmpty) }
            .sheet(item: $editing) { SiteDiaryEditor(entry: $0) }
    }
}
struct SiteDiaryEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var entry: SiteDiary
    @State private var deleting = false
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                Picker(t(6), selection: $entry.projectID) { ForEach(store.archive.projects) { Text($0.name).tag($0.id) } }
                TextField(t(13), text: $entry.date)
                TextField(t(25), text: $entry.weather)
                Toggle(t(26), isOn: Binding(get: { entry.workerCount != nil }, set: { entry.workerCount = $0 ? 0 : nil }))
                if entry.workerCount != nil {
                    Stepper(String(entry.workerCount ?? 0), value: Binding(get: { entry.workerCount ?? 0 }, set: { entry.workerCount = $0 }), in: 0...10000)
                }
                TextField(t(31), text: $entry.responsible)
                TextField(t(27), text: $entry.workPerformed, axis: .vertical)
                TextField(t(28), text: $entry.deliveries, axis: .vertical)
                TextField(t(29), text: $entry.interruptions, axis: .vertical)
                TextField(t(30), text: $entry.safety, axis: .vertical)
                TextField(t(21), text: $entry.notes, axis: .vertical)
                Section(t(33)) { SitePhotoField(photos: $entry.photos) }
                if store.archive.diary.contains(where: { $0.id == entry.id }) { Button(t(35), role: .destructive) { deleting = true } }
            }.navigationTitle(t(7))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(t(14)) { if store.update({ SiteArchive.upsert(entry, in: &$0.diary) }) { dismiss() } } }
            }
            .confirmationDialog(t(35) + "?", isPresented: $deleting) {
                Button(t(35), role: .destructive) { if store.update({ $0.diary.removeAll { $0.id == entry.id } }) { dismiss() } }
            }
        }
    }
}
struct SiteSettingsView: View {
    @EnvironmentObject private var store: SiteStore
    @EnvironmentObject private var premium: SitePremium
    @EnvironmentObject private var network: SiteNetwork
    @EnvironmentObject private var ads: SiteAds
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var profile: SiteProfile
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        Form {
            NavigationLink { SiteUserGuide(language: language) } label: { Label(SiteUserGuide.title(language), systemImage: "book") }
            Section(t(321)) {
                TextField(t(322), text: $profile.firstName)
                TextField(t(323), text: $profile.lastName)
                TextField(t(334), text: $profile.role)
                TextField("Company", text: $profile.company)
                TextField("Business ID", text: $profile.businessID)
                TextField("Phone", text: $profile.phone)
                TextField(t(358), text: $profile.email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                TextField("Address", text: $profile.address)
            }
            NavigationLink { SitePDFLayoutView(layout: Binding(get: { profile.pdfLayout ?? SitePDFLayout() }, set: { profile.pdfLayout = $0 })) } label: { Label(t(333), systemImage: "doc.text") }.accessibilityIdentifier("settings-pdf-layout")
            Picker(t(22), selection: $language) { ForEach(SiteLabels.languages, id: \.self) { Text(SiteLabels.languageName($0)).tag($0) } }
            Picker(t(23), selection: $profile.documentLanguage) { ForEach(SiteLabels.languages, id: \.self) { Text(SiteLabels.languageName($0)).tag($0) } }
            Picker(t(107), selection: $profile.currency) { ForEach(SiteMoney.currencies, id: \.self) { Text($0).tag($0) } }
            SiteBiometricSetting()
            if SiteAds.allowed(premium,network) && ads.privacyRequired {
                Button(SiteAdsPrivacyWords.label(language)) { Task { await ads.privacyOptions(premium:premium,network:network) } }
            }
            NavigationLink("Premium") { SitePremiumView() }
            if premium.hasPremium {
                NavigationLink("Google Drive") { SiteDriveView() }.accessibilityIdentifier("settings-drive")
            }
            Link(destination: URL(string: "https://vladi.fi/")!) {
                Text(verbatim: "VLADI Mobile Tools & Vision · vladi.fi")
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("settings-vladi-website")
        }.navigationTitle(t(4))
            .toolbar { Button(t(14)) { if store.update({ $0.profile = profile }) { dismiss() } }.disabled(!store.available) }
    }
}
