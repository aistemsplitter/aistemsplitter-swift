// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "AIStemSplitter",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
    ],
    products: [
        .library(
            name: "AIStemSplitter",
            targets: ["AIStemSplitter"]
        ),
        .executable(
            name: "AIStemSplitterSmoke",
            targets: ["AIStemSplitterSmoke"]
        ),
    ],
    targets: [
        .target(name: "AIStemSplitter"),
        .executableTarget(
            name: "AIStemSplitterSmoke",
            dependencies: ["AIStemSplitter"],
            path: "Examples/Smoke"
        ),
        .testTarget(
            name: "AIStemSplitterTests",
            dependencies: ["AIStemSplitter"]
        ),
    ]
)
