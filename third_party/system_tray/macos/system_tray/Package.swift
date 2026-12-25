// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "system_tray",
    platforms: [
        .macOS("12.0")
    ],
    products: [
        .library(name: "system-tray", targets: ["system_tray"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "system_tray",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ]
        )
    ]
)
