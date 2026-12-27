//
//  GrainApp.swift
//  Grain
//
//  Created by Robin Liu on 2026-12-26.
//

import SwiftUI

@main
struct GrainApp: App {
    /// Created once for the app's lifetime: loading it restores the saved goals and jar contents.
    @State private var store = GoalStore()
    @State private var showsCredits = false

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .sheet(isPresented: $showsCredits) { CreditsView() }
        }
        .defaultSize(width: 1100, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Credits…") { showsCredits = true }
            }
        }
    }
}
