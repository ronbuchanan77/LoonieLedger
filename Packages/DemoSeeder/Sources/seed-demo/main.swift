// Fills a LoonieTracker database with a year of made-up Statements: one
// Scotia Momentum Visa card and one chequing account. Every merchant amount
// and account number is invented. The output is the same on every run.
//
// Usage: swift run --package-path Packages/DemoSeeder seed-demo <database.sqlite> [year]

import Foundation
import LoonieCore
import StatementReader

let arguments = CommandLine.arguments.dropFirst()
guard let path = arguments.first else {
    FileHandle.standardError.write(Data("usage: seed-demo <database.sqlite> [year]\n".utf8))
    exit(2)
}
let year = arguments.dropFirst().first.flatMap(Int.init) ?? Calendar.current.component(.year, from: .now)
let url = URL(fileURLWithPath: path)
for suffix in ["", "-wal", "-shm"] {
    try? FileManager.default.removeItem(atPath: url.path + suffix)
}
let tracker = try LoonieTracker(databaseAt: url)

/// A tiny deterministic random source, so screenshots are reproducible.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
var random = SeededRandom(state: 0x10_0E1E)

func cents(_ low: Double, _ high: Double) -> Int {
    Int((Double.random(in: low...high, using: &random) * 100).rounded())
}

func daysIn(_ month: Int) -> Int {
    let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: 1))!
    return Calendar(identifier: .gregorian).range(of: .day, in: .month, for: date)!.count
}

struct Habit {
    var descriptions: [String]
    var perMonth: ClosedRange<Int>
    var low: Double
    var high: Double
}

/// Day-to-day card spending.
let cardHabits: [Habit] = [
    Habit(descriptions: ["TIM HORTONS #2231 TORONTO ON", "TIM HORTONS #0412 TORONTO ON", "STARBUCKS 04581 TORONTO ON"],
          perMonth: 8...14, low: 2.15, high: 9.80),
    Habit(descriptions: ["LOBLAWS #1032 TORONTO ON", "NO FRILLS #3381 TORONTO ON", "FARM BOY #27 TORONTO ON",
                         "COSTCO WHOLESALE W535 ETOBICOKE ON"],
          perMonth: 5...8, low: 38, high: 212),
    Habit(descriptions: ["UBER EATS TORONTO ON", "SKIPTHEDISHES WINNIPEG MB", "PIZZA PIZZA #118 TORONTO ON",
                         "THE KEG STEAKHOUSE TORONTO ON", "CACTUS CLUB CAFE TORONTO ON"],
          perMonth: 3...6, low: 18, high: 96),
    Habit(descriptions: ["PETRO-CANADA 82113 TORONTO ON", "ESSO CIRCLE K 5521 MISSISSAUGA ON", "PRESTO AUTOLOAD TORONTO ON",
                         "UBER CANADA/UBERTRIP TORONTO ON", "GREEN P PARKING TORONTO ON"],
          perMonth: 4...7, low: 6, high: 78),
    Habit(descriptions: ["SHOPPERS DRUG MART #0841 TORONTO ON", "REXALL PHARMACY #7710 TORONTO ON"],
          perMonth: 1...3, low: 9, high: 64),
    Habit(descriptions: ["AMAZON.CA AMAZON.CA ON", "CANADIAN TIRE #0233 TORONTO ON", "WINNERS #0221 TORONTO ON",
                         "IKEA NORTH YORK ON", "BEST BUY #934 TORONTO ON", "INDIGO #0198 TORONTO ON"],
          perMonth: 2...5, low: 14, high: 240),
]

/// Same amount, same day, every month.
let cardSubscriptions: [(day: Int, description: String, cents: Int)] = [
    (3, "NETFLIX.COM 866-579-7172 ON", 2099),
    (7, "SPOTIFY P1A2B3C4 STOCKHOLM", 1299),
    (12, "APPLE.COM/BILL 866-712-7753 ON", 399),
    (15, "ROGERS WIRELESS 888-764-3771 ON", 8500),
    (21, "GOODLIFE FITNESS TORONTO ON", 5999),
]

func cardStatement(month: Int) -> ReadStatement {
    var transactions: [ReadTransaction] = []
    let days = daysIn(month)
    func add(_ day: Int, _ description: String, _ amount: Int, kind: TransactionKind = .purchase,
             original: OriginalAmount? = nil) {
        transactions.append(ReadTransaction(date: CalendarDate(year: year, month: month, day: min(day, days)),
                                            rawDescription: description, amountCents: amount,
                                            originalAmount: original, kind: kind))
    }
    for habit in cardHabits {
        for _ in 0..<Int.random(in: habit.perMonth, using: &random) {
            add(Int.random(in: 1...days, using: &random), habit.descriptions.randomElement(using: &random)!,
                cents(habit.low, habit.high))
        }
    }
    for subscription in cardSubscriptions { add(subscription.day, subscription.description, subscription.cents) }

    // Seasonal touches so the year has some shape.
    switch month {
    case 3:
        add(14, "AIR CANADA 0142188 WINNIPEG MB", 64218)
        add(18, "MARRIOTT VANCOUVER DT VANCOUVER BC", 48760)
        add(19, "CACTUS CLUB CAFE VANCOUVER BC", 8642)
    case 7:
        let usd = 31240
        add(9, "DELTA HOTELS SEATTLE WA", Int(Double(usd) * 1.37), original: OriginalAmount(cents: usd, currency: "USD"))
        add(10, "PIKE PLACE CHOWDER SEATTLE WA", 4115, original: OriginalAmount(cents: 3004, currency: "USD"))
    case 8:
        add(22, "BEST BUY #934 TORONTO ON", 129999)
        add(29, "BEST BUY #934 TORONTO ON", -12999, kind: .refund)
    case 11, 12:
        add(24, "AMAZON.CA AMAZON.CA ON", cents(80, 180))
        add(27, "INDIGO #0198 TORONTO ON", cents(40, 90))
        add(28, "LCBO #0217 TORONTO ON", cents(45, 110))
    default:
        break
    }
    if month % 4 == 0 { add(Int.random(in: 5...25, using: &random), "AMAZON.CA AMAZON.CA ON", -cents(15, 45), kind: .refund) }

    add(min(26, days), "PAYMENT FROM - *****12*3456", -cents(1800, 2600), kind: .cardPayment)
    add(days, "CASH BACK REWARD", -cents(8, 22), kind: .cashBack)

    return ReadStatement(
        account: ReadAccount(kind: .creditCard, name: "Scotia Momentum Visa Infinite", lastFour: "4821"),
        periodStart: CalendarDate(year: year, month: month, day: 1),
        periodEnd: CalendarDate(year: year, month: month, day: days),
        transactions: transactions.sorted { $0.date < $1.date }
    )
}

func chequingStatement(month: Int) -> ReadStatement {
    let days = daysIn(month)
    func row(_ day: Int, _ description: String, _ amount: Int) -> ReadTransaction {
        ReadTransaction(date: CalendarDate(year: year, month: month, day: min(day, days)),
                        rawDescription: description, amountCents: amount, kind: .purchase)
    }
    var transactions = [
        row(1, "Bill Payment MAPLELEAF PROPERTY MGMT", 215000),
        row(8, "Bill Payment TORONTO HYDRO", cents(68, 142)),
        row(11, "Bill Payment ENBRIDGE GAS", month <= 3 || month >= 11 ? cents(120, 190) : cents(35, 60)),
        row(16, "Bill Payment BELL CANADA INTERNET", 7995),
        row(20, "Insurance SQUARE ONE INSURANCE", 4210),
        row(26, "Credit Card/LOC Pay. SCOTIA MOMENTUM VISA", cents(1800, 2600)),
    ]
    if month % 2 == 0 { transactions.append(row(14, "ABM Withdrawal SCOTIABANK QUEEN ST", 10000)) }
    return ReadStatement(
        account: ReadAccount(kind: .bank, name: "Scotia Ultimate Package", lastFour: "0917"),
        periodStart: CalendarDate(year: year, month: month, day: 1),
        periodEnd: CalendarDate(year: year, month: month, day: days),
        transactions: transactions.sorted { $0.date < $1.date }
    )
}

// A few Rules of the user's own, the kind the app teaches you to make.
for draft in [
    RuleDraft(name: "Rent is Housing", conditions: [.rawDescription(.contains(["MAPLELEAF PROPERTY"]))],
              actions: RuleActions(categoryID: "housing", addTags: ["recurring"], renameMerchantTo: "Rent")),
    RuleDraft(name: "Gym", conditions: [.rawDescription(.contains(["GOODLIFE"]))],
              actions: RuleActions(categoryID: "health", addTags: ["recurring"])),
    RuleDraft(name: "Seattle trip meals", conditions: [.rawDescription(.contains(["PIKE PLACE"]))],
              actions: RuleActions(categoryID: "travel")),
    RuleDraft(name: "Cash withdrawals", conditions: [.rawDescription(.contains(["ABM WITHDRAWAL"]))],
              actions: RuleActions(categoryID: Category.transferID)),
] {
    _ = try tracker.addRule(draft)
}

var added = 0
for month in 1...12 {
    for (statement, name) in [(cardStatement(month: month), "momentum-visa"), (chequingStatement(month: month), "chequing")] {
        let file = StatementFile(name: String(format: "%@-%04d-%02d.pdf", name, year, month),
                                 contentHash: String(format: "demo-%@-%04d-%02d", name, year, month))
        if let statement = try tracker.importStatement(statement, from: file).added {
            added += statement.transactionsAdded
        }
    }
}
// The July Seattle visit was a work trip: left out of Spend.
let seattle = try tracker.transactions().filter { $0.rawDescription.contains("SEATTLE") }.map(\.id)
try tracker.exclude(transactions: seattle, reason: .workExpense, note: "Client visit, Seattle")

print("Seeded \(added) made-up transactions for \(year) into \(url.path)")
