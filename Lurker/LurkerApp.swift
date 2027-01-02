//
//  SwiftDditApp.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 15/06/2025.
//

import SwiftUI
import AVKit

@main
struct LurkerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .task { await StoreManager.shared.start() }
        }
    }
    
    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
    }
}
