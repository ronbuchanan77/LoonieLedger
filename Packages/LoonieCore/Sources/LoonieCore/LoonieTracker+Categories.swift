import GRDB

extension LoonieTracker {
    /// Every Category, in display order.
    public func categories() throws -> [Category] {
        try database.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM categories ORDER BY sort_order, name").map(Category.init(row:))
        }
    }
}

extension Category {
    init(row: Row) {
        self.init(
            id: row["id"],
            name: row["name"],
            colorHex: row["color_hex"],
            iconName: row["icon_name"],
            isTransfer: row["is_transfer"],
            isDeletable: row["is_deletable"]
        )
    }
}
