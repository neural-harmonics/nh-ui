// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "NeuralHarmonicsUI",
    platforms: [.macOS(.v14)],
    products: ["NHUI", "NHWindows", "NHContentUI", "NHDrawer", "NHTerminalUI"].map {
        .library(name: $0, targets: [$0])
    },
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.21.0"),
        .package(path: "../terminal-kit"),
        .package(url: "https://github.com/gonzalezreal/swift-markdown-ui.git", exact: "2.4.1")
    ],
    targets: [
        .target(name: "NHUI"),
        .target(name: "NHWindows", dependencies: ["NHUI"]),
        .target(name: "NHContentUI", dependencies: [
            "NHUI", "NHWindows", .product(name: "MarkdownUI", package: "swift-markdown-ui")
        ], resources: [.process("Resources")]),
        .target(name: "NHDrawerModel"),
        .target(name: "NHDrawer", dependencies: ["NHUI", "NHWindows", "NHDrawerModel"]),
        .target(name: "NHTerminalUI", dependencies: [
            "SwiftTerm", "NHUI", "NHWindows", "NHContentUI", "NHDrawer", .product(name: "TerminalKit", package: "terminal-kit")
        ]),
        .testTarget(name: "NHUITests", dependencies: ["NHUI", "NHDrawer", "NHTerminalUI"])
    ]
)
