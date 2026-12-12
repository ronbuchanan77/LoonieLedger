import LoonieCore
import SwiftUI

/// Everything Excluded, grouped by month, each with its reason, who Excluded
/// it (you or a named Rule) and Put back.
struct ExcludedScreen: View {
    @Environment(AppModel.self) private var model
    @State private var isMarkingWorkTrip = false

    var body: some View {
        let months = model.excludedMonths()
        VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
            PageHeader(title: "Excluded") {
                Button { isMarkingWorkTrip = true } label: {
                    Label("Mark a work trip…", systemImage: "airplane")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .help("Exclude a trip's charges from one Account as Work expense")
                .disabled(model.accounts.isEmpty)
            }
            if months.isEmpty {
                ContentUnavailableView(
                    "Nothing Excluded",
                    systemImage: "minus.circle",
                    description: Text("Exclude transactions that aren't your own spending, such as work expenses you get paid back for, from Spend or Transactions.")
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .cardBackground()
            } else {
                Text("Transactions that aren't your own spending. They are left out of Spend. Put any back at any time.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                ScrollView {
                    LazyVStack(spacing: Theme.sectionSpacing) {
                        ForEach(months, id: \.month) { month in
                            Card(spacing: 8) {
                                HStack {
                                    Text(month.month.monthAndYear)
                                    Spacer()
                                    Text(month.totalCents.formattedAsCAD).monospacedDigit()
                                }
                                .font(.system(size: 15, weight: .semibold))
                                ForEach(month.transactions) { transaction in
                                    Divider().overlay(Theme.border)
                                    ExcludedRow(transaction: transaction)
                                }
                            }
                        }
                    }
                }
            }
        }
        .pageLayout()
        .navigationTitle("Excluded")
        .sheet(isPresented: $isMarkingWorkTrip) { WorkTripSheet() }
    }
}

private struct ExcludedRow: View {
    @Environment(AppModel.self) private var model
    let transaction: TransactionListItem

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(Color(hex: transaction.category.colorHex)).frame(width: 10, height: 10).padding(.top, 4)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(transaction.merchantName) · \(transaction.date.formatted)").fontWeight(.semibold)
                Text("\(transaction.accountName) ••\(transaction.accountLastFour) · \(transaction.category.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let exclusion = transaction.exclusion { ExclusionLabel(exclusion: exclusion) }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text(transaction.amountCents.formattedAsCAD)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .crossedOut(true)
                if let exclusion = transaction.exclusion {
                    PutBackButton(transactionID: transaction.id, exclusion: exclusion)
                        .buttonStyle(.link)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private extension StatementMonth {
    /// e.g. "February 2026".
    var monthAndYear: String {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: 1))?
            .formatted(.dateTime.month(.wide).year()) ?? iso
    }
}
