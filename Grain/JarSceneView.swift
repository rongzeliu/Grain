import AppKit
import SceneKit
import SwiftUI

/// Hosts the jar scene in an `SCNView` that draws only when it has to. SwiftUI's `SceneView` fixes its options at
/// creation, so it can only render every display refresh forever (or never on its own); this view instead turns
/// continuous drawing on while the controller reports live motion (physics, the seal ritual, a held jar, a
/// transition) and off again once the diorama is still, and stops drawing altogether while the window is hidden:
/// the scene itself is paused then (SceneKit would otherwise keep redrawing a moving scene on its own), and resumes
/// where it left off when the window is shown again.
/// Eased SceneKit changes (camera pans, crossfades, actions) still redraw by themselves when it is off.
struct JarSceneView: NSViewRepresentable {
    let jar: JarSceneController

    func makeNSView(context: Context) -> OnDemandSceneView {
        let view = OnDemandSceneView(frame: .zero, options: nil)
        view.scene = jar.scene
        view.pointOfView = jar.cameraNode
        view.allowsCameraControl = false
        view.backgroundColor = .black
        // 2× MSAA: the scene's edges (glass rim, cork, shelf) stay clean on Retina at half the 4× fill cost.
        view.antialiasingMode = .multisampling2X
        // The diorama's motion is gentle; 60 fps keeps it smooth and halves the work on 120 Hz displays.
        view.preferredFramesPerSecond = 60
        view.attach(to: jar)
        return view
    }

    func updateNSView(_ view: OnDemandSceneView, context: Context) {}

    static func dismantleNSView(_ view: OnDemandSceneView, coordinator: ()) {
        view.detach()
    }
}

final class OnDemandSceneView: SCNView {
    private weak var jar: JarSceneController?
    private var sceneIsMoving = false
    private var windowIsVisible = true
    private var windowObservers: [NSObjectProtocol] = []
    /// True while this view has paused the scene because its window is hidden. Only that pause is ever undone
    /// here, so a scene paused for any other reason stays paused.
    private var pausedForHiding = false
    /// When false the view draws (and never pauses the scene) as if its window were always visible, for automated
    /// checks on a locked screen.
    var pausesWhenHidden = true { didSet { updateRendering() } }

    func attach(to jar: JarSceneController) {
        self.jar = jar
        jar.onRenderDemandChanged = { [weak self] moving in
            self?.sceneIsMoving = moving
            self?.updateRendering()
        }
        jar.onPrepare = { [weak self] in self?.prepare($0, completionHandler: nil) }
    }

    func detach() {
        jar?.onRenderDemandChanged = nil
        jar?.onPrepare = nil
        jar = nil
        stopObservingWindow()
        resumeSceneIfPausedForHiding()  // the shared scene must never be left paused by a view that's gone
    }

    /// Draws every refresh only while something moves and the window can be seen.
    /// While hidden, also pauses the scene (actions, animations, physics), so nothing changes and SceneKit has no
    /// reason to draw; showing the window resumes it.
    private func updateRendering() {
        let visible = windowIsVisible || !pausesWhenHidden
        if visible {
            resumeSceneIfPausedForHiding()
        } else if let scene, !scene.isPaused {
            scene.isPaused = true
            pausedForHiding = true
        }
        let continuous = sceneIsMoving && visible
        if rendersContinuously != continuous { rendersContinuously = continuous }
        if !continuous && visible { needsDisplay = true }  // one last frame of where everything came to rest
    }

    private func resumeSceneIfPausedForHiding() {
        guard pausedForHiding else { return }
        pausedForHiding = false
        scene?.isPaused = false
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopObservingWindow()
        guard let window else { return }
        let center = NotificationCenter.default
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                     NSWindow.didDeminiaturizeNotification] {
            windowObservers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.windowVisibilityChanged() }
            })
        }
        windowVisibilityChanged()
    }

    private func windowVisibilityChanged() {
        guard let window else { return }
        // Occlusion covers being minimized, fully covered by other windows, on another Space, or the screen asleep.
        let visible = window.occlusionState.contains(.visible) && !window.isMiniaturized
        guard visible != windowIsVisible else { return }
        windowIsVisible = visible
        updateRendering()
    }

    private func stopObservingWindow() {
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers = []
    }
}
