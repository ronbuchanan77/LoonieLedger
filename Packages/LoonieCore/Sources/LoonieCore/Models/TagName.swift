import Foundation

/// Tag names are kept in one form: lowercase words joined by hyphens, with no
/// leading `#` (`#Vacation 2026` → `vacation-2026`).
enum TagName {
    static func cleaned(_ name: String) -> String {
        name.lowercased()
            .split { !($0.isLetter || $0.isNumber) }
            .joined(separator: "-")
    }

    /// Cleans each name, dropping empty ones and repeats (first kept).
    static func cleaned(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.map(cleaned).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
