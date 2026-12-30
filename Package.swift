// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "mrun",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "MRunCore", targets: ["MRunCore"]),
        .executable(name: "MRun", targets: ["MRun"]),
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.99.6"),
    ],
    targets: [
        .target(name: "MRunCore"),
        .executableTarget(
            name: "MRun",
            dependencies: [
                "MRunCore",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ]
        ),
        .testTarget(
            name: "MRunCoreTests",
            dependencies: ["MRunCore"]
        ),
        .testTarget(
            name: "MRunTests",
            dependencies: [
                "MRun",
                "MRunCore",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
