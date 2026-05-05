// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Automatowl",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Automatowl", targets: ["Automator"])
    ],
    targets: [
        .executableTarget(
            name: "Automator",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("IOKit"),
                .linkedFramework("Network"),
                .linkedFramework("Vision")
            ]
        )
    ]
)
