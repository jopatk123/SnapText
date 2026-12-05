// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SnapText",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "SnapText", targets: ["SnapText"])],
    targets: [
        .target(name: "SnapTextCore"),
        .executableTarget(name: "SnapText", dependencies: ["SnapTextCore"]),
        .testTarget(name: "SnapTextCoreTests", dependencies: ["SnapTextCore"])
    ],
    swiftLanguageModes: [.v5]
)
