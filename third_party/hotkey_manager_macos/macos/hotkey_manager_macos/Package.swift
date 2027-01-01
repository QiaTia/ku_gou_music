// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "hotkey_manager_macos",
    platforms: [
        .macOS("10.15")
    ],
    products: [
        .library(name: "hotkey-manager-macos", targets: ["hotkey_manager_macos"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        // 对应上游 podspec 的 s.dependency 'HotKey'（soffes/HotKey 0.2.1，已提供 SwiftPM 清单）
        .package(url: "https://github.com/soffes/HotKey.git", from: "0.2.1")
    ],
    targets: [
        .target(
            name: "hotkey_manager_macos",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "HotKey", package: "HotKey")
            ]
        )
    ]
)
