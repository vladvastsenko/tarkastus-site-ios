import SwiftUI
import GoogleSignIn

@MainActor final class SiteStore: ObservableObject {
    @Published private(set) var archive = SiteArchive()
    @Published private(set) var available = false
    @Published var error: String?
    var editingAllowed: () -> Bool = { false }
    init() {
        do { archive = try SiteArchive.read(); available = true }
        catch { self.error = SiteDataError.unavailable.localizedDescription }
    }
    func restoreBackup(_ data: Data) -> Bool {
        guard available, editingAllowed() else { return false }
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
        commit { try $0.editTime { try $0.reconcile(clock) } }
    }
    @discardableResult func update(_ edit: (inout SiteArchive) throws -> Void) -> Bool {
        guard editingAllowed() else {
            let language=UserDefaults.standard.string(forKey:"siteLanguage") ?? "en"
            error=language=="ru" ? "В Free для изменения данных требуется интернет." : language=="fi" ? "Free vaatii internet-yhteyden tietojen muuttamiseen." : "Free requires a connection to modify records."
            return false
        }
        return commit(edit)
    }
    @discardableResult private func commit(_ edit: (inout SiteArchive) throws -> Void) -> Bool {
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
    @StateObject private var network = SiteNetwork()
    @StateObject private var ads = SiteAds()
    @Environment(\.scenePhase) private var phase
    @AppStorage("siteLanguage") private var language = "en"
    @AppStorage("siteOnboarded") private var onboarded = false
    @State private var greeting = UserDefaults.standard.bool(forKey: "siteOnboarded")
    var body: some Scene {
        WindowGroup {
            SiteBiometricGate {
            Group {
                if !onboarded {
                    SiteWelcomeLayout {
                        VStack(spacing: 12) {
                            Picker(SiteLabels.text(22, language), selection: $language) {
                                ForEach(SiteLabels.languages, id: \.self) { Text(SiteLabels.languageName($0)).tag($0) }
                            }.pickerStyle(.menu)
                            Button {
                                greeting = false
                                onboarded = true
                            } label: {
                                Text(SiteLabels.text(152, language)).frame(maxWidth: .infinity).padding(.vertical, 8)
                            }.buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("onboarding-continue")
                        }
                    }
                } else if greeting {
                    SiteWelcomeLayout {
                        Text(greetingText).font(.title2.weight(.semibold))
                            .multilineTextAlignment(.center)
                    }
                    .task {
                        do {
                            try await Task.sleep(nanoseconds: 2_500_000_000)
                            greeting = false
                        } catch { }
                    }
                } else {
                    NavigationStack { SiteHome() }
                }
            }
            }
            .task {
                store.editingAllowed = { SiteAccessPolicy.canEdit(premium: premium.hasPremium, online: network.status == .online) }
                store.reconcileTimers()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if !Task.isCancelled { store.reconcileTimers() }
                }
            }
            .environmentObject(store)
            .environmentObject(premium)
            .environmentObject(network)
            .environmentObject(ads)
            .task { await premium.start() }
            .task(id: store.archive.events) { await SiteReminders.synchronize(store.archive.events) }
            .onChange(of: phase) { p in if p == .active { Task { await premium.refresh(); await SiteReminders.synchronize(store.archive.events) } } }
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

private struct SiteWelcomeLayout<Footer: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ViewBuilder var footer: () -> Footer
    var body: some View {
        GeometryReader { geo in
            let horizontal = geo.size.width > geo.size.height && geo.size.width >= 580 && !dynamicTypeSize.isAccessibilitySize
            ScrollView {
                Group {
                    if horizontal {
                        HStack(spacing: 16) {
                            artwork.frame(width: min(geo.size.width * 0.44, 500))
                            footer().frame(maxWidth: 360)
                        }
                    } else {
                        VStack(spacing: 16) {
                            artwork.frame(maxHeight: min(geo.size.height * 0.55, 500))
                            footer().frame(maxWidth: 360)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: max(0, geo.size.height))
            }
        }
        .foregroundStyle(Color(red: 0.06, green: 0.25, blue: 0.14))
        .background(
            LinearGradient(colors: [Color(red: 0.68, green: 0.86, blue: 0.70),
                                   Color(red: 0.94, green: 0.98, blue: 0.94),
                                   Color(red: 0.77, green: 0.90, blue: 0.78)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        )
        .environment(\.colorScheme, .light)
    }
    private var artwork: some View {
        Image("SiteWelcome").resizable().scaledToFit().accessibilityHidden(true)
    }
}

struct SiteHome: View {
    @EnvironmentObject private var store: SiteStore
    @EnvironmentObject private var premium: SitePremium
    @EnvironmentObject private var network: SiteNetwork
    @EnvironmentObject private var ads: SiteAds
    @AppStorage("siteLanguage") private var language = "en"
    @Environment(\.colorScheme) private var colorScheme
    private var homeCanvas: Color {
        colorScheme == .dark ? Color(uiColor: .systemGroupedBackground) : Color(red: 240/255, green: 247/255, blue: 241/255)
    }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        // UIKit collection layout asserted while self-sizing the Home calendar row
        // after onboarding on iOS 26. The dashboard has bounded sections and
        // does not need List's collection-cell invalidation path.
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SiteHomePanel {
                    NavigationLink { SitePremiumView() } label: { Label(premium.hasPremium ? "Premium" : "Free", systemImage: premium.hasPremium ? "crown.fill" : "crown") }
                    if !premium.hasPremium && network.status != .online {
                        Label(language == "ru" ? "Без интернета: только просмотр. Premium — работа офлайн." : language == "fi" ? "Ilman verkkoa: vain katselu. Premium toimii offline." : "Offline: read only. Premium supports offline work.", systemImage: "wifi.slash").font(.caption)
                    }
                }
                SiteHomePanel { SiteMonthCalendar() }
                SiteHomePanel(title: t(273)) {
                    LabeledContent(t(26), value: String(store.archive.timeBook?.workersOnSite(day: SiteDate.key(Date())) ?? 0))
                    Picker(t(273), selection: Binding(get: { store.archive.activeProjectID }, set: { id in
                        store.update { $0.activeProjectID = id }
                    })) {
                        Text("—").tag(UUID?.none)
                        ForEach(store.archive.projects) { Text($0.name).tag(Optional($0.id)) }
                    }.disabled(!store.available)
                    if let project = store.archive.activeProjectID ?? store.archive.projects.first?.id {
                        NavigationLink { SiteProjectMetricsView(projectID:project) } label: { SiteModuleLabel(title:t(274),module:8) }
                    }
                }
                SiteHomePanel(title: t(275)) {
                    NavigationLink { SiteClientsView() } label: { SiteModuleLabel(title: t(1), module: 0) }.accessibilityIdentifier("home-clients")
                    NavigationLink { SiteProjectsView() } label: { SiteModuleLabel(title: t(2), module: 1) }
                    NavigationLink { SiteDiaryList() } label: { SiteModuleLabel(title: t(3), module: 2) }
                    NavigationLink { SiteTimeView() } label: { SiteModuleLabel(title: t(43), module: 4) }
                    NavigationLink { SitePlanningView() } label: { SiteModuleLabel(title: t(64), module: 5) }
                    NavigationLink { SiteFinanceView() } label: { SiteModuleLabel(title: t(129), module: 8) }
                    NavigationLink { SiteProcurementView() } label: { SiteModuleLabel(title: t(191), module: 10) }
                    NavigationLink { SiteSafetyView(defectsOnly: false) } label: { SiteModuleLabel(title: t(154), module: 9) }
                    NavigationLink { SiteSafetyView(defectsOnly: true) } label: { SiteModuleLabel(title: t(390), module: 17) }
                    NavigationLink { SiteQualityView() } label: { SiteModuleLabel(title: t(208) + " / " + t(376), module: 15) }
                    NavigationLink { SiteDocumentsView() } label: { SiteModuleLabel(title: t(255), module: 13) }
                    if premium.hasPremium {
                        NavigationLink { SiteDriveView() } label: { Label("Google Drive", systemImage: "externaldrive") }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(homeCanvas.ignoresSafeArea())
        .tint(colorScheme == .dark ? Color(red: 167/255, green: 220/255, blue: 198/255) : Color(red: 35/255, green: 101/255, blue: 93/255))
        .safeAreaInset(edge: .bottom) {
            if SiteAds.allowed(premium, network) && ads.ready { SiteTestBanner().frame(width: 320, height: 50) }
        }
        .task(id: SiteAds.allowed(premium, network)) {
            if SiteAds.allowed(premium, network) { await ads.prepare(premium: premium, network: network); await ads.showPending(premium: premium, network: network) }
        }
        .navigationTitle(t(271))
        .toolbar {
            ToolbarItem(placement: .principal) { Image("SiteHeaderIcon").resizable().scaledToFit().frame(width: 36, height: 36).accessibilityLabel("Tarkastus Site") }
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink { SiteSettingsView(profile: store.archive.profile) } label: { Image(systemName: "gearshape") }.accessibilityIdentifier("home-settings")
            }
        }
    }
}

private struct SiteHomePanel<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String?
    @ViewBuilder let content: () -> Content

    init(title: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            colorScheme == .dark ? Color(uiColor: .secondarySystemGroupedBackground) : .white,
            in: RoundedRectangle(cornerRadius: 12)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(colorScheme == .dark ? Color(uiColor: .separator) : Color(red: 216/255, green: 225/255, blue: 221/255), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}
