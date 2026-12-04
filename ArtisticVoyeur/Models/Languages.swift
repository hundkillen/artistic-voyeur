import Foundation

/// Languages offered for writing and translating. "Other…" lets people type any language.
enum Languages {
    static let common = [
        "Svenska", "English", "Norsk", "Dansk", "Suomi", "Deutsch", "Français", "Español",
        "Italiano", "Português", "Polski", "Nederlands", "日本語", "한국어", "中文",
    ]

    /// English names help the model understand native names unambiguously.
    static func promptName(_ language: String) -> String {
        let english: [String: String] = [
            "Svenska": "Swedish", "Norsk": "Norwegian", "Dansk": "Danish", "Suomi": "Finnish", "Deutsch": "German",
            "Français": "French", "Español": "Spanish", "Italiano": "Italian", "Português": "Portuguese",
            "Polski": "Polish", "Nederlands": "Dutch", "日本語": "Japanese", "한국어": "Korean", "中文": "Chinese",
        ]
        if let name = english[language] { return "\(name) (\(language))" }
        return language
    }

    static func isEnglish(_ language: String) -> Bool {
        let l = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return l.isEmpty || l == "english" || l == "engelska"
    }
}
