// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YTMusicClient",
    platforms: [.macOS(.v14)],
    products: [
        // The app's views and model, used by the Xcode app project in YTMusic/.
        .library(name: "YTMusicUI", targets: ["YTMusicUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/dhimantsoni/YTMusicKit.git", from: "0.2.0"),
        .package(url: "https://github.com/dhimantsoni/PlayerKit.git", from: "0.3.0"),
    ],
    targets: [
        // SwiftUI views for the app (phase 4), built one agreed piece at a time.
        .target(
            name: "YTMusicUI",
            dependencies: [
                .product(name: "YTMusicKit", package: "YTMusicKit"),
                .product(name: "PlayerKit", package: "PlayerKit"),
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
            // deployment target (14.0) as the SDK version, and macOS then runs the app in
            // compatibility mode: no Liquid Glass.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "macos",
                                           "-Xlinker", "14.0", "-Xlinker", "27.0"])]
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
