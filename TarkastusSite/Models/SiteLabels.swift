import Foundation
enum SiteLabels {
    static let languages = ["en","fi","sv","nb","da","et","lv","lt","ru","fr","es","it","de","pl","pt","cs","ro","hu","el","sk","bg","hr","sl","uk","is","nl"]
    static let flags = ["🇬🇧","🇫🇮","🇸🇪","🇳🇴","🇩🇰","🇪🇪","🇱🇻","🇱🇹","🇷🇺","🇫🇷","🇪🇸","🇮🇹","🇩🇪","🇵🇱","🇵🇹","🇨🇿","🇷🇴","🇭🇺","🇬🇷","🇸🇰","🇧🇬","🇭🇷","🇸🇮","🇺🇦","🇮🇸","🇳🇱"]
    static let rows: [String: [String]] = {
        guard let url = Bundle.main.url(forResource: "site-labels", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let values = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
        return values
    }()
    static func text(_ key: Int, _ language: String) -> String {
        if let row = rows[language] ?? rows["en"], row.indices.contains(key) { return row[key] }
        return "—"
    }
    static func languageName(_ language: String) -> String {
        let i = languages.firstIndex(of: language) ?? 0
        return flags[i] + "  " + text(0, language)
    }
}
