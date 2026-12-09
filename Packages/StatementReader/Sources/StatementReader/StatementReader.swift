/// Reads the positioned words of one Scotiabank PDF into a read Statement.
///
/// The Reader recognises which Statement layout the words are in and hands
/// them to that layout. Each layout lives in its own folder under `Layouts/`;
/// adding one means adding its files and listing it in `layouts`.
public struct StatementReader: Sendable {
    public init() {}

    /// Layouts, tried in order; the first that recognises the text reads it.
    static let layouts: [any StatementLayout.Type] = [
        ChequingLayout.self,
        CreditCardLayout.self,
    ]

    /// - Throws: `CouldNotBeRead` with the reason the words aren't a readable
    ///   Scotiabank Statement.
    public func read(_ words: [PositionedWord]) throws(CouldNotBeRead) -> ReadStatement {
        let text = StatementText(words)
        guard !text.lines.isEmpty else { throw .noText }
        guard text.mentionsScotiabank else { throw .notAScotiabankStatement }
        guard let layout = Self.layouts.first(where: { $0.recognises(text) }) else {
            throw .unrecognisedLayout
        }
        return try layout.read(text)
    }
}

/// One kind of Scotiabank Statement (chequing, Visa, …).
protocol StatementLayout: Sendable {
    /// Whether the text is laid out the way this layout expects.
    static func recognises(_ text: StatementText) -> Bool
    static func read(_ text: StatementText) throws(CouldNotBeRead) -> ReadStatement
}
