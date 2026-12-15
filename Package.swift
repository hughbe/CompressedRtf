// swift-tools-version:5.9
// Swift 5.9 and 5.10 build with this manifest. Swift 6 and later use Package@swift-6.0.swift, which is the same but
// builds in the Swift 6 language mode: keep the two in step.

import PackageDescription

let package = Package(
    name: "CompressedRtf",
    products: [
        .library(name: "CompressedRtf", targets: ["CompressedRtf"]),
    ],
    dependencies: [
        .package(url: "https://github.com/hughbe/CodePages", from: "1.0.2"),
        .package(url: "https://github.com/hughbe/DataStream", from: "2.1.3"),
    ],
    targets: [
        .target(name: "CompressedRtf", dependencies: ["CodePages", "DataStream"]),
        .testTarget(name: "CompressedRtfTests", dependencies: ["CompressedRtf"]),
    ]
)
