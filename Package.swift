// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YTMusicClient",
    platforms: [.macOS("15.0")],
    products: [
        // The app's views and model, used by the Xcode app project in Encore/.
        .library(name: "YTMusicUI", targets: ["YTMusicUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/dhimantsoni/YTMusicKit.git", from: "0.10.0"),
        .package(url: "https://github.com/dhimantsoni/PlayerKit.git", from: "0.6.0"),
        // App updates (Encore → Check for Updates…), signed and installed in place.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        // SwiftUI views for the app (phase 4), built one agreed piece at a time.
        .target(
            name: "YTMusicUI",
            dependencies: [
                .product(name: "YTMusicKit", package: "YTMusicKit"),
                .product(name: "PlayerKit", package: "PlayerKit"),
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/YTMusicUI"
        ),
        // Design lab: the capsule player against real songs (`swift run CapsuleLab`).
        .executableTarget(
            name: "CapsuleLab",
            dependencies: [
                "YTMusicUI",
                .product(name: "YTMusicKit", package: "YTMusicKit"),
                .product(name: "PlayerKit", package: "PlayerKit"),
            ],
            path: "Sources/CapsuleLab",
            // Record the macOS 27 SDK in the binary. Without this SwiftPM writes the
            // deployment target (15.0) as the SDK version, and macOS then runs the app in
            // compatibility mode: no Liquid Glass.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "macos",
                                           "-Xlinker", "15.0", "-Xlinker", "27.0"])]
        ),
        // Dev CLI: exercise YTMusicKit and PlayerKit against the live service.
        .executableTarget(
            name: "ytm-cli",
            dependencies: [
                .product(name: "YTMusicKit", package: "YTMusicKit"),
                .product(name: "PlayerKit", package: "PlayerKit"),
            ],
            path: "Sources/ytm-cli"
        ),
        // Phase 1 spike: resolve a stream URL with yt-dlp and play it with AVPlayer.
        .executableTarget(
            name: "ytm-spike",
            path: "Sources/ytm-spike"
        ),
    ]
)
