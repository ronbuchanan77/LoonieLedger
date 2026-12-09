import SwiftUI

/// The screens in the sidebar. Each screen lives in its own file under
/// `Screens/`; adding one means adding a case here.
enum AppScreen: String, CaseIterable, Identifiable, Hashable {
    case spend
    case transactions
    case rules
    case statements
    case excluded

    var id: Self { self }

    var title: String {
        switch self {
        case .spend: "Spend"
        case .transactions: "Transactions"
        case .rules: "Rules"
        case .statements: "Statements"
        case .excluded: "Excluded"
        }
    }

    var systemImage: String {
        switch self {
        case .spend: "chart.pie"
        case .transactions: "list.bullet.rectangle"
        case .rules: "list.number"
        case .statements: "doc.on.doc"
        case .excluded: "minus.circle"
        }
    }

    @MainActor @ViewBuilder
    var view: some View {
        switch self {
        case .spend: SpendScreen()
        case .transactions: TransactionsScreen()
        case .rules: RulesScreen()
        case .statements: StatementsScreen()
        case .excluded: ExcludedScreen()
        }
    }
}
