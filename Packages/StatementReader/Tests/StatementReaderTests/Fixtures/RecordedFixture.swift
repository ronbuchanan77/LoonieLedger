import Foundation
import StatementReader

/// Positioned words recorded from a real PDF by `record-fixture`
/// (Packages/FixtureRecorder), stored as JSON under `Recorded/`.
enum RecordedFixture {
    static func words(_ name: String) throws -> [PositionedWord] {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Recorded") else {
            throw MissingFixture(name: name)
        }
        return try JSONDecoder().decode([PositionedWord].self, from: Data(contentsOf: url))
    }

    struct MissingFixture: Error { let name: String }
}
