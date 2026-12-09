import CryptoKit
import Foundation

/// Identifies one transaction across Statements, so an overlapping Statement
/// adds only transactions not already stored.
///
/// SHA-256 of the Account, date, signed amount, normalized raw description and
/// that day's occurrence index: the first identical purchase on a day is 0,
/// the second 1, and so on, counted within one Statement. Two $3.50 coffees on
/// the same day are therefore two transactions, and a second Statement that
/// also shows both adds neither.
struct TransactionFingerprint {
    /// The values that make two transactions "the same" before counting occurrences.
    struct Key: Hashable {
        var accountID: String
        var dateISO: String
        var amountCents: Int
        var normalizedDescription: String

        init(accountID: String, dateISO: String, amountCents: Int, rawDescription: String) {
            self.accountID = accountID
            self.dateISO = dateISO
            self.amountCents = amountCents
            self.normalizedDescription = TransactionFingerprint.normalize(rawDescription)
        }
    }

    /// Hands out fingerprints for one Statement's transactions in printed order.
    struct Counter {
        private var occurrences: [Key: Int] = [:]

        mutating func next(_ key: Key) -> String {
            let index = occurrences[key, default: 0]
            occurrences[key] = index + 1
            return TransactionFingerprint.hash(key, occurrenceIndex: index)
        }
    }

    /// Upper-cased with runs of whitespace collapsed, so spacing and case
    /// differences between Statements don't make a transaction look new.
    static func normalize(_ rawDescription: String) -> String {
        rawDescription.uppercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func hash(_ key: Key, occurrenceIndex: Int) -> String {
        let fields = [key.accountID, key.dateISO, String(key.amountCents), key.normalizedDescription, String(occurrenceIndex)]
        let digest = SHA256.hash(data: Data(fields.joined(separator: "\u{1F}").utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
