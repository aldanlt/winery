// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Winery",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Winery", path: "Sources/Winery")
    ]
)
