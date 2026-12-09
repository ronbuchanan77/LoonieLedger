# LoonieTracker

A local, offline Mac app that reads Scotiabank PDF Statements and shows where your money goes. Requirements are in [`LoonieLedger.md`](LoonieLedger.md), the domain language is in [`CONTEXT.md`](CONTEXT.md), and decisions are in [`docs/adr/`](docs/adr/).

## Layout

| Path | What it is |
| --- | --- |
| `Packages/StatementReader` | Pure Swift. Positioned words → a read Statement (`ReadStatement`) or a `CouldNotBeRead` reason. Each Statement layout lives in its own folder under `Sources/StatementReader/Layouts/`. |
| `Packages/PDFTextExtraction` | Thin PDFKit adapter: a PDF → `PositionedWord`s per page. Knows nothing about Scotiabank. |
| `Packages/LoonieCore` | The `LoonieTracker` facade over a GRDB SQLite database. Features live in `LoonieTracker+<Feature>.swift` files; each migration is its own file under `Database/Migrations/`, appended to `Migrations.all`. |
| `Packages/FixtureRecorder` | Dev only, not in the app. `record-fixture` turns a Statement PDF into anonymised positioned-word JSON for the Reader's tests. |
| `App/` | The macOS 14+ SwiftUI app. Screens only call the Core. New files in `App/LoonieTracker/` are picked up automatically (synchronized folder), so the Xcode project rarely needs editing. |
| `scripts/` | `test.sh` runs every package's tests; `run.sh` builds and opens the app; `make-sample-statement.swift` regenerates the smoke-test PDF. |

The database lives in `~/Library/Application Support/LoonieTracker/LoonieTracker.sqlite`. Money is stored as integer CAD cents. The app makes no network calls.

## Build and test

Needs Xcode 16 or later (Swift 6). The first build fetches GRDB from GitHub.

```sh
# Every package's tests (Reader, Core and the PDF smoke test):
scripts/test.sh

# One package, or one suite:
swift test --package-path Packages/StatementReader
swift test --package-path Packages/LoonieCore --filter SmokeTests

# The app:
xcodebuild -project App/LoonieTracker.xcodeproj -scheme LoonieTracker build
```

To build and open the app in one step, run `scripts/run.sh`. It builds into `build/` (git-ignored), quits a copy that is already running, and opens the new one.

Or open `App/LoonieTracker.xcodeproj` in Xcode and run (⌘R). Drop Scotiabank PDF Statements onto the window, or use File › Import Statements (⌘I), to import them; the Statements screen shows which months are loaded.

To regenerate the sample Statement used by the smoke test:

```sh
swift scripts/make-sample-statement.swift
```

## Recording a Reader fixture from a real Statement

```sh
swift run --package-path Packages/FixtureRecorder record-fixture statement.pdf \
    --redact "JANE Q DOE" --redact "123 MAPLE ST" \
    > Packages/StatementReader/Tests/StatementReaderTests/Recorded/<name>.json
```

Word positions are kept. Every word of each `--redact` phrase (names, address lines) becomes Xs, and every digit becomes 0 except in amounts, day numbers and years, so account, card and reference numbers are gone. Read the JSON before committing it, then load it in a test with `RecordedFixture.words("<name>")`.
