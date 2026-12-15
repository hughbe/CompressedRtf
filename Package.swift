// swift-tools-version:5.3

import PackageDescription

let package = Package(
    name: "CompressedRtf",
    products: [
        .library(
            name: "CompressedRtf",
            targets: ["CompressedRtf"]),
    ],
    dependencies: [
        .package(url: "https://github.com/hughbe/CodePages", from: "1.0.0"),
        .package(url: "https://github.com/hughbe/DataStream", from: "2.1.3"),
    ],
    targets: [
        .target(
            name: "CompressedRtf",
            dependencies: ["CodePages", "DataStream"]),
        .testTarget(
            name: "CompressedRtfTests",
            dependencies: ["CompressedRtf"]),
    ]
)
