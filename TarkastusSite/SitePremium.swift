import SwiftUI
import StoreKit

@MainActor
final class SitePremium: ObservableObject {
    // Must match the subscription created in App Store Connect.
    static let productID = "fi.vladi.tarkastussite.premium.monthly"
    @Published private(set) var entitled = false
    @Published private(set) var entitlementLoaded = false
    @Published private(set) var product: Product?
    @Published private(set) var busy = false
    @Published private(set) var message = ""
#if DEBUG
    @Published var testPremium = UserDefaults.standard.object(forKey: "siteTestPremium") == nil || UserDefaults.standard.bool(forKey: "siteTestPremium") {
        didSet { UserDefaults.standard.set(testPremium, forKey: "siteTestPremium") }
    }
#endif
    private var listener: Task<Void, Never>?
    private var expirationTask: Task<Void, Never>?
    private var refreshGeneration = UUID()

    var canUseLocalBackups: Bool { hasPremium }

    var hasPremium: Bool {
#if DEBUG
        testPremium || entitled
#else
        entitled
#endif
    }

    // Release access remains closed until the Drive OAuth production review is complete.
    var canUseDrive: Bool {
#if DEBUG
        hasPremium
#else
        false
#endif
    }

    func start() async {
        if listener == nil {
            listener = Task { [weak self] in
                for await update in StoreKit.Transaction.updates {
                    guard let self, !Task.isCancelled else { return }
                    if case .verified(let transaction) = update,
                       transaction.productID == Self.productID {
                        await self.refresh()
                        await transaction.finish()
                    }
                }
            }
        }
        await refresh()
    }

    func refresh() async {
        // StoreKit refreshes may overlap on foreground, purchase and transaction updates.
        // An older asynchronous result must never overwrite a newer entitlement.
        let generation = UUID()
        refreshGeneration = generation
        var active = false
        var latestExpiry: Date?
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.productID == Self.productID,
                  transaction.revocationDate == nil,
                  !transaction.isUpgraded else { continue }
            // currentEntitlements includes active and grace-period subscriptions.
            active = true
            if let date = transaction.expirationDate, date > Date() {
                latestExpiry = max(latestExpiry ?? date, date)
            }
        }
        guard !Task.isCancelled, refreshGeneration == generation else { return }
        entitled = active
        entitlementLoaded = true
        expirationTask?.cancel()
        if active {
            // During billing grace the original expiration can be in the past.
            // Recheck periodically instead of retaining Premium indefinitely.
            let delay = min(3600, max(1, latestExpiry.map { $0.timeIntervalSinceNow + 1 } ?? 3600))
            expirationTask = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: UInt64(min(delay, 31_536_000) * 1_000_000_000)) }
                catch { return }
                await self?.refresh()
            }
        }
    }

    func loadProduct() async {
        do {
            product = try await Product.products(for: [Self.productID]).first
            if product == nil { message = SitePremiumWords.text(.unavailable) }
        } catch { message = SitePremiumWords.text(.failed) }
    }

    var canPurchase: Bool {
#if DEBUG
        true
#else
        false
#endif
    }

    func purchase() async {
        guard canPurchase, !busy, let product else { return }
        busy = true
        message = ""
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result,
                      transaction.productID == Self.productID else {
                    message = SitePremiumWords.text(.failed)
                    return
                }
                await refresh()
                await transaction.finish()
            case .pending: message = SitePremiumWords.text(.pending)
            case .userCancelled: break
            @unknown default: message = SitePremiumWords.text(.failed)
            }
        } catch { message = SitePremiumWords.text(.failed) }
    }

    func restore() async {
        guard !busy else { return }
        busy = true
        message = ""
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            if !entitled { message = SitePremiumWords.text(.noPurchase) }
        } catch { message = SitePremiumWords.text(.failed) }
    }
}

enum SitePremiumWords: Int {
    case subscribe, restore, manage, unavailable, failed, pending, noPurchase, test, monthly, description, legal
    static func weeklyTrialText() -> String {
        let language = UserDefaults.standard.string(forKey: "siteLanguage") ?? "en"
        let labels: [String: String] = [
            "en": "7-day free trial",
            "fi": "7 päivän maksuton kokeilu",
            "ru": "7 дней бесплатно",
            "et": "7-päevane tasuta prooviperiood",
            "sv": "7 dagars gratis provperiod",
            "nb": "7 dagers gratis prøveperiode",
            "da": "7 dages gratis prøveperiode",
            "lv": "7 dienu bezmaksas izmēģinājums",
            "fr": "Essai gratuit de 7 jours",
            "es": "7 días de prueba gratuita",
            "it": "Prova gratuita di 7 giorni",
            "pl": "7 dni bezpłatnego okresu próbnego",
            "nl": "7 dagen gratis proberen",
            "pt": "7 dias de teste gratuito",
            "cs": "7denní bezplatná zkušební doba",
            "sk": "7-dňová bezplatná skúšobná doba",
            "hu": "7 napos ingyenes próbaidőszak",
            "ro": "Perioadă de probă gratuită de 7 zile",
            "bg": "7-дневен безплатен пробен период",
            "hr": "7 dana besplatnog probnog razdoblja",
            "sl": "7-dnevno brezplačno preizkusno obdobje",
            "el": "Δωρεάν δοκιμή 7 ημερών",
            "uk": "7 днів безкоштовного пробного періоду",
            "de": "7 Tage kostenlos testen",
            "lt": "7 dienų nemokamas bandomasis laikotarpis"
        ]
        return labels[language] ?? labels["en"]!
    }
    static func text(_ key: Self) -> String {
        let language = UserDefaults.standard.string(forKey: "siteLanguage") ?? "en"
        let table: [String: [String]] = [
            "en": ["Subscribe", "Restore purchases", "Manage subscription", "Subscription is not available yet.", "Store operation failed.", "Purchase pending.", "No active subscription found.", "Test Premium", "per month", "Offline work, no ads, and exchange of finished PDFs in a shared Google Drive folder.", "Subscription renews automatically unless cancelled. Terms and privacy policy apply."],
            "fi": ["Tilaa", "Palauta ostokset", "Hallinnoi tilausta", "Tilaus ei ole vielä saatavilla.", "Kauppatapahtuma epäonnistui.", "Osto odottaa vahvistusta.", "Aktiivista tilausta ei löytynyt.", "Testi-Premium", "kuukaudessa", "Offline-käyttö, ei mainoksia ja valmiiden PDF-tiedostojen vaihto yhteisessä Google Drive -kansiossa.", "Tilaus uusiutuu automaattisesti, ellei sitä peruuteta. Ehdot ja tietosuojakäytäntö ovat voimassa."],
            "ru": ["Оформить подписку", "Восстановить покупки", "Управлять подпиской", "Подписка пока недоступна.", "Ошибка магазина.", "Покупка ожидает подтверждения.", "Активная подписка не найдена.", "Тестовый Premium", "в месяц", "Работа без интернета, без рекламы и обмен готовыми PDF через общую папку Google Drive.", "Подписка продлевается автоматически, если её не отменить. Действуют условия и политика конфиденциальности."],
            "et": ["Telli", "Taasta ostud", "Halda tellimust", "Tellimus pole veel saadaval.", "Poe toiming ebaõnnestus.", "Ost ootab kinnitust.", "Aktiivset tellimust ei leitud.", "Test-Premium", "kuus", "Võrguühenduseta töö, reklaamideta ja valmis PDF-failide vahetamine ühises Google Drive'i kaustas.", "Tellimus uueneb automaatselt, kui seda ei tühistata. Kehtivad tingimused ja privaatsuspoliitika."],
            "sv": ["Prenumerera", "Återställ köp", "Hantera prenumeration", "Prenumerationen är ännu inte tillgänglig.", "Butiksåtgärden misslyckades.", "Köp väntar.", "Ingen aktiv prenumeration hittades.", "Test-Premium", "per månad", "Offlinearbete, inga annonser och utbyte av färdiga PDF-filer i en gemensam Google Drive-mapp.", "Prenumerationen förnyas automatiskt om den inte avslutas. Villkor och integritetspolicy gäller."],
            "nb": ["Abonner", "Gjenopprett kjøp", "Administrer abonnement", "Abonnementet er ikke tilgjengelig ennå.", "Butikkhandlingen mislyktes.", "Kjøpet venter.", "Ingen aktive abonnementer funnet.", "Test-Premium", "per måned", "Frakoblet arbeid, ingen annonser og utveksling av ferdige PDF-filer i en felles Google Drive-mappe.", "Abonnementet fornyes automatisk hvis det ikke avsluttes. Vilkår og personvernregler gjelder."],
            "da": ["Abonner", "Gendan køb", "Administrer abonnement", "Abonnementet er endnu ikke tilgængeligt.", "Butikshandlingen mislykkedes.", "Købet afventer.", "Intet aktivt abonnement fundet.", "Test-Premium", "pr. måned", "Offlinearbejde, ingen annoncer og udveksling af færdige PDF-filer i en fælles Google Drive-mappe.", "Abonnementet fornyes automatisk, medmindre det opsiges. Vilkår og privatlivspolitik gælder."],
            "lv": ["Abonēt", "Atjaunot pirkumus", "Pārvaldīt abonementu", "Abonements vēl nav pieejams.", "Veikala darbība neizdevās.", "Pirkums gaida apstiprinājumu.", "Aktīvs abonements nav atrasts.", "Testa Premium", "mēnesī", "Darbs bez interneta, bez reklāmām un gatavu PDF failu apmaiņa koplietotā Google Drive mapē.", "Abonements tiek automātiski atjaunots, ja tas netiek atcelts. Piemēro noteikumus un privātuma politiku."],
            "fr": ["S’abonner", "Restaurer les achats", "Gérer l’abonnement", "L’abonnement n’est pas encore disponible.", "Échec de l’opération dans la boutique.", "Achat en attente.", "Aucun abonnement actif trouvé.", "Premium de test", "par mois", "Travail hors ligne, sans publicité et échange de PDF finalisés dans un dossier Google Drive partagé.", "L’abonnement se renouvelle automatiquement sauf résiliation. Les conditions et la politique de confidentialité s’appliquent."],
            "es": ["Suscribirse", "Restaurar compras", "Gestionar suscripción", "La suscripción aún no está disponible.", "Error en la operación de la tienda.", "Compra pendiente.", "No se encontró ninguna suscripción activa.", "Premium de prueba", "al mes", "Trabajo sin conexión, sin anuncios e intercambio de PDF finalizados en una carpeta compartida de Google Drive.", "La suscripción se renueva automáticamente salvo cancelación. Se aplican las condiciones y la política de privacidad."],
            "it": ["Abbonati", "Ripristina acquisti", "Gestisci abbonamento", "L’abbonamento non è ancora disponibile.", "Operazione nello store non riuscita.", "Acquisto in attesa.", "Nessun abbonamento attivo trovato.", "Premium di prova", "al mese", "Lavoro offline, senza pubblicità e scambio di PDF completati in una cartella Google Drive condivisa.", "L’abbonamento si rinnova automaticamente salvo disdetta. Si applicano i termini e l’informativa sulla privacy."],
            "pl": ["Subskrybuj", "Przywróć zakupy", "Zarządzaj subskrypcją", "Subskrypcja nie jest jeszcze dostępna.", "Operacja w sklepie nie powiodła się.", "Zakup oczekuje.", "Nie znaleziono aktywnej subskrypcji.", "Testowy Premium", "miesięcznie", "Praca offline, bez reklam i wymiana gotowych plików PDF w udostępnionym folderze Google Drive.", "Subskrypcja odnawia się automatycznie, chyba że zostanie anulowana. Obowiązują warunki i polityka prywatności."],
            "nl": ["Abonneren", "Aankopen herstellen", "Abonnement beheren", "Het abonnement is nog niet beschikbaar.", "Winkelbewerking mislukt.", "Aankoop in behandeling.", "Geen actief abonnement gevonden.", "Test-Premium", "per maand", "Offline werken, geen advertenties en uitwisseling van voltooide PDF-bestanden in een gedeelde Google Drive-map.", "Het abonnement wordt automatisch verlengd tenzij u opzegt. De voorwaarden en het privacybeleid zijn van toepassing."],
            "pt": ["Subscrever", "Restaurar compras", "Gerir subscrição", "A subscrição ainda não está disponível.", "Falha na operação da loja.", "Compra pendente.", "Não foi encontrada uma subscrição ativa.", "Premium de teste", "por mês", "Trabalho offline, sem anúncios e troca de PDF concluídos numa pasta Google Drive partilhada.", "A subscrição renova-se automaticamente salvo cancelamento. Aplicam-se os termos e a política de privacidade."],
            "cs": ["Předplatit", "Obnovit nákupy", "Spravovat předplatné", "Předplatné zatím není dostupné.", "Operace v obchodě se nezdařila.", "Čeká se na dokončení nákupu.", "Nebylo nalezeno aktivní předplatné.", "Testovací Premium", "za měsíc", "Práce offline, bez reklam a výměna hotových PDF ve sdílené složce Google Drive.", "Předplatné se automaticky obnovuje, pokud není zrušeno. Platí podmínky a zásady ochrany osobních údajů."],
            "sk": ["Predplatiť", "Obnoviť nákupy", "Spravovať predplatné", "Predplatné zatiaľ nie je dostupné.", "Operácia v obchode zlyhala.", "Čaká sa na dokončenie nákupu.", "Nenašlo sa aktívne predplatné.", "Testovacie Premium", "za mesiac", "Práca offline, bez reklám a výmena hotových PDF v zdieľanom priečinku Google Drive.", "Predplatné sa automaticky obnovuje, ak nie je zrušené. Platia podmienky a zásady ochrany osobných údajov."],
            "hu": ["Előfizetés", "Vásárlások visszaállítása", "Előfizetés kezelése", "Az előfizetés még nem érhető el.", "Az áruházi művelet sikertelen.", "A vásárlás függőben van.", "Nem található aktív előfizetés.", "Teszt Premium", "havonta", "Offline munka, reklámok nélkül és kész PDF-fájlok megosztása közös Google Drive-mappában.", "Az előfizetés lemondás hiányában automatikusan megújul. A feltételek és az adatvédelmi szabályzat érvényesek."],
            "ro": ["Abonează-te", "Restaurează achizițiile", "Gestionează abonamentul", "Abonamentul nu este încă disponibil.", "Operațiunea în magazin a eșuat.", "Achiziție în așteptare.", "Nu a fost găsit niciun abonament activ.", "Premium de test", "pe lună", "Lucru offline, fără reclame și schimb de fișiere PDF finalizate într-un dosar Google Drive partajat.", "Abonamentul se reînnoiește automat dacă nu este anulat. Se aplică termenii și politica de confidențialitate."],
            "bg": ["Абонирай се", "Възстанови покупките", "Управлявай абонамента", "Абонаментът все още не е достъпен.", "Операцията в магазина е неуспешна.", "Покупката е в изчакване.", "Няма активен абонамент.", "Тестов Premium", "на месец", "Работа офлайн, без реклами и обмен на готови PDF файлове в споделена папка в Google Drive.", "Абонаментът се подновява автоматично, освен ако не бъде отменен. Прилагат се условията и политиката за поверителност."],
            "hr": ["Pretplati se", "Obnovi kupnje", "Upravljaj pretplatom", "Pretplata još nije dostupna.", "Radnja u trgovini nije uspjela.", "Kupnja na čekanju.", "Nije pronađena aktivna pretplata.", "Testni Premium", "mjesečno", "Rad izvan mreže, bez oglasa i razmjena dovršenih PDF datoteka u dijeljenoj mapi Google Drivea.", "Pretplata se automatski obnavlja ako se ne otkaže. Primjenjuju se uvjeti i pravila privatnosti."],
            "sl": ["Naroči se", "Obnovi nakupe", "Upravljaj naročnino", "Naročnina še ni na voljo.", "Dejanje v trgovini ni uspelo.", "Nakup v teku.", "Aktivna naročnina ni bila najdena.", "Preizkusni Premium", "na mesec", "Delo brez povezave, brez oglasov in izmenjava dokončanih PDF datotek v skupni mapi Google Drive.", "Naročnina se samodejno podaljšuje, če je ne prekličete. Veljajo pogoji in pravilnik o zasebnosti."],
            "el": ["Εγγραφή", "Επαναφορά αγορών", "Διαχείριση συνδρομής", "Η συνδρομή δεν είναι ακόμη διαθέσιμη.", "Η λειτουργία του καταστήματος απέτυχε.", "Αγορά σε εκκρεμότητα.", "Δεν βρέθηκε ενεργή συνδρομή.", "Δοκιμαστικό Premium", "ανά μήνα", "Εργασία εκτός σύνδεσης, χωρίς διαφημίσεις και ανταλλαγή ολοκληρωμένων PDF σε κοινόχρηστο φάκελο Google Drive.", "Η συνδρομή ανανεώνεται αυτόματα εκτός αν ακυρωθεί. Ισχύουν οι όροι και η πολιτική απορρήτου."],
            "uk": ["Оформити підписку", "Відновити покупки", "Керувати підпискою", "Підписка ще недоступна.", "Помилка операції в магазині.", "Покупка очікує підтвердження.", "Активної підписки не знайдено.", "Тестовий Premium", "на місяць", "Робота без інтернету, без реклами та обмін готовими PDF у спільній папці Google Drive.", "Підписка поновлюється автоматично, якщо її не скасувати. Діють умови та політика конфіденційності."],
            "de": ["Abonnieren", "Käufe wiederherstellen", "Abonnement verwalten", "Das Abonnement ist noch nicht verfügbar.", "Store-Vorgang fehlgeschlagen.", "Kauf ausstehend.", "Kein aktives Abonnement gefunden.", "Test-Premium", "pro Monat", "Offline arbeiten, keine Werbung und Austausch fertiger PDF-Dateien in einem freigegebenen Google Drive-Ordner.", "Das Abonnement verlängert sich automatisch, sofern es nicht gekündigt wird. Es gelten die Nutzungsbedingungen und die Datenschutzerklärung."],
            "lt": ["Prenumeruoti", "Atkurti pirkinius", "Tvarkyti prenumeratą", "Prenumerata dar nepasiekiama.", "Parduotuvės veiksmas nepavyko.", "Pirkinys laukia patvirtinimo.", "Aktyvi prenumerata nerasta.", "Bandomasis Premium", "per mėnesį", "Darbas neprisijungus, be reklamų ir parengtų PDF failų mainai bendrame Google Drive aplanke.", "Prenumerata automatiškai atnaujinama, jei neatšaukiama. Taikomos sąlygos ir privatumo politika."]
        ]
        return (table[language] ?? table["en"]!)[key.rawValue]
    }
}

struct SitePremiumView: View {
    @EnvironmentObject private var premium: SitePremium
    @State private var trialEligible = false
    var body: some View {
        Form {
            Section {
                Label(premium.hasPremium ? "Premium" : "Free", systemImage: premium.hasPremium ? "crown.fill" : "crown")
                    .foregroundStyle(premium.hasPremium ? Color.orange : Color.secondary)
                if let product = premium.product {
                    Text(product.displayPrice + " / " + SitePremiumWords.text(.monthly)).font(.headline)
                    Text(product.description)
                    if premium.canPurchase, !premium.entitled, trialEligible,
                       let offer = product.subscription?.introductoryOffer,
                       offer.paymentMode == .freeTrial, offer.periodCount == 1,
                       (offer.period.unit == .day && offer.period.value == 7) ||
                       (offer.period.unit == .week && offer.period.value == 1) {
                        Text(verbatim: SitePremiumWords.weeklyTrialText())
                    }
                    Text(SitePremiumWords.text(.legal)).font(.caption)
                    Button(SitePremiumWords.text(.subscribe)) {
                        Task { await premium.purchase() }
                    }.disabled(!premium.canPurchase || premium.entitled || premium.busy)
                }
                Button(SitePremiumWords.text(.restore)) {
                    Task { await premium.restore() }
                }.disabled(premium.busy)
                Link(SitePremiumWords.text(.manage), destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
                if !premium.message.isEmpty { Text(premium.message).font(.caption) }
                if premium.busy { ProgressView() }
            }
#if DEBUG
            Section {
                Toggle(SitePremiumWords.text(.test), isOn: $premium.testPremium)
            }
#endif
        }
        .navigationTitle(Text(verbatim: "Premium"))
        .task {
            await premium.loadProduct()
            trialEligible = false
            if let subscription = premium.product?.subscription { trialEligible = await subscription.isEligibleForIntroOffer }
        }
    }
}
