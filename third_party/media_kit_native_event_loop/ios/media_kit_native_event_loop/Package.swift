// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "media_kit_native_event_loop",
    platforms: [
        .iOS("13.0")
    ],
    products: [
        .library(name: "media-kit-native-event-loop", targets: ["media_kit_native_event_loop"])
    ],
    targets: [
        .target(
            name: "media_kit_native_event_loop",
            path: "Sources"
        )
    ]
)
