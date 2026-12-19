// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AuraEngine",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "AuraEngine", targets: ["AuraEngine"])
    ],
    targets: [
        .executableTarget(
            name: "AuraEngine",
            path: "Sources/AuraEngine",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("WebKit"),
                .linkedFramework("Accelerate"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("IOKit")
            ]
        )
    ]
)
