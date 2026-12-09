import LoonieCore
import SwiftUI

/// Every transaction, newest first.
struct TransactionsScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.transactions.isEmpty {
                ContentUnavailableView(
                    "No transactions yet",
                    systemImage: "tray.and.arrow.down",
                    description: Text("Drop a Scotiabank PDF Statement onto this window to import it.")
                )
            } else {
                Table(model.transactions) {
                    TableColumn("Date") { Text($0.date.formatted).monospacedDigit() }
                        .width(min: 90, ideal: 100, max: 120)
                    TableColumn("Merchant") { item in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.merchantName)
                            Text(item.rawDescription)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    TableColumn("Category") { CategoryLabel(category: $0.category, source: $0.categorySource) }
                        .width(min: 110, ideal: 150)
                    TableColumn("Account") { Text("\($0.accountName) ••\($0.accountLastFour)") }
                        .width(min: 120, ideal: 180)
                    TableColumn("Amount") { item in
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(item.amountCents.formattedAsCAD)
                            if let original = item.originalAmount {
                                Text(original.formatted)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .width(min: 80, ideal: 100, max: 140)
                }
            }
        }
        .navigationTitle("Transactions")
    }
}
