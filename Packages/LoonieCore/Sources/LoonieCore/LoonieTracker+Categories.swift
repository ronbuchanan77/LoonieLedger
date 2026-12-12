import Foundation
import GRDB

/// Why a Category change couldn't be made. Nothing is changed when one is thrown.
public enum CategoryError: Error, Hashable, Sendable {
    /// The name is empty once spaces are trimmed.
    case blankName
}

extension CategoryError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .blankName: "A Category needs a name."
        }
    }
}

extension LoonieTracker {
    /// Every Category, in display order.
    public func categories() throws -> [Category] {
        try database.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM categories ORDER BY sort_order, name").map(Category.init(row:))
        }
    }

    /// Adds a Category the user named, listed after the others but before
    /// Uncategorized and Transfer, with the next colour in turn. A name
    /// already taken (case ignored) gives back that Category instead.
    @discardableResult
    public func createCategory(named name: String) throws -> Category {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw CategoryError.blankName }
        return try database.write { db in
            if let row = try Row.fetchOne(db, sql: "SELECT * FROM categories WHERE name = ? COLLATE NOCASE", arguments: [name]) {
                return Category(row: row)
            }
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM categories") ?? 0
            let position = try Int.fetchOne(db, sql: """
                SELECT MIN(sort_order) FROM categories WHERE id IN (?, ?)
                """, arguments: [Category.uncategorizedID, Category.transferID])
                ?? (try Int.fetchOne(db, sql: "SELECT COALESCE(MAX(sort_order) + 1, 0) FROM categories") ?? 0)
            try db.execute(sql: "UPDATE categories SET sort_order = sort_order + 1 WHERE sort_order >= ?", arguments: [position])
            let category = Category(
                id: UUID().uuidString.lowercased(),
                name: name,
                colorHex: Self.newCategoryColours[count % Self.newCategoryColours.count],
                iconName: "tag",
                isTransfer: false,
                isDeletable: true
            )
            try db.execute(
                sql: """
                    INSERT INTO categories (id, name, color_hex, icon_name, is_transfer, is_deletable, sort_order)
                    VALUES (?, ?, ?, ?, 0, 1, ?)
                    """,
                arguments: [category.id, category.name, category.colorHex, category.iconName, position]
            )
            return category
        }
    }

    /// Colours handed out in turn to Categories the user adds.
    static let newCategoryColours = [
        "#B5651D", "#2E8B57", "#7A4FA3", "#C0392B", "#1B6CA8", "#8C6D1F", "#A8487A", "#3D7D7D",
    ]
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
