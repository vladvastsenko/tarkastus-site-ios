import SwiftUI
import GoogleMobileAds
import UserMessagingPlatform

@MainActor
final class SiteAds: ObservableObject {
    @Published private(set) var ready = false
    @Published private(set) var privacyRequired = false
    private var preparing = false
    private var consentChecked = false
    private var started = false
    private var loading = false
    private var interstitial: InterstitialAd?
    private var loadedAt: Date?
    private let countKey = "siteFreePDFCount"

    static func allowed(_ premium: SitePremium, _ network: SiteNetwork) -> Bool {
#if DEBUG
        return premium.entitlementLoaded && !premium.hasPremium && network.status == .online
#else
        return false // Production IDs and privacy configuration must be reviewed first.
#endif
    }

    func prepare(premium: SitePremium, network: SiteNetwork) async {
        guard Self.allowed(premium, network), !preparing else { return }
        preparing = true
        defer { preparing = false }
        if !consentChecked {
            let success = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters()) { error in
                    continuation.resume(returning: error == nil)
                }
            }
            guard !Task.isCancelled, Self.allowed(premium, network), success else { return }
            do { try await ConsentForm.loadAndPresentIfRequired(from: nil) }
            catch { return }
            consentChecked = true
        }
        guard !Task.isCancelled, Self.allowed(premium, network) else { return }
        privacyRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        guard ConsentInformation.shared.canRequestAds else { ready = false; return }
        if !started {
            await MobileAds.shared.start()
            started = true
        }
        guard !Task.isCancelled, Self.allowed(premium, network) else { ready = false; return }
        ready = ConsentInformation.shared.canRequestAds
        await preload(premium: premium, network: network)
    }

    private func preload(premium: SitePremium, network: SiteNetwork) async {
        guard !Task.isCancelled, Self.allowed(premium, network), ready, !loading,
              ConsentInformation.shared.canRequestAds else { return }
        if let loadedAt, (0..<3300).contains(Date().timeIntervalSince(loadedAt)), interstitial != nil { return }
        interstitial = nil
        loading = true
        defer { loading = false }
        do {
            let ad = try await InterstitialAd.load(with: "ca-app-pub-3940256099942544/4411468910", request: GoogleMobileAds.Request())
            guard !Task.isCancelled, Self.allowed(premium, network), ready,
                  ConsentInformation.shared.canRequestAds else { return }
            interstitial = ad
            loadedAt = Date()
        } catch { }
    }

    func recordExport(premium: SitePremium, network: SiteNetwork) {
        guard Self.allowed(premium, network) else { return }
        let count = min(20, UserDefaults.standard.integer(forKey: countKey) + 1)
        UserDefaults.standard.set(count, forKey: countKey)
    }

    // Only at the natural transition back to the main page, never during PDF generation or preview.
    func showPending(premium: SitePremium, network: SiteNetwork) async {
        guard !Task.isCancelled, Self.allowed(premium, network), ready else { return }
        await preload(premium: premium, network: network)
        guard !Task.isCancelled else { return }
        guard UserDefaults.standard.integer(forKey: countKey) >= 20, Self.allowed(premium, network), ready,
              ConsentInformation.shared.canRequestAds,
              let ad = interstitial, let loadedAt,
              (0..<3300).contains(Date().timeIntervalSince(loadedAt)) else { return }
        interstitial = nil
        self.loadedAt = nil
        UserDefaults.standard.set(0, forKey: countKey)
        ad.present(from: nil)
    }

    func privacyOptions(premium: SitePremium, network: SiteNetwork) async {
        guard Self.allowed(premium, network), privacyRequired else { return }
        ready = false
        interstitial = nil
        loadedAt = nil
        do { try await ConsentForm.presentPrivacyOptionsForm(from: nil) }
        catch { }
        await prepare(premium: premium, network: network)
    }
}

struct SiteTestBanner: UIViewRepresentable {
    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: AdSizeBanner)
        banner.adUnitID = "ca-app-pub-3940256099942544/2934735716"
        banner.rootViewController = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.filter { $0.activationState == .foregroundActive }.flatMap { $0.windows }.first(where: { $0.isKeyWindow })?.rootViewController
        banner.load(GoogleMobileAds.Request())
        return banner
    }
    func updateUIView(_ uiView: BannerView, context: Context) {}
}

enum SiteAdsPrivacyWords {
    static func label(_ language: String) -> String {
        let translations = [
            "en": "Advertising privacy options",
            "fi": "Mainonnan tietosuoja-asetukset",
            "ru": "Настройки конфиденциальности рекламы",
            "et": "Reklaamide privaatsusseaded",
            "sv": "Integritetsinställningar för annonser",
            "nb": "Personverninnstillinger for annonser",
            "da": "Privatlivsindstillinger for annoncer",
            "lv": "Reklāmu konfidencialitātes iestatījumi",
            "fr": "Options de confidentialité publicitaire",
            "es": "Opciones de privacidad publicitaria",
            "it": "Opzioni di privacy pubblicitaria",
            "pl": "Ustawienia prywatności reklam",
            "nl": "Privacyopties voor advertenties",
            "pt": "Opções de privacidade de anúncios",
            "cs": "Nastavení soukromí reklam",
            "sk": "Nastavenia súkromia reklám",
            "hu": "Hirdetési adatvédelmi beállítások",
            "ro": "Opțiuni de confidențialitate pentru reclame",
            "bg": "Настройки за поверителност на рекламите",
            "hr": "Postavke privatnosti oglasa",
            "sl": "Nastavitve zasebnosti oglasov",
            "el": "Επιλογές απορρήτου διαφημίσεων",
            "uk": "Налаштування конфіденційності реклами",
            "de": "Datenschutzeinstellungen für Werbung",
            "lt": "Reklamų privatumo nustatymai"
        ]
        return translations[language] ?? translations["en"]!
    }
}
