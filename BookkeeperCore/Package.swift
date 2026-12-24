// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BookkeeperCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BookkeeperCore", targets: ["BookkeeperCore"])
    ],
    targets: [
        .target(name: "BookkeeperCore"),
        .testTarget(name: "BookkeeperCoreTests", dependencies: ["BookkeeperCore"],
                    resources: [.copy("Fixtures")])
    ]
)
