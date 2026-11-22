// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "RouterBoshqaruv",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "RouterBoshqaruv",
            path: "Sources/RouterBoshqaruv"
        )
    ]
)
