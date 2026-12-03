// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HugoSubscription",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "HugoSubscription", targets: ["HugoSubscription"])
    ],
    targets: [
        .target(name: "HugoSubscription", path: "Sources/HugoSubscription", resources: [.process("Resources")]),
        .testTarget(name: "HugoSubscriptionTests", dependencies: ["HugoSubscription"], path: "Tests/HugoSubscriptionTests")
    ]
)
