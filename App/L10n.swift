import Foundation

/// アプリ側（ネイティブ）の文言を、Web の言語設定（日本語 / English）に合わせて出し分ける。
/// Web から設定の一覧が届くたびに言語を受け取って覚える。届くまでは端末の言語で決める
enum L10n {
    private static let key = "nativeLang"

    static var lang: String = UserDefaults.standard.string(forKey: key)
        ?? (Locale.preferredLanguages.first?.hasPrefix("ja") == true ? "ja" : "en") {
        didSet { UserDefaults.standard.set(lang, forKey: key) }
    }

    static var isJa: Bool { lang == "ja" }

    static func t(_ ja: String, _ en: String) -> String { isJa ? ja : en }
}
