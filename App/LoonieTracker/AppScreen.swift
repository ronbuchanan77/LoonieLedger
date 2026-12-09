import SwiftUI

/// The screens in the sidebar. Each screen lives in its own file under
/// `Screens/`; adding one means adding a case here.
enum AppScreen: String, CaseIterable, Identifiable, Hashable {
    case transactions
    case statements

    var id: Self { self }

    var title: String {
        switch self {
        case .transactions: "Transactions"
        case .statements: "Statements"
        }
    }

    var systemImage: String {
        switch self {
        case .transactions: "list.bullet.rectangle"
        case .statements: "doc.on.doc"
        }
    }

    @MainActor @ViewBuilder
    var view: some View {
        switch self {
        case .transactions: TransactionsScreen()
        case .statements: StatementsScreen()
        }
    }
}
