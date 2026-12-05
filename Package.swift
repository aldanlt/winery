// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Barrica",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Barrica", path: "Sources/Barrica")
    ]
)
