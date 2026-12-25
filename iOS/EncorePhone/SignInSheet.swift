//
//  SignInSheet.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import SwiftUI
import YTMusicKit

/// Says why Encore needs an account, then shows Google's own sign-in page.
struct SignInSheet: View {
    @Environment(AppModel.self) private var model
    @State private var showsPage = false

    var body: some View {
        NavigationStack {
            Group {
                if showsPage {
                    SignInPage {
                        Task {
                            await model.refreshSignIn()
                            if model.isSignedIn == true { model.isSigningIn = false }
                        }
                    }
                    .ignoresSafeArea(edges: .bottom)
                } else {
                    ContentUnavailableView {
                        Label("Sign in to play music", systemImage: "music.note.house")
                    } description: {
                        Text("Encore plays from your YouTube Music account and needs Premium. You sign in on Google's page; Encore never sees your password.")
                    } actions: {
                        Button("Sign in with Google") { showsPage = true }.buttonStyle(.borderedProminent).controlSize(.large)
                    }
                }
            }
            .navigationTitle(showsPage ? "Sign in" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { model.isSigningIn = false } } }
        }
    }
}
