// swift-tools-version: 6.0
import PackageDescription

// The Statement Reader: positioned words of one PDF → a read Statement, or a
// "could not be read" reason. Pure Swift: no PDFKit, no database.
let package = Package(
    name: "StatementReader",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "StatementReader", targets: ["StatementReader"]),
    ],
    targets: [
        .target(name: "StatementReader"),
        .testTarget(
            name: "StatementReaderTests",
            dependencies: ["StatementReader"],
            // Positioned words recorded from PDFs by Packages/FixtureRecorder.
            resources: [.copy("Recorded")]
        ),
    ]
)
