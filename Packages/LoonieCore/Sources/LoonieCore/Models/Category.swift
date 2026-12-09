/// The single group a transaction's Spend belongs to. Every transaction has
/// exactly one.
public struct Category: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    /// `#RRGGBB`.
    public var colorHex: String
    /// An SF Symbol name.
    public var iconName: String
    /// Money between the user's own Accounts: never counted as Spend.
    public var isTransfer: Bool
    /// False only for Uncategorized.
    public var isDeletable: Bool

    public init(id: String, name: String, colorHex: String, iconName: String, isTransfer: Bool, isDeletable: Bool) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.iconName = iconName
        self.isTransfer = isTransfer
        self.isDeletable = isDeletable
    }

    /// The Category a transaction gets when no Rule sets one. It can't be deleted.
    public static let uncategorizedID = "uncategorized"
    /// Money moving between the user's own Accounts; never Spend.
    public static let transferID = "transfer"
}
