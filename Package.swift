// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "TorFramework",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "CTor",
            targets: ["CTor"]
        ),
        .library(
            name: "CTorNoLzma",
            targets: ["CTorNoLzma"]
        ),
        .library(
            name: "Arti",
            targets: ["Arti"]),
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "TorCore",
            resources: [
                .process("PrivacyInfo.xcprivacy"),
            ],
            publicHeadersPath: "include",
        ),
        .binaryTarget(
            name: "tor",
//            path: "tor.xcframework"
            url: "https://github.com/iCepa/Tor.framework/releases/download/409.18.1/tor.xcframework.zip",
            checksum: "30626596379e8873f7867c90d5c598398c92161eabff6c273f8dc62f7a5ea832"
        ),
        .target(
            name: "CTor",
            dependencies: ["TorCore", "tor"],
            publicHeadersPath: "include",
            // Needed for tor.xcframework, but not allowed in `.binaryTarget`. Hrgrml. But works this way.
            linkerSettings: [.linkedLibrary("z")]),
        .binaryTarget(
            name: "tor-nolzma",
//            path: "tor-nolzma.xcframework"
            url: "https://github.com/iCepa/Tor.framework/releases/download/409.18.1/tor-nolzma.xcframework.zip",
            checksum: "366fcc5b32979c160811b3580b30b209b39c434d259606d07d23c2a49949696a"
        ),
        .target(
            name: "CTorNoLzma",
            dependencies: ["TorCore", "tor-nolzma"],
            publicHeadersPath: "include",
            // Needed for tor.xcframework, but not allowed in `.binaryTarget`. Hrgrml. But works this way.
            linkerSettings: [.linkedLibrary("z")]),
        .binaryTarget(
            name: "arti",
//            path: "arti.xcframework"
            url: "https://github.com/iCepa/Tor.framework/releases/download/409.15.3/arti.xcframework.zip",
            checksum: "f2e22a1ff1d9dc92554764b3fbc7eee0b30d9481d59478e01c01a93cbe947d12"
        ),
        .target(
            name: "Arti",
            dependencies: ["TorCore", "arti"],
            publicHeadersPath: "include"),
    ],
    swiftLanguageModes: [.v6]
)
