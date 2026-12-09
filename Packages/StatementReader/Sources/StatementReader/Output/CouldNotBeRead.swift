/// Why a PDF could not be read as a Scotiabank Statement.
public enum CouldNotBeRead: Error, Hashable, Sendable {
    /// The PDF has no text layer (empty, or a scan).
    case noText
    /// The text does not come from Scotiabank.
    case notAScotiabankStatement
    /// A Scotiabank document, but not a Statement layout the Reader knows.
    case unrecognisedLayout
    case missingStatementPeriod
    case missingAccountNumber

    /// A sentence to show the user.
    public var message: String {
        switch self {
        case .noText: "The PDF has no readable text."
        case .notAScotiabankStatement: "This doesn't look like a Scotiabank Statement."
        case .unrecognisedLayout: "This Scotiabank document isn't a Statement layout LoonieTracker knows."
        case .missingStatementPeriod: "The statement period couldn't be found."
        case .missingAccountNumber: "The account number couldn't be found."
        }
    }
}
