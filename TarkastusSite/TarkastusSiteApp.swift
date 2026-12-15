import SwiftUI
import GoogleSignIn

@MainActor final class SiteStore: ObservableObject {
    @Published private(set) var archive = SiteArchive()
    @Published private(set) var available = false
    @Published var error: String?
    init() {
        do { archive = try SiteArchive.read(); available = true }
        catch { self.error = SiteDataError.unavailable.localizedDescription }
    }
    func restoreBackup(_ data: Data) -> Bool {
        guard available else { return false }
        do {
            let (next,language)=try SiteBackup.restore(data,current:archive)
            archive=next
            if SiteLabels.languages.contains(language) { UserDefaults.standard.set(language,forKey:"siteLanguage") }
            return true
        } catch { self.error=error.localizedDescription;return false }
    }
    func reconcileTimers() {
        let clock = SiteClock.now
        guard archive.timeBook?.due(clock) == true else { return }
        update { try $0.editTime { try $0.reconcile(clock) } }
    }
    @discardableResult func update(_ edit: (inout SiteArchive) throws -> Void) -> Bool {
        guard available else { error = SiteDataError.unavailable.localizedDescription; return false }
        do {
            var next = archive
            try edit(&next)
            try next.write()
            archive = next
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
}
@main struct TarkastusSiteApp: App {
    @StateObject private var store = SiteStore()
    @StateObject private var premium = SitePremium()
    @Environment(\.scenePhase) private var phase
    @AppStorage("siteLanguage") private var language = "en"
    @AppStorage("siteOnboarded") private var onboarded = false
    @State private var greeting = UserDefaults.standard.bool(forKey: "siteOnboarded")
    var body: some Scene {
        WindowGroup {
            Group {
                if !onboarded {
                    VStack(spacing: 16) {
                        Image("SiteWelcome").resizable().scaledToFit()
                        Picker(SiteLabels.text(22, language), selection: $language) {
                            ForEach(SiteLabels.languages, id: \.self) { Text(SiteLabels.languageName($0)).tag($0) }
                        }.pickerStyle(.menu)
                        Button(SiteLabels.text(152, language)) { greeting = false; onboarded = true }
                            .buttonStyle(.borderedProminent)
                    }.padding()
                } else if greeting {
                    VStack(spacing: 14) {
                        Image("SiteWelcome").resizable().scaledToFit()
                        Text(greetingText).font(.title2.bold())
                    }.padding().task {
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        if !Task.isCancelled { greeting = false }
                    }
                } else {
                    NavigationStack { SiteHome() }
                }
            }
            .task {
                store.reconcileTimers()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if !Task.isCancelled { store.reconcileTimers() }
                }
            }
            .environmentObject(store)
            .environmentObject(premium)
            .task { await premium.start() }
            .onChange(of: phase) { p in if p == .active { Task { await premium.refresh() } } }
            .onOpenURL { url in if SiteDriveConfig.clientID != nil { _ = GIDSignIn.sharedInstance.handle(url) } }
            .environment(\.locale, Locale(identifier: language))
            .tint(.green)
            .alert(SiteLabels.text(19, language), isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
                Button("OK") { store.error = nil }
            } message: { Text(store.error ?? "") }
        }
    }
    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let title = SiteLabels.text(hour < 5 || hour >= 18 ? 327 : hour < 12 ? 325 : 326, language)
        let name = store.archive.profile.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? title : title + ", " + name
    }
}

struct SiteHome: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        List {
            Section(t(57)) {
                ForEach(store.archive.events(on: SiteDate.key(Date()))) { event in
                    HStack { Text(event.time).monospacedDigit(); Text(event.title) }
                }
                ForEach(store.archive.plan?.deadlines(SiteDate.key(Date())) ?? []) { task in
                    Label(task.title, systemImage: "checklist").font(.callout)
                }
                ForEach(Array((store.archive.safetyBook?.deadlines(SiteDate.key(Date())) ?? []).enumerated()), id: \.offset) { _, title in
                    Label(title, systemImage: "exclamationmark.triangle").font(.callout)
                }
                ForEach(Array((store.archive.qualityBook?.deadlines(SiteDate.key(Date())) ?? []).enumerated()), id: \.offset) { _, title in
                    Label(title, systemImage: "doc.text").font(.callout)
                }
                SiteMonthCalendar()
            }
            Section(t(273)) {
                Picker(t(273), selection: Binding(get: { store.archive.activeProjectID }, set: { id in
                    store.update { $0.activeProjectID = id }
                })) {
                    Text("—").tag(UUID?.none)
                    ForEach(store.archive.projects) { Text($0.name).tag(Optional($0.id)) }
                }.disabled(!store.available)
            }
            Section(t(275)) {
                NavigationLink { SiteClientsView() } label: { Label(t(1), systemImage: "person.2") }
                NavigationLink { SiteProjectsView() } label: { Label(t(2), systemImage: "building.2") }
                NavigationLink { SiteDiaryList() } label: { Label(t(3), systemImage: "book.closed") }
                NavigationLink { SiteTimeView() } label: { Label(t(43), systemImage: "clock") }
                NavigationLink { SitePlanningView() } label: { Label(t(64), systemImage: "checklist") }
                NavigationLink { SiteFinanceView() } label: { Label(t(129), systemImage: "chart.bar") }
                NavigationLink { SiteProcurementView() } label: { Label(t(191), systemImage: "shippingbox") }
                NavigationLink { SiteSafetyView(defectsOnly: false) } label: { Label(t(154), systemImage: "shield.checkered") }
                NavigationLink { SiteSafetyView(defectsOnly: true) } label: { Label(t(390), systemImage: "exclamationmark.triangle") }
                NavigationLink { SiteQualityView() } label: { Label(t(208) + " / " + t(376), systemImage: "checkmark.seal") }
                NavigationLink { SiteDocumentsView() } label: { Label(t(255), systemImage: "folder") }
                NavigationLink { SiteDriveView() } label: { Label("Google Drive", systemImage: "externaldrive") }
            }
        }
        .navigationTitle(t(271))
        .toolbar {
            ToolbarItem(placement: .principal) { Image("SiteHeaderIcon").resizable().scaledToFit().frame(width: 36, height: 36).accessibilityLabel("Tarkastus Site") }
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink { SiteSettingsView(profile: store.archive.profile) } label: { Image(systemName: "gearshape") }
            }
        }
    }
}
