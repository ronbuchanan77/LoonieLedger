// swift-tools-version: 6.0
import PackageDescription

// LoonieTracker Core: the one facade (`LoonieTracker`) the whole UI talks to,
// over a GRDB SQLite database.
let package = Package(
    name: "LoonieCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LoonieCore", targets: ["LoonieCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        .package(path: "../StatementReader"),
        .package(path: "../PDFTextExtraction"),
    ],
    targets: [
        .target(
            name: "LoonieCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "StatementReader", package: "StatementReader"),
                .product(name: "PDFTextExtraction", package: "PDFTextExtraction"),
            ]
        ),
        .testTarget(
            name: "LoonieCoreTests",
            dependencies: [
                "LoonieCore",
                .product(name: "StatementReader", package: "StatementReader"),
            ],
            resources: [.copy("Resources")]
        ),
    ]
)
