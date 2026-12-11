// swift-tools-version: 6.0

// Platform-independent core of Swarabhyas: the exercise model, the built-in
// exercises and the PCM renderer. It has no AVFoundation dependency, so its
// tests run on the Mac with `swift test`.

import PackageDescription

let package = Package(
    name: "SwarabhyasCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "SwarabhyasCore", targets: ["SwarabhyasCore"]),
    ],
    targets: [
        .target(name: "SwarabhyasCore"),
        .testTarget(name: "SwarabhyasCoreTests", dependencies: ["SwarabhyasCore"]),
    ]
)
