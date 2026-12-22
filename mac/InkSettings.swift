import Foundation

enum InkSettings {
    // Editor order: width, stroke/number/highlighter transparency, pencil smoothing.
    static let initial = [2, 0, 0, 46, 50]

    static func load(from store: UserDefaults) -> [Int] {
        var values = initial
        // Keep the four legacy values readable by previous RustScreenshot builds.
        if let ink = store.array(forKey: "ink") as? [Int], ink.count == 4 {
            for (i, value) in ink.enumerated() where (i == 0 ? 1...32 : 0...100).contains(value) {
                values[i] = value
            }
        }
        if let level = store.object(forKey: "pencilSmoothing") as? Int, (0...100).contains(level) {
            values[4] = level
        }
        return values
    }

    static func save(_ values: [Int], to store: UserDefaults) {
        let ink = Array(values.prefix(4))
        if store.array(forKey: "ink") as? [Int] != ink { store.set(ink, forKey: "ink") }
        if store.object(forKey: "pencilSmoothing") as? Int != values[4] {
            store.set(values[4], forKey: "pencilSmoothing")
        }
    }
}
