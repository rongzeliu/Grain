//
//  WindowController.swift
//  Grain
//

import AppKit
import SwiftUI

/// Grain's one window has two sizes: the full desk, and a small one to leave open in a corner of the screen. It's the
/// same window either way (the jar scene draws into a single view), resized, with each size's place remembered.
@Observable
final class WindowController {
    static let fullMinimum = CGSize(width: 760, height: 560)
    static let smallMinimum = CGSize(width: 320, height: 360)
    static let smallMaximum = CGSize(width: 480, height: 540)

    private(set) var isSmall: Bool
    private(set) var isFullScreen = false
    /// Something needs the full window right now (onboarding, the seal ritual, an open sheet).
    var needsFullWindow = false
    var canSwitch: Bool { !needsFullWindow && !isFullScreen }

    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var buttonsHidden = false
    @ObservationIgnored private let defaults = UserDefaults.standard

    private static let isSmallKey = "window.isSmall"
    private static let fullFrameKey = "window.fullFrame"
    private static let smallFrameKey = "window.smallFrame"

    init() {
        isSmall = UserDefaults.standard.bool(forKey: Self.isSmallKey)
    }

    // MARK: - Switching

    func toggle() {
        guard canSwitch else { return }
        if isSmall { expand() } else { shrink() }
    }

    /// Shrinks toward the screen corner the window is nearest to: the edges on that side stay where they are.
    func shrink() {
        guard !isSmall, canSwitch, let window else { return }
        save(window.frame, Self.fullFrameKey)
        let size = savedFrame(Self.smallFrameKey)?.size ?? Self.smallMinimum
        setSmall(true)
        window.setFrame(Self.frame(of: Self.clampedSmall(size), anchoredTo: window.frame, on: window.screen), display: true)
        applyLimits()
        save(window.frame, Self.smallFrameKey)
    }

    /// Back to where the full window was, or, if the small one has since moved to another display, to the same size there.
    func expand() {
        guard isSmall else { return }
        guard let window else { setSmall(false); return }
        save(window.frame, Self.smallFrameKey)
        let saved = savedFrame(Self.fullFrameKey)
        let frame: CGRect
        if let saved, let screen = window.screen, screen.frame.contains(CGPoint(x: saved.midX, y: saved.midY)) {
            frame = saved
        } else {
            frame = Self.frame(of: saved?.size ?? CGSize(width: 1100, height: 760), anchoredTo: window.frame, on: window.screen)
        }
        window.contentMaxSize = Self.unlimited  // or the small size's limit would hold it back
        window.setFrame(frame, display: false)
        setSmall(false)
        applyLimits()
    }

    private func setSmall(_ small: Bool) {
        isSmall = small
        defaults.set(small, forKey: Self.isSmallKey)
    }

    private static let unlimited = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)

    private static func clampedSmall(_ size: CGSize) -> CGSize {
        CGSize(width: min(max(size.width, smallMinimum.width), smallMaximum.width),
               height: min(max(size.height, smallMinimum.height), smallMaximum.height))
    }

    /// `size`, sharing the corner of `old` that is nearest a corner of the screen, and kept on that screen.
    static func frame(of size: CGSize, anchoredTo old: CGRect, on screen: NSScreen?) -> CGRect {
        guard let area = screen?.visibleFrame else { return CGRect(origin: old.origin, size: size) }
        let size = CGSize(width: min(size.width, area.width), height: min(size.height, area.height))
        let x = old.midX <= area.midX ? old.minX : old.maxX - size.width
        let y = old.midY <= area.midY ? old.minY : old.maxY - size.height
        return CGRect(x: min(max(x, area.minX), area.maxX - size.width),
                      y: min(max(y, area.minY), area.maxY - size.height),
                      width: size.width, height: size.height)
    }

    /// The minimum comes from the content's own frame. The small window has a maximum too, and no full screen or zoom.
    private func applyLimits() {
        guard let window else { return }
        let maximum = isSmall ? Self.smallMaximum : Self.unlimited
        if window.contentMaxSize != maximum { window.contentMaxSize = maximum }
        window.collectionBehavior.remove(isSmall ? .fullScreenPrimary : .fullScreenNone)
        window.collectionBehavior.insert(isSmall ? .fullScreenNone : .fullScreenPrimary)
        window.standardWindowButton(.zoomButton)?.isEnabled = !isSmall
    }

    /// A resize that got past the maximum anyway goes back to it, the top left corner staying put.
    private func keepSmall() {
        guard isSmall, let window else { return }
        let old = window.frame, size = Self.clampedSmall(old.size)
        guard size != old.size else { return }
        window.setFrame(CGRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    // MARK: - The window

    func attach(to window: NSWindow) {
        guard window !== self.window else { return }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        self.window = window
        observe(NSWindow.didMoveNotification) { $0.rememberSmallFrame() }
        // SwiftUI puts its own limits back as it lays out, so the small maximum is set again whenever it could matter.
        observe(NSWindow.willStartLiveResizeNotification) { $0.applyLimits() }
        observe(NSWindow.didResizeNotification) { $0.applyLimits() }
        observe(NSWindow.didEndLiveResizeNotification) { $0.keepSmall(); $0.rememberSmallFrame() }
        observe(NSWindow.willEnterFullScreenNotification) { $0.isFullScreen = true; $0.showButtons() }
        observe(NSWindow.didExitFullScreenNotification) { $0.isFullScreen = false }
        isFullScreen = window.styleMask.contains(.fullScreen)
        buttonsHidden = false
        if isSmall, let saved = savedFrame(Self.smallFrameKey) {
            let screen = NSScreen.screens.first { $0.frame.intersects(saved) } ?? window.screen
            window.setFrame(Self.frame(of: Self.clampedSmall(saved.size), anchoredTo: saved, on: screen), display: true)
        }
        applyLimits()
    }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor (WindowController) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        })
    }

    private func rememberSmallFrame() {
        guard isSmall, let window, window.frame.width <= Self.smallMaximum.width else { return }
        save(window.frame, Self.smallFrameKey)
    }

    /// Fades the close, minimize and zoom buttons along with the rest of the controls. They always stay for VoiceOver.
    func setButtonsHidden(_ hidden: Bool) {
        let hidden = hidden && !isFullScreen && !NSWorkspace.shared.isVoiceOverEnabled
        guard hidden != buttonsHidden else { return }
        buttonsHidden = hidden
        NSAnimationContext.runAnimationGroup { context in
            context.duration = hidden ? 0.8 : 0.2
            for button in buttons { button.animator().alphaValue = hidden ? 0 : 1 }
        }
    }

    private func showButtons() {
        buttonsHidden = false
        for button in buttons { button.alphaValue = 1 }
    }

    private var buttons: [NSButton] {
        [.closeButton, .miniaturizeButton, .zoomButton].compactMap { window?.standardWindowButton($0) }
    }

    private func save(_ frame: CGRect, _ key: String) { defaults.set(NSStringFromRect(frame), forKey: key) }

    private func savedFrame(_ key: String) -> CGRect? {
        guard let text = defaults.string(forKey: key) else { return nil }
        let frame = NSRectFromString(text)
        return frame.isEmpty ? nil : frame
    }
}

/// Hands the hosting window to the controller, and reports pointer movement anywhere over the window, the strip with
/// the window buttons included, even while another app is active.
struct WindowReader: NSViewRepresentable {
    let controller: WindowController
    let onPointerMove: () -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.controller = controller
        view.onPointerMove = onPointerMove
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) { view.onPointerMove = onPointerMove }

    final class ReaderView: NSView {
        var controller: WindowController?
        var onPointerMove: () -> Void = {}

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // After SwiftUI has placed the new window, so a remembered small frame isn't overwritten.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                self.controller?.attach(to: window)
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                           owner: self))
        }

        override func mouseMoved(with event: NSEvent) { onPointerMove() }
        override func mouseEntered(with event: NSEvent) { onPointerMove() }
        override func mouseExited(with event: NSEvent) { onPointerMove() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// The top strip, where the title bar used to be: drags the window, and a double click does what System Settings says
/// it should. It has to sit above everything, or the desk's own drag and click handling would take the drag.
struct WindowDragStrip: View {
    var body: some View {
        GeometryReader { proxy in
            Handle()
                .frame(height: proxy.safeAreaInsets.top)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
        }
        .accessibilityHidden(true)
    }

    private struct Handle: NSViewRepresentable {
        func makeNSView(context: Context) -> HandleView { HandleView() }
        func updateNSView(_ view: HandleView, context: Context) {}
    }

    private final class HandleView: NSView {
        /// Works on the first click too, while another app is in front.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            guard event.clickCount == 2 else {
                window.performDrag(with: event)
                return
            }
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
            case "Minimize": window.performMiniaturize(nil)
            case "None": break
            default: if window.standardWindowButton(.zoomButton)?.isEnabled == true { window.performZoom(nil) }
            }
        }
    }
}
