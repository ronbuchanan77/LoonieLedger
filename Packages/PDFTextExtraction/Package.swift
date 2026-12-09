// swift-tools-version: 6.0
import PackageDescription

// Thin PDFKit adapter: a PDF → the positioned words of each page. It knows
// nothing about Scotiabank; it only produces the Statement Reader's input.
// No unit tests by design: the smoke test in LoonieCore runs it on a real PDF.
let package = Package(
    name: "PDFTextExtraction",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PDFTextExtraction", targets: ["PDFTextExtraction"]),
    ],
    dependencies: [
        .package(path: "../StatementReader"),
    ],
    targets: [
        .target(
            name: "PDFTextExtraction",
            dependencies: [.product(name: "StatementReader", package: "StatementReader")]
        ),
    ]
)
