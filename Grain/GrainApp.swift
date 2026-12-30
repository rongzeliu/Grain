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
    @State private var windowController = WindowController()
    @State private var showsCredits = false
    /// Starts Sparkle with the app, so scheduled update checks run without opening the menu.
    private let updater = Updater.shared

    var body: some Scene {
        WindowGroup {
            ContentView(store: store, window: windowController)
                .sheet(isPresented: $showsCredits) { CreditsView() }
        }
        .windowStyle(.hiddenTitleBar)  // the desk reaches the window's top edge
        .defaultSize(width: 1100, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                // Left out of Debug builds, which never update themselves, so they have no dead item.
                if updater.isConfigured {
                    CheckForUpdatesButton()
                }
                Button("Credits…") { showsCredits = true }
            }
            CommandGroup(before: .toolbar) {
                Button(windowController.isSmall ? "Full Window" : "Small Window") { windowController.toggle() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                    .disabled(!windowController.canSwitch)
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
