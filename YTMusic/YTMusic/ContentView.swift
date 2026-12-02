//
//  ContentView.swift
//  YTMusic
//
//  Created by Dhimant Soni on 12/3/26.
//

import SwiftUI
import YTMusicUI

struct ContentView: View {
    let model: AppModel

    var body: some View {
        MainWindow(model: model)
            .frame(minWidth: 900, minHeight: 600)
    }
}
