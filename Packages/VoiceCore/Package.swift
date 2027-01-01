// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VoiceCore",
    platforms: [.iOS(.v17)],
    products: [.library(name: "VoiceCore", targets: ["VoiceCore"])],
    dependencies: [
        // Both APIs are young: exact pins only. See DECISIONS.md before bumping.
        .package(url: "https://github.com/cayde-6/TinyASRSwift.git", exact: "0.3.0"),
        .package(url: "https://github.com/google-ai-edge/LiteRT-LM.git", exact: "0.21.0"),
    ],
    targets: [
        .target(name: "VoiceCore", dependencies: [
            .product(name: "TinyASR", package: "TinyASRSwift"),
            .product(name: "LiteRTLM", package: "LiteRT-LM"),
        ]),
        .testTarget(name: "VoiceCoreTests", dependencies: ["VoiceCore"]),
    ]
)
