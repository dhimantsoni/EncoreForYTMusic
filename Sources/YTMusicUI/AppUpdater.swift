//
//  AppUpdater.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/4/26.
//

import Foundation
import Sparkle

/// Encore's own updates (DESIGN.md → App updates), through Sparkle: Encore → Check for
/// Updates…, a daily check, and Sparkle's window with the release notes and Install and
/// relaunch. Updates are listed in appcast.xml on GitHub and must carry Encore's EdDSA
/// signature (the private key is in the release Mac's Keychain).
@MainActor @Observable
public final class AppUpdater {
    @ObservationIgnored private let controller: SPUStandardUpdaterController
    @ObservationIgnored private let feed = FeedOverride()
    @ObservationIgnored private let names = ReleaseNames()
    @ObservationIgnored private var observation: NSKeyValueObservation?

    /// False while a check or an install is under way (and in debug builds).
    public private(set) var canCheck = false

    /// "0.0.1-alpha" for release builds (scripts/make-dmg.sh writes it), else "1.0 (3)".
    public static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        if let release = info["EncoreRelease"] as? String { return release }
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        return "\(short) (\(info["CFBundleVersion"] as? String ?? "?"))"
    }

    public init() {
        #if DEBUG
        // Debug builds from Xcode don't update themselves (YTM_UPDATES=1 to try it anyway).
        let start = ProcessInfo.processInfo.environment["YTM_UPDATES"] != nil
        #else
        let start = true
        #endif
        controller = SPUStandardUpdaterController(startingUpdater: start, updaterDelegate: feed, userDriverDelegate: names)
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            let can = updater.canCheckForUpdates
            Task { @MainActor in self?.canCheck = can }
        }
    }

    public func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    /// Settings → General → Check for updates automatically (once a day).
    public var checksAutomatically: Bool {
        get {
            access(keyPath: \.checksAutomatically)
            return controller.updater.automaticallyChecksForUpdates
        }
        set {
            withMutation(keyPath: \.checksAutomatically) {
                controller.updater.automaticallyChecksForUpdates = newValue
            }
        }
    }

    /// For testing an update against a local feed: `defaults write com.dhimantsoni.Encore
    /// EncoreFeedURL http://localhost:8765/appcast.xml` (delete the key afterwards).
    private final class FeedOverride: NSObject, SPUUpdaterDelegate {
        func feedURLString(for updater: SPUUpdater) -> String? {
            UserDefaults.standard.string(forKey: "EncoreFeedURL")
        }
    }

    /// Sparkle's window names this copy by its release ("you have 0.0.1-alpha"), not 0.0.1.
    private final class ReleaseNames: NSObject, SPUStandardUserDriverDelegate, SUVersionDisplay {
        func standardUserDriverRequestsVersionDisplayer() -> (any SUVersionDisplay)? { self }

        func formatUpdateVersion(fromUpdate update: SUAppcastItem,
                                 andBundleDisplayVersion inOutBundleDisplayVersion: AutoreleasingUnsafeMutablePointer<NSString>,
                                 withBundleVersion bundleVersion: String) -> String {
            if let release = Bundle.main.infoDictionary?["EncoreRelease"] as? String {
                inOutBundleDisplayVersion.pointee = release as NSString
            }
            return update.displayVersionString
        }
    }
}
