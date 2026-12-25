//
//  EncorePhoneApp.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import SwiftUI

@main
struct EncorePhoneApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(model.settings.colorScheme)
        }
    }
}
