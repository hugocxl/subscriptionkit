// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HugoAccount",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "HugoAccount", targets: ["HugoAccount"])
    ],
    targets: [
        .target(name: "HugoAccount", path: "Sources/HugoAccount", resources: [.process("Resources")]),
        .testTarget(name: "HugoAccountTests", dependencies: ["HugoAccount"], path: "Tests/HugoAccountTests")
    ]
)
