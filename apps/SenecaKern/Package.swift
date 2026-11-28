// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SenecaKern",
    platforms: [.macOS("26.0"), .iOS("18.0")],
    products: [.library(name: "SenecaVerbindung", targets: ["SenecaVerbindung"])],
    targets: [
        .target(name: "SenecaVerbindung", path: "Sources/SenecaVerbindung"),
        .target(name: "SenecaText", path: "Sources/SenecaKern", sources: ["Pocket/MarkdownBlocks.swift", "Web/JSRegex.swift"]),
        .testTarget(name: "PF11", dependencies: ["SenecaVerbindung", "SenecaText"], path: "Tests/PF11"),
    ],
    swiftLanguageModes: [.v5]
)
