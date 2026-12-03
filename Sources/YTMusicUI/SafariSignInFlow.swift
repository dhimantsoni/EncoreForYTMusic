//
//  SafariSignInFlow.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import SwiftUI

/// Sign in with Safari (DESIGN.md → Sign in): Encore uses the YouTube Music sign-in in
/// Safari. It needs Full Disk Access to read Safari's cookies; when that's off, this
/// explains it and opens the setting. Otherwise it opens music.youtube.com in Safari and
/// waits, picking the sign-in up as soon as Safari saves it.
struct SafariSignInFlow: View {
    let model: AppModel
    /// Centered with a larger button, for signed-out pages; rows for Settings.
    var isProminent = false

    private enum Step { case start, needsAccess, waiting }
    @State private var step = Step.start

    static let musicURL = URL(string: "https://music.youtube.com/")!
    static let fullDiskAccessURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    var body: some View {
        Group {
            switch step {
            case .start:
                row("Sign in with Safari", "Uses your YouTube Music sign-in in Safari, kept fresh by Safari.") {
                    Button("Sign in with Safari") { start() }
                        .buttonStyle(.borderedProminent)
                }
            case .needsAccess:
                VStack(alignment: isProminent ? .center : .leading, spacing: 8) {
                    row("Allow Full Disk Access", "Encore reads your YouTube sign-in from Safari's cookies. In System Settings, turn on Encore under Full Disk Access, then come back.") {
                        EmptyView()
                    }
                    HStack {
                        Button("Open Privacy settings") { NSWorkspace.shared.open(Self.fullDiskAccessURL) }
                            .buttonStyle(.borderedProminent)
                        Button("Check again") { start() }
                    }
                }
            case .waiting:
                row("Waiting for Safari…", "Sign in to YouTube Music in Safari. Encore picks it up as soon as you're in.") {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Button("Cancel") { step = .start }
                    }
                }
                .task { await waitForSafari() }
            }
        }
        .multilineTextAlignment(isProminent ? .center : .leading)
    }

    @ViewBuilder
    private func row(_ title: String, _ detail: String, @ViewBuilder trailing: () -> some View) -> some View {
        if isProminent {
            VStack(spacing: 8) {
                // The page around it already says "Sign in"; the button names Safari.
                if title != "Sign in with Safari" { Text(title).font(.system(size: 15, weight: .medium)) }
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: 360)
                trailing().padding(.top, 4)
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                trailing()
            }
        }
    }

    private func start() {
        guard model.signIn.canReadSafari else { step = .needsAccess; return }
        if model.useSafariSignIn() { step = .start; return } // Safari was already signed in
        if let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") {
            NSWorkspace.shared.open([Self.musicURL], withApplicationAt: safari, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(Self.musicURL)
        }
        step = .waiting
    }

    /// Safari writes its cookies to disk a few seconds after a sign-in; check every 2 seconds.
    private func waitForSafari() async {
        while !Task.isCancelled, step == .waiting {
            if model.useSafariSignIn() { step = .start; return }
            try? await Task.sleep(for: .seconds(2))
        }
    }
}
