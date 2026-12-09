import LoonieCore
import SwiftUI

/// A Category's icon and name in its colour, with why the transaction has it
/// as a tooltip.
struct CategoryLabel: View {
    let category: LoonieCore.Category
    let source: CategorySource

    var body: some View {
        Label {
            Text(category.name)
                .foregroundStyle(category.id == LoonieCore.Category.uncategorizedID ? .secondary : .primary)
        } icon: {
            Image(systemName: category.iconName)
                .foregroundStyle(Color(hex: category.colorHex))
        }
        .help(explanation)
    }

    private var explanation: String {
        switch source {
        case .rule(let rule): "From Rule \"\(rule.name)\""
        case .setByHand: "You set this"
        case .noRule: "No Rule matches"
        }
    }
}

extension Color {
    /// `#RRGGBB`; grey if it can't be read.
    init(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else {
            self = .gray
            return
        }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
