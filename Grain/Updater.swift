import Combine
import Foundation
import Sparkle
import SwiftUI

/// Sparkle 2's standard updater, created once for the app's lifetime. It checks the appcast named by `SUFeedURL`
/// in Info.plist, verifies each update with the `SUPublicEDKey` signature, and installs it through Sparkle's
/// launcher service (the app is sandboxed). It only starts once both keys hold real values, so a build with the
/// placeholders never shows an updater error.
@MainActor
final class Updater {
    static let shared = Updater()

    let controller: SPUStandardUpdaterController

    /// True once Info.plist carries a real feed URL and public key (not the placeholders).
    let isConfigured: Bool

    private init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let feed = info["SUFeedURL"] as? String ?? ""
        let key = info["SUPublicEDKey"] as? String ?? ""
        isConfigured = !feed.isEmpty && !key.isEmpty && !feed.contains("REPLACE") && !key.contains("REPLACE")
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        if isConfigured { controller.startUpdater() }
    }

    var updater: SPUUpdater { controller.updater }
}

/// Mirrors `SPUUpdater.canCheckForUpdates`, which is false while a check is running or before the updater starts.
@MainActor
private final class CheckForUpdatesModel: ObservableObject {
    @Published var canCheckForUpdates = false

    init(updater: SPUUpdater) {
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheckForUpdates)
    }
}

/// The app menu's "Check for Updates…" item.
struct CheckForUpdatesButton: View {
    @StateObject private var model: CheckForUpdatesModel
    private let updater: Updater

    init(updater: Updater? = nil) {
        let updater = updater ?? .shared
        self.updater = updater
        _model = StateObject(wrappedValue: CheckForUpdatesModel(updater: updater.updater))
    }

    var body: some View {
        Button("Check for Updates…") { updater.controller.checkForUpdates(nil) }
            .disabled(!updater.isConfigured || !model.canCheckForUpdates)
    }
}
