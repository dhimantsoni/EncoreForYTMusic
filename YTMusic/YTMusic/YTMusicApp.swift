//
//  YTMusicApp.swift
//  YTMusic
//
//  Created by Dhimant Soni on 12/3/26.
//

import SwiftUI
import YTMusicUI

@main
struct YTMusicApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
        }
        .defaultSize(width: 1180, height: 760)
    }
}
