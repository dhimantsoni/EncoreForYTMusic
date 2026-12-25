//
//  SignIn.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import os
import SwiftUI
import WebKit
import YTMusicKit

/// The YouTube sign-in made in `SignInPage`. The cookies stay in the app's own WebKit store;
/// this only holds them in memory for the requests.
final class SignIn: Sendable {
    private let current = OSAllocatedUnfairLock<BrowserAuth?>(initialState: nil)

    nonisolated init() {}

    nonisolated var auth: BrowserAuth? { current.withLock { $0 } }

    /// Reads the sign-in from WebKit's cookies. Returns whether there is one.
    @MainActor func refresh() async -> Bool {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
            .filter { $0.domain.hasSuffix("youtube.com") }
        let auth = cookies.contains { $0.name == "LOGIN_INFO" }
            ? try? BrowserAuth(cookie: cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; "))
            : nil
        current.withLock { $0 = auth }
        return auth != nil
    }

    @MainActor func signOut() async {
        let store = WKWebsiteDataStore.default()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        current.withLock { $0 = nil }
    }
}

/// Google's own sign-in page. Encore never sees the password.
struct SignInPage: UIViewRepresentable {
    let onChange: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onChange: onChange) }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F")!))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onChange: () -> Void
        init(onChange: @escaping () -> Void) { self.onChange = onChange }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onChange() }
    }
}
