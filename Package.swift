// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Framewell",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "Framewell", targets: ["Framewell"])],
    targets: [
        .executableTarget(name: "Framewell"),
        .testTarget(name: "FramewellTests", dependencies: ["Framewell"])
    ],
    swiftLanguageModes: [.v5]
)
