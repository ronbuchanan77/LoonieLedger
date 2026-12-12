// swift-tools-version: 6.0
import PackageDescription

// Dev-only: fills a database with made-up Statements, for screenshots and
// demos. Not part of the app.
let package = Package(
    name: "DemoSeeder",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../LoonieCore"),
        .package(path: "../StatementReader"),
    ],
    targets: [
        .executableTarget(
            name: "seed-demo",
            dependencies: [
                .product(name: "LoonieCore", package: "LoonieCore"),
                .product(name: "StatementReader", package: "StatementReader"),
            ]
        ),
    ],
    // A top-level script with shared random state; strict concurrency adds nothing here.
    swiftLanguageModes: [.v5]
)
