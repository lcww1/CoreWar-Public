// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CoreWar",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CoreWarKit", targets: ["CoreWarKit"]),
        .library(name: "CoreWarUI", targets: ["CoreWarUI"]),
        .executable(name: "corewar", targets: ["CoreWarCLI"]),
        .executable(name: "CoreWarApp", targets: ["CoreWarApp"]),
    ],
    targets: [
        .target(name: "CoreWarKit"),
        .executableTarget(name: "CoreWarCLI", dependencies: ["CoreWarKit"]),
        .target(name: "CoreWarUI", dependencies: ["CoreWarKit"]),
        .executableTarget(name: "CoreWarApp", dependencies: ["CoreWarUI"]),
        .testTarget(name: "CoreWarKitTests", dependencies: ["CoreWarKit"]),
        .testTarget(name: "CoreWarUITests", dependencies: ["CoreWarUI"]),
    ]
)
