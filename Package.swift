// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ceviri",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "Ceviri", targets: ["Ceviri"])],
    targets: [
        .target(name: "CeviriCore", path: "Sources/Ceviri"),
        .executableTarget(name: "Ceviri", dependencies: ["CeviriCore"], path: "Sources/CeviriMain"),
        .testTarget(name: "CeviriTests", dependencies: ["CeviriCore"], path: "Tests/CeviriTests")
    ],
    swiftLanguageModes: [.v5]
)
