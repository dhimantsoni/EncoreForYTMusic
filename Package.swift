// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YTMusicClient",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../YTMusicKit"),
        .package(path: "../PlayerKit"),
    ],
    targets: [
        // Dev CLI: exercise YTMusicKit and PlayerKit against the live service.
        .executableTarget(
            name: "ytm-cli",
            dependencies: ["YTMusicKit", "PlayerKit"],
            path: "Sources/ytm-cli"
        ),
        // Phase 1 spike: resolve a stream URL with yt-dlp and play it with AVPlayer.
        .executableTarget(
            name: "ytm-spike",
            path: "Sources/ytm-spike"
        ),
    ]
)
