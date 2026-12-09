import StatementReader

extension LoonieTracker {
    /// One Account's transactions dated `from` through `to` (both included),
    /// newest first: the list to tick a work trip's charges from. Already
    /// Excluded ones are listed with their `exclusion`.
    public func transactions(inAccount accountID: String, from: CalendarDate, to: CalendarDate) throws -> [TransactionListItem] {
        try transactions(matching: TransactionFilter(accountID: accountID))
            .filter { $0.date >= from && $0.date <= to }
    }

    /// Excludes the ticked transactions together as Work expense with the
    /// trip name as the note. Ones already Excluded, by hand or by a Rule,
    /// are left as they were. All or nothing.
    public func markWorkTrip(named name: String, transactions ids: [String]) throws {
        let alreadyExcluded = Set(try ids.compactMap { id in
            try transaction(id: id).flatMap { $0.exclusion == nil ? nil : id }
        })
        try exclude(transactions: ids.filter { !alreadyExcluded.contains($0) }, reason: .workExpense, note: name)
    }
}
