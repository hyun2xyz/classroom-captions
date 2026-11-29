import Foundation

enum CaptionInterface {
    private static let languageKey = "caption.interfaceLanguage"
    static let choices: [CaptionLanguage] = [.korean, .english, .japanese]
    private static let bundles = Dictionary(uniqueKeysWithValues: choices.compactMap { language in
        Bundle.main.path(forResource: language.rawValue, ofType: "lproj")
            .flatMap(Bundle.init(path:)).map { (language, $0) }
    })

    static var selectedLanguage: CaptionLanguage? {
        UserDefaults.standard.string(forKey: languageKey).flatMap(CaptionLanguage.init(rawValue:))
    }

    static var language: CaptionLanguage { selectedLanguage ?? .korean }

    static func select(_ language: CaptionLanguage) {
        UserDefaults.standard.set(language.rawValue, forKey: languageKey)
    }

    static func string(_ key: String) -> String {
        bundles[language]?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
}

func tr(_ key: String, _ values: CVarArg...) -> String {
    let message = CaptionInterface.string(key)
    return values.isEmpty ? message : String(format: message, locale: Locale(identifier: CaptionInterface.language.rawValue),
                                             arguments: values)
}
