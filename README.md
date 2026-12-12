# LoonieTracker

A local, offline Mac app that reads Scotiabank PDF Statements and shows where your money goes. Requirements are in [`LoonieLedger.md`](LoonieLedger.md), the domain language is in [`CONTEXT.md`](CONTEXT.md), and decisions are in [`docs/adr/`](docs/adr/).

## Download

Get the latest **LoonieTracker.dmg** from [Releases](https://github.com/ronbuchanan77/LoonieTracker/releases/latest), or see the [website](https://ronbuchanan77.github.io/LoonieTracker/). It needs macOS 14 or later and runs on Apple silicon and Intel.

The app isn't notarized, so the first time you open it macOS will refuse: go to System Settings › Privacy & Security and click **Open Anyway**.

## Layout

| Path | What it is |
| --- | --- |
| `Packages/StatementReader` | Pure Swift. Positioned words → a read Statement (`ReadStatement`) or a `CouldNotBeRead` reason. Each Statement layout lives in its own folder under `Sources/StatementReader/Layouts/`. |
| `Packages/PDFTextExtraction` | Thin PDFKit adapter: a PDF → `PositionedWord`s per page. Knows nothing about Scotiabank. |
| `Packages/LoonieCore` | The `LoonieTracker` facade over a GRDB SQLite database. Features live in `LoonieTracker+<Feature>.swift` files; each migration is its own file under `Database/Migrations/`, appended to `Migrations.all`. |
| `Packages/DemoSeeder` | Dev only, not in the app. `seed-demo` fills a database with a year of made-up Statements, for screenshots. |
| `Packages/FixtureRecorder` | Dev only, not in the app. `record-fixture` turns a Statement PDF into anonymised positioned-word JSON for the Reader's tests. |
| `App/` | The macOS 14+ SwiftUI app. Screens only call the Core. New files in `App/LoonieTracker/` are picked up automatically (synchronized folder), so the Xcode project rarely needs editing. |
| `scripts/` | `test.sh` runs every package's tests; `run.sh` builds and opens the app; `package-release.sh` builds the universal `.dmg` and `.zip`; `make-sample-statement.swift` regenerates the smoke-test PDF; `make-app-icon.swift` redraws the app icon. |
| `site/` | The GitHub Pages website, published by `.github/workflows/pages.yml` when it changes on `main`. |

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

## Releasing

```sh
scripts/package-release.sh            # build/dist/LoonieTracker-<version>.dmg and .zip
```

Bump `MARKETING_VERSION` in the Xcode project first. Attach the files to a GitHub Release, plus a copy of the `.dmg` named `LoonieTracker.dmg` (the website's Download button links to `releases/latest/download/LoonieTracker.dmg`).

## Website screenshots

The screenshots in `site/images/` use made-up data, never a real database:

```sh
swift run --package-path Packages/DemoSeeder seed-demo /tmp/demo.sqlite 2026
open -n build/release/Build/Products/Release/LoonieTracker.app --args -databasePath /tmp/demo.sqlite -screen spend
```

`-databasePath` opens that database instead of the one in Application Support; `-screen` (`spend`, `transactions`, `rules`, `statements`, `excluded`) picks the first screen.

## License

[MIT](LICENSE)
