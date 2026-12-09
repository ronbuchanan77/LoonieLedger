// swift-tools-version: 6.0
import PackageDescription

// Dev-only: records the positioned words of a real Statement PDF, anonymised,
// as a JSON fixture for the Statement Reader's tests. Not part of the app.
let package = Package(
    name: "FixtureRecorder",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../StatementReader"),
        .package(path: "../PDFTextExtraction"),
    ],
    targets: [
        .executableTarget(
            name: "record-fixture",
            dependencies: [
                .product(name: "StatementReader", package: "StatementReader"),
                .product(name: "PDFTextExtraction", package: "PDFTextExtraction"),
            ]
        ),
    ]
)
