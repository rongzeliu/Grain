import Combine
import Foundation
import Sparkle
import SwiftUI

/// Sparkle 2's standard updater, created once for the app's lifetime. It checks the appcast named by `SUFeedURL`
/// in Info.plist, verifies each update with the `SUPublicEDKey` signature, and installs it through Sparkle's
/// launcher service (the app is sandboxed). Debug builds never start it: the feed carries the release app, which would
/// replace the development copy.
@MainActor
final class Updater {
    static let shared = Updater()

    let controller: SPUStandardUpdaterController

    /// True in release builds whose Info.plist carries a feed URL and public key.
    let isConfigured: Bool

    private init() {
        #if DEBUG
        isConfigured = false
        #else
        let info = Bundle.main.infoDictionary ?? [:]
        let feed = info["SUFeedURL"] as? String ?? ""
        let key = info["SUPublicEDKey"] as? String ?? ""
        isConfigured = !feed.isEmpty && !key.isEmpty
        #endif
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
