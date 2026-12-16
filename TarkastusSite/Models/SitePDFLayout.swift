import Foundation

enum SitePDFField: String, Codable, CaseIterable {
    case firstName, lastName, role, company, businessID, phone, email, address, uiLanguage, header, footer, logo, signature
    func label(_ language: String, text: (Int) -> String) -> String {
        switch self {
        case .firstName: return text(322)
        case .lastName: return text(323)
        case .role: return text(334)
        case .phone: return SitePDFWords.text(0,language)
        case .email: return text(358)
        case .company: return SitePDFWords.text(1,language)
        case .businessID: return SitePDFWords.text(2,language)
        case .address: return SitePDFWords.text(3,language)
        case .uiLanguage: return text(22)
        case .header: return text(337)
        case .footer: return text(338)
        case .logo: return text(336)
        case .signature: return text(335)
        }
    }
}
enum SitePDFPages: String, Codable, CaseIterable {
    case all, first, last
    func visible(_ page: Int, _ total: Int) -> Bool { self == .all || (self == .first && page == 1) || (self == .last && page == total) }
}
struct SitePDFPlacement: Codable, Equatable {
    var enabled = false
    var right = false
    var bottom = false
    var pages: SitePDFPages = .all
}
struct SitePDFLayout: Codable, Equatable {
    var placements: [SitePDFField: SitePDFPlacement] = [:]
    var header = ""
    var footer = ""
    var logo: [SitePhoto]? = nil
    var signature: SitePhoto? = nil
    static let photoCounts = [1, 2, 4, 6, 9, 12]
    static func grid(_ count: Int) -> (columns: Int, rows: Int) {
        switch count {
        case 1: return (1, 1)
        case 2: return (1, 2)
        case 6: return (2, 3)
        case 9: return (3, 3)
        case 12: return (3, 4)
        default: return (2, 2)
        }
    }
    var photoCount = 4
    var photoQuality = 85
    var pageNumbers = true
    func placement(_ field: SitePDFField) -> SitePDFPlacement {
        placements[field] ?? SitePDFPlacement(right: field == .logo || field == .signature, bottom: field == .footer || field == .signature, pages: field == .signature ? .last : .all)
    }
    var valid: Bool {
        header.count <= 1000 && footer.count <= 1000 && Self.photoCounts.contains(photoCount) && [50,70,85,100].contains(photoQuality) &&
        SitePhoto.validList(logo) && (logo?.count ?? 0) <= 1 && (signature?.valid ?? true)
    }
}

enum SitePDFWords {
    static let rows:[String:[String]] = [
"en": ["Phone","Company","Business ID","Legal address","Meeting minutes","Agenda","Decisions"],
"fi": ["Puhelin","Yritys","Y-tunnus","Virallinen osoite","Kokouspöytäkirjat","Asialista","Päätökset"],
"ru": ["Телефон","Компания","Регистрационный код","Юридический адрес","Протоколы совещаний","Повестка","Решения"],
"sv": ["Telefon","Företag","Organisationsnummer","Juridisk adress","Mötesprotokoll","Dagordning","Beslut"],
"nb": ["Telefon","Firma","Organisasjonsnummer","Forretningsadresse","Møtereferater","Dagsorden","Beslutninger"],
"da": ["Telefon","Virksomhed","CVR-nummer","Registreret adresse","Mødereferater","Dagsorden","Beslutninger"],
"et": ["Telefon","Ettevõte","Registrikood","Juriidiline aadress","Koosolekuprotokollid","Päevakord","Otsused"],
"lv": ["Tālrunis","Uzņēmums","Reģistrācijas numurs","Juridiskā adrese","Sanāksmju protokoli","Darba kārtība","Lēmumi"],
"lt": ["Telefonas","Įmonė","Įmonės kodas","Juridinis adresas","Susirinkimų protokolai","Darbotvarkė","Sprendimai"],
"de": ["Telefon","Unternehmen","Registernummer","Geschäftsanschrift","Besprechungsprotokolle","Tagesordnung","Beschlüsse"],
"fr": ["Téléphone","Entreprise","Numéro d’immatriculation","Adresse légale","Comptes rendus de réunion","Ordre du jour","Décisions"],
"es": ["Teléfono","Empresa","Número de registro","Domicilio social","Actas de reuniones","Orden del día","Decisiones"],
"it": ["Telefono","Azienda","Numero di registrazione","Sede legale","Verbali delle riunioni","Ordine del giorno","Decisioni"],
"pl": ["Telefon","Firma","Numer rejestrowy","Adres siedziby","Protokoły spotkań","Porządek obrad","Decyzje"],
"nl": ["Telefoon","Bedrijf","Registratienummer","Statutaire adres","Vergaderverslagen","Agenda","Besluiten"],
"pt": ["Telefone","Empresa","Número de registo","Sede legal","Atas de reuniões","Ordem de trabalhos","Decisões"],
"cs": ["Telefon","Společnost","Identifikační číslo","Sídlo společnosti","Zápisy z jednání","Program jednání","Rozhodnutí"],
"sk": ["Telefón","Spoločnosť","Identifikačné číslo","Sídlo spoločnosti","Zápisnice zo stretnutí","Program rokovania","Rozhodnutia"],
"hu": ["Telefon","Vállalat","Cégjegyzékszám","Székhely","Értekezleti jegyzőkönyvek","Napirend","Döntések"],
"ro": ["Telefon","Companie","Număr de înregistrare","Sediu social","Procese-verbale ale ședințelor","Ordinea de zi","Decizii"],
"bg": ["Телефон","Фирма","Регистрационен номер","Юридически адрес","Протоколи от срещи","Дневен ред","Решения"],
"hr": ["Telefon","Tvrtka","Registracijski broj","Sjedište tvrtke","Zapisnici sastanaka","Dnevni red","Odluke"],
"sl": ["Telefon","Podjetje","Registrska številka","Sedež podjetja","Zapisniki sestankov","Dnevni red","Sklepi"],
"el": ["Τηλέφωνο","Εταιρεία","Αριθμός μητρώου","Νομική έδρα","Πρακτικά συναντήσεων","Ημερήσια διάταξη","Αποφάσεις"],
"uk": ["Телефон","Компанія","Реєстраційний код","Юридична адреса","Протоколи нарад","Порядок денний","Рішення"],
"is": ["Sími","Fyrirtæki","Skráningarnúmer","Lögheimili fyrirtækis","Fundargerðir","Dagskrá","Ákvarðanir"]
    ]
    static func text(_ i:Int,_ l:String)->String { (rows[l] ?? rows["en"]!)[i] }
}
