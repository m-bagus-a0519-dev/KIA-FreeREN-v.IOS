// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RuntimeCore",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "RuntimeCore",
            targets: ["RuntimeCore"]
        ),
    ],
    targets: [
        .target(
            name: "RuntimeCore"
        ),
        .testTarget(
            name: "RuntimeCoreTests",
            dependencies: ["RuntimeCore"]
        ),
    ]
)
