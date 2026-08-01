// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "ConverterCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "ConverterCore", targets: ["ConverterCore"])
    ],
    targets: [
        .target(
            name: "ConverterCore",
            path: "Converter",
            exclude: [
                "Assets.xcassets",
                "ContentView.swift",
                "ConverterApp.swift"
            ]
        ),
        .testTarget(
            name: "ConverterCoreTests",
            dependencies: ["ConverterCore"],
            path: "ConverterCoreTests"
        )
    ]
)
