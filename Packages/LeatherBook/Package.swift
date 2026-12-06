// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LeatherBook",
    platforms: [.iOS(.v18), .macOS(.v15), .visionOS(.v2)],
    products: [
        .library(name: "LeatherBook", targets: ["LeatherBook"]),
    ],
    targets: [
        .target(
            name: "LeatherBook",
            resources: [
                .copy("Resources/Books"),
                .copy("Resources/Shared"),
            ]
        ),
    ],
    swiftLanguageModes: [.v5]
)
