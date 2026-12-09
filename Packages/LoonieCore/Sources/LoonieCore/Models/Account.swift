import StatementReader

/// One Scotiabank Account the user has imported Statements for.
public struct Account: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var kind: AccountKind
    public var lastFour: String

    public init(id: String, name: String, kind: AccountKind, lastFour: String) {
        self.id = id
        self.name = name
        self.kind = kind
        self.lastFour = lastFour
    }
}
