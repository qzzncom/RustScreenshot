import Foundation

extension Notification.Name {
    static let appLanguageChanged = Notification.Name("local.JiePingPro.Next.languageChanged")
}

enum AppLanguage {
    private static let preference = "displayLanguage"
    static var selection: Int {
        let value = UserDefaults.standard.integer(forKey: preference)
        return (0...3).contains(value) ? value : 0
    }
    // 0 Simplified Chinese, 1 Traditional Chinese, 2 English.
    static func resolve(_ preference: Int, preferred: [String]) -> Int {
        if (1...3).contains(preference) { return preference - 1 }
        let code = (preferred.first ?? "en").lowercased().replacingOccurrences(of: "_", with: "-")
        let parts = code.split(separator: "-")
        guard parts.first == "zh" || parts.first == "yue" else { return 2 }
        if parts.contains("hans") { return 0 }
        return parts.contains(where: { ["hant", "hk", "mo", "tw", "yue"].contains($0) }) ? 1 : 0
    }
    static var current: Int { resolve(selection, preferred: Locale.preferredLanguages) }
    static var names: [String] { [L("跟随系统"), "简体中文", "繁體中文", "English"] }
    static func select(_ index: Int) {
        guard (0...3).contains(index), selection != index else { return }
        let defaults = UserDefaults.standard
        if index == 0 { defaults.removeObject(forKey: preference) } else { defaults.set(index, forKey: preference) }
        NotificationCenter.default.post(name: .appLanguageChanged, object: nil)
    }
    static let table: [String: [String]] = {
        #if TESTING
            let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(
                "mac/i18n")
        #else
            guard let folder = Bundle.main.resourceURL?.appendingPathComponent("i18n") else { return [:] }
        #endif
        var map = [String: [String]]()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                let keys = try? JSONDecoder().decode([String: [String]].self, from: data)
            else { continue }
            for (key, pair) in keys where pair.count == 2 { map[key] = pair }
        }
        return map
    }()
    static func text(_ key: String, language: Int, arguments: [String]) -> String {
        let format = (1...2).contains(language) ? (table[key]?[language - 1] ?? key) : key
        if arguments.isEmpty { return format }
        let segments = format.components(separatedBy: "%@")
        var text = segments[0]
        for (index, part) in segments.dropFirst().enumerated() {
            if index < arguments.count { text += arguments[index] }
            text += part
        }
        return text
    }
}

func L(_ key: String, _ arguments: String...) -> String {
    AppLanguage.text(key, language: AppLanguage.current, arguments: arguments)
}
