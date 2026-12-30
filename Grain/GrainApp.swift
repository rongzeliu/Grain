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
    /// Starts Sparkle with the app, so scheduled update checks run without opening the menu.
    private let updater = Updater.shared

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .sheet(isPresented: $showsCredits) { CreditsView() }
        }
        .defaultSize(width: 1100, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                // Shown only once Info.plist has a real Sparkle feed and key, so a build without them has no dead item.
                if updater.isConfigured {
                    CheckForUpdatesButton()
                }
                Button("Credits…") { showsCredits = true }
            }
            #if DEBUG
            CommandMenu("Debug") {
                // Debug builds only: replay the first-launch flow (goals and jar are kept).
                Button("Reset Onboarding") { store.resetOnboarding() }
                Button("Preview Month Brief") { store.previewMonthBrief() }
                Button("Preview Month Guide") { store.previewMonthGuide() }
            }
            #endif
        }
    }
}
