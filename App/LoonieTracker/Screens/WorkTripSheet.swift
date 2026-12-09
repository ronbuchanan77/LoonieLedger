import LoonieCore
import SwiftUI

/// Mark a work trip: pick an Account, a From and a To date and a trip name,
/// tick the trip's charges, and Exclude them together as Work expense with
/// the trip name as the note. Ones already Excluded show why and can't be
/// ticked.
struct WorkTripSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var accountID: String?
    @State private var from = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
    @State private var to = Date.now
    @State private var tripName = ""
    @State private var ticked: Set<String> = []

    var body: some View {
        let listed = accountID.map { model.transactions(inAccount: $0, from: from.calendarDate, to: to.calendarDate) } ?? []
        let tickable = Set(listed.filter { $0.exclusion == nil }.map(\.id))
        let toExclude = ticked.intersection(tickable)
        let name = tripName.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Picker("Account", selection: $accountID) {
                    Text("Choose an Account").tag(String?.none)
                    ForEach(model.accounts) { account in
                        Text("\(account.name) ••\(account.lastFour)").tag(Optional(account.id))
                    }
                }
                DatePicker("From", selection: $from, displayedComponents: .date)
                DatePicker("To", selection: $to, in: from..., displayedComponents: .date)
                TextField("Trip name", text: $tripName, prompt: Text("e.g. Calgary trip"))
            }
            .padding(16)
            Divider()
            if accountID == nil {
                ContentUnavailableView("Choose an Account", systemImage: "creditcard",
                                       description: Text("The trip's charges are listed from that Account."))
            } else if listed.isEmpty {
                ContentUnavailableView("No transactions", systemImage: "calendar",
                                       description: Text("This Account has no transactions from \(from.calendarDate.formatted) to \(to.calendarDate.formatted)."))
            } else {
                List(listed) { transaction in
                    TickableTransactionRow(transaction: transaction, isTicked: Binding(
                        get: { ticked.contains(transaction.id) },
                        set: { if $0 { ticked.insert(transaction.id) } else { ticked.remove(transaction.id) } }
                    ))
                }
            }
            Divider()
            HStack {
                Text(toExclude.isEmpty ? "Tick the trip's charges" : "\(toExclude.count) ticked")
                    .foregroundStyle(toExclude.isEmpty ? .secondary : .primary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(toExclude.count > 1 ? "Exclude \(toExclude.count) as Work expense" : "Exclude as Work expense") {
                    model.markWorkTrip(named: name, Array(toExclude))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(toExclude.isEmpty || name.isEmpty)
                .help(name.isEmpty ? "Give the trip a name; it becomes the note" : "")
            }
            .padding(12)
        }
        .frame(minWidth: 560, idealWidth: 640, minHeight: 520, idealHeight: 620)
        .onAppear { if accountID == nil { accountID = model.accounts.first?.id } }
    }
}

private extension Date {
    /// This instant's day on the user's calendar.
    var calendarDate: CalendarDate {
        let parts = Calendar(identifier: .gregorian).dateComponents(in: .current, from: self)
        return CalendarDate(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }
}
