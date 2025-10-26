// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WhisperTranscriber",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "WhisperTranscriberApp", targets: ["App"])
    ],
    targets: [
        .executableTarget(
            name: "App",
            dependencies: ["Shared", "Audio", "Hotkey", "WhisperBridge"],
            path: "Sources/App",
            resources: [.process("Resources")]
        ),
        .target(
            name: "Shared",
            dependencies: [],
            path: "Sources/Shared"
        ),
        .target(
            name: "Audio",
            dependencies: ["Shared"],
            path: "Sources/Audio"
        ),
        .target(
            name: "Hotkey",
            dependencies: ["Shared"],
            path: "Sources/Hotkey"
        ),
        .target(
            name: "WhisperBridge",
            dependencies: [
                "Shared",
                .target(name: "WhisperLib")
            ],
            path: "Sources/WhisperBridge"
        ),
        .binaryTarget(
            name: "WhisperLib",
            path: "../Frameworks/whisper.xcframework"
        )
    ]
)
