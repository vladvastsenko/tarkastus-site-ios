import Foundation

enum SitePDFField: String, Codable, CaseIterable {
    case firstName, lastName, role, company, businessID, phone, email, address, uiLanguage, header, footer, logo, signature
    func label(_ language: String, text: (Int) -> String) -> String {
        switch self {
        case .firstName: return text(322)
        case .lastName: return text(323)
        case .role: return text(334)
        case .phone: return language == "fi" ? "Puhelin" : language == "ru" ? "Телефон" : "Phone"
        case .email: return text(358)
        case .company: return language == "fi" ? "Yritys" : language == "ru" ? "Компания" : "Company"
        case .businessID: return language == "fi" ? "Y-tunnus" : language == "ru" ? "Регистрационный код" : "Business ID"
        case .address: return language == "fi" ? "Virallinen osoite" : language == "ru" ? "Юридический адрес" : "Legal address"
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
