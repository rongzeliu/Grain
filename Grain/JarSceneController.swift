//
//  JarSceneController.swift
//  Grain
//

import AppKit
import Observation
import OSLog
import QuartzCore
import SceneKit
import simd

/// Fixed camera framings. The free orbit camera is off so the room framing can't be broken.
enum CameraView: String, CaseIterable, Identifiable {
    case desk
    case shelf

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var position: SIMD3<Float> {
        switch self {
        case .desk: SIMD3(0, 24, 62)
        case .shelf: SIMD3(5, 36, 48)
        }
    }

    var target: SIMD3<Float> {
        switch self {
        case .desk: SIMD3(0, 18, -10)
        case .shelf: SIMD3(48, 36, -12)
        }
    }
}

/// Owns the SceneKit world: the room and desk baked in Blender (room_shell.usdz, desk.usdz), a glass jar with
/// a static collider standing on the room's JarAnchor, real-time lights for the jar and keepsakes, and a
/// spawner that drops matte keepsakes into the jar.
///
/// Scene units are centimeters, matching the baked files, so the default collision margins and sleep
/// thresholds stay invisible at keepsake scale (about 5 cm).
@Observable
final class JarSceneController {
    static let maxItems = 80

    @ObservationIgnored let scene = SCNScene()
    /// The active jar's cork. It rests propped against the jar for now; sealing will animate it to `corkSealedTransform`.
    @ObservationIgnored let corkLidNode = JarSceneProps.makeCorkLid()
    /// Placement points from room_shell.usdz (the Blender layout's values stand in for any that are missing).
    @ObservationIgnored let anchors: RoomAnchors
    /// Center of the active jar's base: the JarAnchor (coaster top), lifted a hair.
    @ObservationIgnored let jarBase: SIMD3<Float>
    /// The cork leaning beside the jar at CorkRestAnchor, tilted 25° with its low rim on the desk.
    @ObservationIgnored let corkRestingTransform: SCNMatrix4
    /// The cork seated in the jar mouth, its top standing a little proud of the rim.
    @ObservationIgnored let corkSealedTransform: SCNMatrix4
    @ObservationIgnored let cameraNode = JarSceneController.makeCameraNode()
    /// Holds the active jar, its collider and every dropped item, centered on the coaster at jar mid-height,
    /// so the jar can be picked up and turned as one piece.
    @ObservationIgnored let jarPivotNode = SCNNode()
    /// Holds one jar per archived month on the shelf; rebuilt by `showArchivedMonths(_:)`.
    @ObservationIgnored private let shelfJarsNode = SCNNode()
    /// The shelf jar picked for inspection (an `ArchivedMonth.id`), shown lifted and opened in the month inspector.
    private(set) var selectedMonthID: String?
    /// True when the picked jar is in the right half of the view, so the inspector can open on the other side.
    private(set) var selectedMonthIsOnRight = false
    /// True while the month-seal ritual runs: view switching, jar dragging and shelf clicks are off.
    private(set) var isRitualActive = false
    @ObservationIgnored private var ritualRays: SCNNode?
    /// The cork's kinematic body, set aside while the cork rides on the flying jar.
    @ObservationIgnored private var corkBody: SCNPhysicsBody?
    /// Items that flew to the shelf inside the sealed jar; removed when the fresh desk jar appears.
    @ObservationIgnored private var sealedItemNodes: [SCNNode] = []
    /// The desk jar's own light mask and shadow setting per node, while it flies lit like a shelf jar.
    @ObservationIgnored private var flightLighting: [(node: SCNNode, mask: Int, castsShadow: Bool)] = []
    /// Jars sealed this session, kept on the shelf as they landed (real keepsakes, sticker and all), by month.
    @ObservationIgnored private var sealedSnapshots: [String: SCNNode] = [:]
    private(set) var currentView: CameraView = .desk
    /// True while the jar is held for inspection (physics paused).
    private(set) var isInspecting = false
    @ObservationIgnored private var inspectionToken = 0
    /// Physics bodies lifted off the held items. Dynamic bodies keep their world pose regardless of the
    /// parent node, so items only ride along with the pivot while they have no body.
    @ObservationIgnored private var heldBodies: [(node: SCNNode, body: SCNPhysicsBody)] = []
    /// Called whenever the jar's contents change, and again once fresh items have had time to settle,
    /// so the owner can persist them (see `savedItems()`).
    @ObservationIgnored var onContentsChanged: (() -> Void)?
    @ObservationIgnored private var settleToken = 0
    /// Motion history per item, for spotting bodies that wobble in place instead of coming to rest.
    @ObservationIgnored private var jitterTracks: [UUID: JitterTrack] = [:]
    @ObservationIgnored private var jitterWatchRunning = false
    @ObservationIgnored private let contactSounds = ContactSoundRelay()
    /// Test hook: every contact that made a sound (effect, impact speed in cm/s).
    @ObservationIgnored var onContactSound: ((SoundEffect, Float) -> Void)?
    private(set) var itemCount = 0
    private(set) var unavailableItems: Set<JarItem> = []

    @ObservationIgnored private var prototypes: [JarItem: ItemPrototype] = [:]
    @ObservationIgnored private var items: [DroppedItem] = []
    @ObservationIgnored private let logger = Logger(subsystem: "robinliu.Grain", category: "JarScene")

    init() {
        // The baked room and desk. If one fails to load the scene still works: anchors fall back to the
        // Blender layout and an invisible floor stands in for the desk.
        var loadErrors: [String] = []
        // Decode the sound effects right after launch, so the first one plays without a hitch.
        Task { SoundManager.shared.preloadAll() }
        func loadBaked(_ name: String) -> SCNNode? {
            do { return try ModelLibrary.loadBakedScene(named: name) } catch {
                loadErrors.append("\(name).usdz: \(error.localizedDescription)")
                return nil
            }
        }
        let room = loadBaked("room_shell")
        let desk = loadBaked("desk")
        let (anchors, missing) = room.map { RoomAnchors.find(in: $0) } ?? (.fallback, RoomAnchors.allNames)
        self.anchors = anchors
        jarBase = anchors.jar + SIMD3(0, Float(JarLayout.jarLift), 0)
        corkRestingTransform = Self.corkResting(at: anchors.corkRest)
        corkSealedTransform = SCNMatrix4MakeTranslation(
            CGFloat(jarBase.x), CGFloat(jarBase.y) + JarLayout.height + JarLayout.corkHeight / 2 - 1.0, CGFloat(jarBase.z))

        configureWorld()
        for baked in [room, desk].compactMap({ $0 }) {
            JarSceneProps.prepareBaked(baked)
            scene.rootNode.addChildNode(baked)
        }
        for collider in JarSceneProps.addRoomColliders(room: room, desk: desk) {
            scene.rootNode.addChildNode(collider)
        }
        // Archived month jars go on the shelf slots once the goal store hands them over.
        shelfJarsNode.name = "shelfJars"
        scene.rootNode.addChildNode(shelfJarsNode)

        jarPivotNode.name = "jarPivot"
        jarPivotNode.simdPosition = pivotRestPosition
        scene.rootNode.addChildNode(jarPivotNode)
        let jarNode = JarSceneProps.makeJar()  // base center at its origin
        jarNode.simdPosition = jarBase - pivotRestPosition
        jarPivotNode.addChildNode(jarNode)
        corkLidNode.transform = corkRestingTransform
        scene.rootNode.addChildNode(corkLidNode)
        addLights()
        scene.rootNode.addChildNode(cameraNode)

        for message in loadErrors {
            logger.error("Could not load baked room \(message, privacy: .public)")
        }
        if !missing.isEmpty {
            logger.error("room_shell.usdz is missing anchors \(missing.joined(separator: ", "), privacy: .public); using the Blender layout's positions")
        }
        // Impact sounds for keepsake contacts (set last: the relay holds a reference to the finished controller).
        contactSounds.controller = self
        scene.physicsWorld.contactDelegate = contactSounds
    }

    // MARK: - Jar geometry (world space)

    /// Top of the jar's rim.
    var rimY: Float { jarBase.y + Float(JarLayout.height) }
    /// The glass floor inside the jar.
    var floorY: Float { jarBase.y + Float(JarLayout.baseThickness) }
    /// The jar pivot sits on the jar's axis at mid-height, so inspection turns it about its own center.
    var pivotRestPosition: SIMD3<Float> { jarBase + SIMD3(0, Float(JarLayout.height) / 2, 0) }

    // MARK: - Assets

    /// Loads and processes every model once; drops afterwards only clone the templates.
    func preloadModels() {
        for item in JarItem.allCases {
            _ = prototype(for: item)
        }
    }

    private func prototype(for item: JarItem) -> ItemPrototype? {
        if let cached = prototypes[item] { return cached }
        guard !unavailableItems.contains(item) else { return nil }
        do {
            let prototype = try ModelLibrary.loadPrototype(for: item)
            prototypes[item] = prototype
            let size = prototype.size
            logger.info("""
                Loaded \(item.resourceName, privacy: .public).usdz: \
                \(String(format: "%.1f×%.1f×%.1f cm", size.x, size.y, size.z), privacy: .public), \
                hull \(prototype.hullPointCount) pts, \(prototype.materialReport.description, privacy: .public)
                """)
            return prototype
        } catch {
            unavailableItems.insert(item)
            logger.error("Could not load \(item.resourceName, privacy: .public).usdz: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    // MARK: - Spawning

    /// Drops a new item into the jar and returns its id, or nil if it couldn't (jar held, full, or the model is missing).
    @discardableResult
    func drop(_ item: JarItem) -> UUID? {
        guard !isInspecting, let prototype = prototype(for: item) else { return nil }
        removeFallenItems()
        guard items.count < Self.maxItems else {
            logger.notice("Jar is full (\(Self.maxItems) items); clear it to drop more.")
            return nil
        }

        let id = UUID()
        let node = prototype.template.clone()
        node.name = Self.nodeName(for: item, id: id)

        // Appear centered over the jar mouth with enough clearance that a random tumble cannot clip the rim,
        // stacked above anything still growing or falling so quick clicks never spawn items inside each other.
        let radius = prototype.boundingRadius
        var height = rimY + radius + 3
        for other in items {
            let otherTop = other.currentTop()
            if otherTop > rimY - 2 {
                height = max(height, otherTop + radius + 1)
            }
        }
        jarPivotNode.addChildNode(node)
        node.simdWorldPosition = SIMD3(jarBase.x, height, jarBase.z)
        node.simdWorldOrientation = Self.randomOrientation()
        items.append(DroppedItem(id: id, kind: item, node: node, radius: radius, spawnHeight: height, spawnedAt: .now))
        itemCount = items.count

        // Grow from a speck to full size while hovering, with no physics body, then let it fall.
        node.simdScale = SIMD3(repeating: Self.spawnStartScale)
        let grow = SCNAction.scale(to: 1, duration: Self.growDuration)
        grow.timingMode = .easeOut
        node.runAction(grow, forKey: Self.growActionKey)
        SoundManager.shared.play(.pop, volume: 0.55, pitchVariation: 0.04)
        let body = makeBody(for: prototype)
        // Released on a main-actor timer rather than the action's completion handler (which runs on the
        // render thread); the scale is snapped to 1 first in case a slow frame left the animation short.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.growDuration))
            self?.release(node, with: body)
        }
        contentsChanged(settling: true)
        return id
    }

    /// Spawned nodes are named `jarItem.<kind>.<uuid>`, so each one can be addressed later.
    private static func nodeName(for item: JarItem, id: UUID) -> String {
        "jarItem.\(item.rawValue).\(id.uuidString)"
    }

    static let popOutDuration: TimeInterval = 0.18

    /// Takes one item back out: physics off, a quick swell-and-shrink pop, then it's removed from the scene.
    /// Items resting on it simply fall into the gap. Unknown ids (e.g. after Clear) are ignored.
    func popOutItem(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let node = items.remove(at: index).node
        itemCount = items.count
        heldBodies.removeAll { $0.node === node }
        // Freeze it exactly where it is on screen, including mid-grow scale, before the body goes away.
        let presented = node.presentation
        node.removeAllActions()
        node.simdWorldTransform = presented.simdWorldTransform
        node.physicsBody = nil

        let scale = CGFloat(node.simdScale.x)
        let swell = SCNAction.scale(to: scale * 1.12, duration: Self.popOutDuration * 0.3)
        swell.timingMode = .easeOut
        let shrink = SCNAction.group([
            .scale(to: 0.01, duration: Self.popOutDuration * 0.7),
            .fadeOut(duration: Self.popOutDuration * 0.7),
        ])
        shrink.timingMode = .easeIn
        node.runAction(.sequence([swell, shrink, .removeFromParentNode()]))
        contentsChanged(settling: false)
    }

    /// Puts previously saved items straight back where they rested, with physics, and no spawn animation.
    /// Call before the first drop; records whose model is missing, or that are already present, are skipped.
    func restoreSavedItems(_ saved: [SavedJarItem]) {
        for record in saved {
            guard items.count < Self.maxItems, !items.contains(where: { $0.id == record.id }),
                  let kind = JarItem(rawValue: record.item), let prototype = prototype(for: kind),
                  let transform = record.worldTransform else { continue }
            let node = prototype.template.clone()
            node.name = Self.nodeName(for: kind, id: record.id)
            jarPivotNode.addChildNode(node)
            node.simdWorldTransform = transform
            let body = makeBody(for: prototype)
            body.angularVelocity = SCNVector4Zero  // already at rest; no spawn tumble
            node.physicsBody = body
            items.append(DroppedItem(id: record.id, kind: kind, node: node, radius: prototype.boundingRadius,
                                     spawnHeight: transform.columns.3.y, spawnedAt: .now))
        }
        itemCount = items.count
        if !items.isEmpty { startJitterWatch() }
    }

    /// Where every item is right now (as rendered), for saving. Items still growing are saved at full size.
    /// Very fresh items haven't been through a rendered frame yet (their presentation pose may not exist),
    /// so they're saved where they were placed instead.
    func savedItems() -> [SavedJarItem] {
        items.map { item in
            let isFresh = item.spawnedAt.duration(to: .now) < .milliseconds(500)
            var m = isFresh ? item.node.simdWorldTransform : item.node.presentation.simdWorldTransform
            for c in 0..<3 {
                let axis = SIMD3(m[c].x, m[c].y, m[c].z)
                let length = simd_length(axis)
                if length > 1e-6 { m[c] = SIMD4(axis / length, 0) }
            }
            return SavedJarItem(id: item.id, item: item.kind.rawValue, worldTransform: m)
        }
    }

    /// Notifies the owner now and, for changes that set things moving, once more after they settle
    /// (a later change supersedes a pending settle notification).
    private func contentsChanged(settling: Bool) {
        onContentsChanged?()
        guard settling else { return }
        settleToken += 1
        let token = settleToken
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, token == self.settleToken else { return }
            self.onContentsChanged?()
        }
    }

    static let spawnStartScale: Float = 0.01
    static let growDuration: TimeInterval = 0.32
    private static let growActionKey = "grow"

    /// Hands a grown item its dynamic body so it drops into the jar. Skipped if the jar was cleared meanwhile;
    /// deferred to the jar's release if it is being held (physics is paused and the jar may be tilted).
    private func release(_ node: SCNNode, with body: SCNPhysicsBody) {
        guard node.parent != nil, items.contains(where: { $0.node === node }) else { return }
        node.removeAction(forKey: Self.growActionKey)
        node.simdScale = SIMD3(repeating: 1)
        if isInspecting {
            heldBodies.append((node, body))
        } else {
            node.physicsBody = body
        }
        startJitterWatch()
        startMotionTracking()
    }

    func dropRandom() {
        let candidates = JarItem.allCases.filter { !unavailableItems.contains($0) }
        guard let item = candidates.randomElement() else { return }
        drop(item)
    }

    func clear() {
        for node in items.map(\.node) {
            node.physicsBody = nil
            node.removeAllActions()  // an item still growing must not fight the fade-out
            node.runAction(.sequence([
                .group([.fadeOut(duration: 0.25), .scale(to: 0.85, duration: 0.25)]),
                .removeFromParentNode(),
            ]))
        }
        items.removeAll()
        itemCount = 0
        contentsChanged(settling: false)
    }

    // MARK: - Camera views

    func setView(_ view: CameraView) {
        guard view != currentView, !isRitualActive else { return }
        if isInspecting { endInspecting() }
        if view != .shelf { selectMonth(nil) }
        currentView = view
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.6
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        cameraNode.simdPosition = view.position
        cameraNode.simdOrientation = Self.lookOrientation(from: view.position, to: view.target)
        SCNTransaction.commit()
    }

    private static func lookOrientation(from position: SIMD3<Float>, to target: SIMD3<Float>) -> simd_quatf {
        let probe = SCNNode()
        probe.simdPosition = position
        probe.simdLook(at: target)
        return probe.simdOrientation
    }

    // MARK: - Shelf archive

    /// Puts one jar per archived month on the shelf slots, in order (the most recent ones if there are more months
    /// than slots), labels turned toward the shelf camera.
    func showArchivedMonths(_ months: [ArchivedMonth]) {
        let slots = anchors.shelfSlots
        let shown = Array(months.suffix(slots.count))
        shelfJarsNode.childNodes.forEach { $0.removeFromParentNode() }
        let eye = CameraView.shelf.position
        sealedSnapshots = sealedSnapshots.filter { id, _ in shown.contains { $0.id == id } }
        let jars = JarSceneProps.makeMonthJars(shown, on: slots, facing: SIMD2(eye.x, eye.z), snapshots: sealedSnapshots)
        shelfJarsNode.addChildNode(jars)
        if let selectedMonthID, !shown.contains(where: { $0.id == selectedMonthID }) {
            self.selectedMonthID = nil
        } else if let selectedMonthID {
            setHighlight(selectedMonthID, on: true, animated: false)  // the rebuilt jar starts unlifted
        }
    }

    /// The month whose shelf jar is under `point` (SwiftUI points, origin top-left, in a view of `size`), in Shelf view.
    func monthID(at point: CGPoint, in size: CGSize) -> String? {
        guard currentView == .shelf, let (from, to) = cameraRay(through: point, in: size) else { return nil }
        let hits = shelfJarsNode.hitTestWithSegment(from: from, to: to, options: [
            SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.closest.rawValue,
            SCNHitTestOption.backFaceCulling.rawValue: false,
        ])
        var node = hits.first?.node
        while let current = node {
            if let name = current.name, name.hasPrefix(JarSceneProps.monthJarPrefix) {
                return String(name.dropFirst(JarSceneProps.monthJarPrefix.count))
            }
            node = current.parent
        }
        return nil
    }

    /// A click in Shelf view: picks the jar under the pointer, or clears the pick when it lands elsewhere.
    func handleShelfClick(at point: CGPoint, in size: CGSize) {
        guard currentView == .shelf, !isRitualActive else { return }
        let id = monthID(at: point, in: size)
        if id != nil { selectedMonthIsOnRight = point.x > size.width / 2 }
        selectMonth(id)
    }

    /// Lifts the chosen jar a little (and settles the previous one back); nil clears the selection.
    func selectMonth(_ id: String?) {
        guard id != selectedMonthID else { return }
        if let previous = selectedMonthID { setHighlight(previous, on: false, animated: true) }
        selectedMonthID = id
        if let id { setHighlight(id, on: true, animated: true) }
    }

    private func setHighlight(_ id: String, on: Bool, animated: Bool) {
        guard let jar = shelfJarsNode.childNode(withName: JarSceneProps.monthJarPrefix + id, recursively: true),
              let slot = jarSlotPosition(jar) else { return }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.28 : 0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeOut)
        jar.simdPosition = slot + SIMD3(0, on ? 0.9 : 0, 0)
        jar.simdScale = SIMD3(repeating: on ? 1.07 : 1)
        SCNTransaction.commit()
    }

    /// The jar's resting spot: the shelf slot it was placed on (its x/z, with the lift taken off y).
    private func jarSlotPosition(_ jar: SCNNode) -> SIMD3<Float>? {
        let p = jar.simdPosition
        return anchors.shelfSlots.min { simd_distance_squared($0, p) < simd_distance_squared($1, p) }
    }

    /// World-space segment from the camera through a view point, for hit testing without the SCNView.
    private func cameraRay(through point: CGPoint, in size: CGSize) -> (SCNVector3, SCNVector3)? {
        guard size.width > 0, size.height > 0, let camera = cameraNode.camera else { return nil }
        let tanHalf = Float(tan(camera.fieldOfView * .pi / 360))  // vertical field of view
        let aspect = Float(size.width / size.height)
        let ndcX = Float(point.x / size.width) * 2 - 1
        let ndcY = 1 - Float(point.y / size.height) * 2
        let world = cameraNode.presentation.simdWorldTransform
        let eye = SIMD3(world.columns.3.x, world.columns.3.y, world.columns.3.z)
        let local = SIMD4(ndcX * tanHalf * aspect, ndcY * tanHalf, -1, 0)
        let direction = simd_normalize(SIMD3((world * local).x, (world * local).y, (world * local).z))
        let far = eye + direction * Float(camera.zFar)
        return (SCNVector3(eye.x, eye.y, eye.z), SCNVector3(far.x, far.y, far.z))
    }

    // MARK: - Seal ritual

    static let ritualZoomDuration: TimeInterval = 1.1
    static let corkPopDuration: TimeInterval = 0.35
    static let starDriftDuration: TimeInterval = 0.8
    static let flightDuration: TimeInterval = 1.6
    static let crossfadeDuration: TimeInterval = 0.35
    static let returnDuration: TimeInterval = 1.1
    /// The sealed jar eases to the shelf jars' size (a 0.72 copy of itself) as it lands.
    static let shelfJarScale = Float(JarLayout.shelfScale)
    /// Sticker: drifts in for `stickerApproach`, presses on for `stickerPress`, settles over `stickerSettle`.
    static let stickerApproach: TimeInterval = 0.16
    static let stickerPress: TimeInterval = 0.14
    static let stickerSettle: TimeInterval = 0.16
    static var stickerDuration: TimeInterval { stickerApproach + stickerPress + stickerSettle }

    var shelfSlotCount: Int { anchors.shelfSlots.count }

    /// Hero close-up: the jar fills most of the frame, with the window and shelf only at the edges. Aimed a little
    /// above the jar's middle so the jar sits low and leaves room for the counter above it.
    private var heroEye: SIMD3<Float> { pivotRestPosition + SIMD3(0, 6.5, 30) }
    private var heroTarget: SIMD3<Float> { pivotRestPosition + SIMD3(0, 2.6, 0) }

    /// Stage 1: takes over the view, glides the camera to the jar close-up and fades in the slowly turning rays.
    /// Returns false (and does nothing) if a ritual is already running or the jar is being held.
    @discardableResult
    func beginSealRitual() -> Bool {
        guard !isRitualActive, !isInspecting else { return false }
        isRitualActive = true
        selectMonth(nil)
        currentView = .desk
        removeFallenItems()

        let rays = JarSceneProps.makeRitualRays()
        let away = simd_normalize(pivotRestPosition - heroEye)
        rays.simdPosition = pivotRestPosition + away * 10  // just behind the jar, as seen from the camera
        scene.rootNode.addChildNode(rays)
        rays.childNode(withName: "rays.disc", recursively: false)?
            .runAction(.repeatForever(.rotateBy(x: 0, y: 0, z: 2 * .pi, duration: 60)))
        rays.runAction(.sequence([.wait(duration: 0.45), .fadeOpacity(to: 0.5, duration: 1.1)]))
        ritualRays = rays

        SCNTransaction.begin()
        SCNTransaction.animationDuration = Self.ritualZoomDuration
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        cameraNode.simdPosition = heroEye
        cameraNode.simdOrientation = Self.lookOrientation(from: heroEye, to: heroTarget)
        SCNTransaction.commit()
        return true
    }

    /// Screen rect of the jar during the ritual (for "click the jar to seal").
    func ritualJarScreenRect(in size: CGSize) -> CGRect? {
        isRitualActive ? jarScreenRect(in: size) : nil
    }

    /// Stage 2: freezes the contents, pops the cork from the desk onto the jar mouth (lift, swing level, drop snug
    /// with a tiny settle), bursts matte stars off the rim as it lands, and fades the rays away.
    func sealJarWithCork() {
        guard isRitualActive else { return }
        freezeContents()
        tuckContentsUnderCork()
        if let rays = ritualRays {
            rays.runAction(.sequence([.fadeOut(duration: 0.5), .removeFromParentNode()]))
            ritualRays = nil
        }

        let sealed = SCNVector3(corkSealedTransform.m41, corkSealedTransform.m42, corkSealedTransform.m43)
        let above = SCNVector3(sealed.x, sealed.y + 4.5, sealed.z)  // a short hop that stays in the close-up
        let lift = SCNAction.group([.move(to: above, duration: Self.corkPopDuration * 0.5),
                                    .rotateTo(x: 0, y: 0, z: 0, duration: Self.corkPopDuration * 0.5, usesShortestUnitArc: true)])
        lift.timingMode = .easeOut
        let drop = SCNAction.move(to: sealed, duration: Self.corkPopDuration * 0.34)
        drop.timingMode = .easeIn
        let settleUp = SCNAction.move(by: SCNVector3(0, 0.35, 0), duration: Self.corkPopDuration * 0.08)
        settleUp.timingMode = .easeOut
        let settleDown = SCNAction.move(to: sealed, duration: Self.corkPopDuration * 0.08)
        settleDown.timingMode = .easeIn
        corkLidNode.runAction(.sequence([lift, drop, settleUp, settleDown]))

        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.corkPopDuration * 0.84))
            self?.burstSealStars()
        }
    }

    /// Physics off and item bodies detached, so the contents ride the jar rigidly from here on. Keepsakes over the
    /// jar's footprint stay with it, even piled above the rim (the tuck brings those down); any that tumbled out
    /// onto the desk fade away, since with physics paused they'd otherwise hang in the air as the jar leaves.
    private func freezeContents() {
        scene.physicsWorld.speed = 0
        let center = SIMD2<Float>(jarBase.x, jarBase.z)
        for item in items {
            let world = item.node.presentation.simdWorldTransform
            item.node.physicsBody = nil
            item.node.simdWorldTransform = world
            let position = SIMD3(world.columns.3.x, world.columns.3.y, world.columns.3.z)
            let radial = simd_length(SIMD2(position.x, position.z) - center)
            let insideFootprint = item.node.parent === jarPivotNode
                && radial < Float(JarLayout.innerRadius) + 1.5 && position.y > floorY - 0.5
            if !insideFootprint {
                item.node.runAction(.sequence([.fadeOut(duration: 0.3), .removeFromParentNode()]))
            }
        }
    }

    /// Seated cork's underside in pivot coordinates, less a small margin so nothing touches it.
    static let corkClearanceMargin: Float = 0.3
    /// Smallest the contents may be tucked to.
    static let minimumTuckScale: Float = 0.55
    @ObservationIgnored private var contentsNode: SCNNode?

    var corkBottomClearanceY: Float {
        Float(JarLayout.sealedCorkY - JarLayout.corkHeight / 2 - JarLayout.height / 2) - Self.corkClearanceMargin
    }
    private var jarFloorY: Float { Float(JarLayout.baseThickness - JarLayout.height / 2) }

    /// Highest point of the keepsakes in pivot coordinates (from their bounding boxes, so it errs high).
    func pileTopInJar() -> Float? {
        var top: Float?
        let toPivot = jarPivotNode.presentation.simdWorldTransform.inverse
        for item in items where item.node.parent != nil && item.node.parent !== scene.rootNode {
            let (lo, hi) = item.node.boundingBox
            let world = item.node.presentation.simdWorldTransform
            for x in [lo.x, hi.x] { for y in [lo.y, hi.y] { for z in [lo.z, hi.z] {
                let p = toPivot * world * SIMD4(Float(x), Float(y), Float(z), 1)
                top = max(top ?? p.y, p.y)
            }}}
        }
        return top
    }

    /// If the pile reaches the seated cork, it shrinks to fit beneath it: every keepsake goes into one container
    /// anchored on the jar floor at the axis, which scales down uniformly (so they stay grounded and draw in from
    /// the glass) over the cork's own seating time. No physics involved; the contents are frozen.
    private func tuckContentsUnderCork() {
        let keepsakes = items.map(\.node).filter { $0.parent === jarPivotNode }
        guard !keepsakes.isEmpty else { return }
        let container = SCNNode()
        container.name = "jarContents"
        container.simdPosition = SIMD3(0, jarFloorY, 0)
        jarPivotNode.addChildNode(container)
        for node in keepsakes {
            let world = node.simdWorldTransform
            node.removeFromParentNode()
            container.addChildNode(node)
            node.simdWorldTransform = world
        }
        contentsNode = container

        guard let pileTop = pileTopInJar(), pileTop > corkBottomClearanceY else { return }
        let scale = max(Self.minimumTuckScale, (corkBottomClearanceY - jarFloorY) / (pileTop - jarFloorY))
        let tuck = SCNAction.scale(to: CGFloat(scale), duration: Self.corkPopDuration)
        tuck.timingMode = .easeOut
        container.runAction(tuck)
        logger.info("Tucked an overfilled jar to \(scale, format: .fixed(precision: 2))× under the cork.")
    }

    /// 12 small matte stars in honey, cream and terracotta, thrown outward from the rim; they drift up and fade.
    private func burstSealStars() {
        let colors = [JarSceneProps.srgb(0xE2B464), JarSceneProps.srgb(0xF2E6CF), GrainPalette.terracotta]
        let count = 12
        let rimHeight = rimY + Float(JarLayout.corkHeight) * 0.6
        for index in 0..<count {
            let star = JarSceneProps.makeMatteStar(color: colors[index % colors.count], radius: CGFloat.random(in: 0.55...0.85))
            let angle = Float(index) / Float(count) * 2 * .pi + Float.random(in: -0.18...0.18)
            let outward = SIMD3(cos(angle), 0, sin(angle))
            let start = SIMD3(jarBase.x, rimHeight, jarBase.z) + outward * Float(JarLayout.corkRadius + 0.6)
            let end = start + outward * Float.random(in: 5...8.5) + SIMD3(0, Float.random(in: 2.5...6), 0)
            star.simdPosition = start
            star.simdScale = SIMD3(repeating: 0.35)
            star.simdEulerAngles = SIMD3(Float.random(in: -0.6...0.6), Float.random(in: 0...(2 * .pi)), Float.random(in: -0.6...0.6))
            scene.rootNode.addChildNode(star)
            let fly = SCNAction.move(to: SCNVector3(end.x, end.y, end.z), duration: Self.starDriftDuration)
            fly.timingMode = .easeOut
            let grow = SCNAction.scale(to: 1, duration: 0.18)
            grow.timingMode = .easeOut
            let spin = SCNAction.rotateBy(x: CGFloat.random(in: -2...2), y: CGFloat.random(in: -3...3), z: CGFloat.random(in: -2...2),
                                          duration: Self.starDriftDuration)
            let fade = SCNAction.sequence([.wait(duration: Self.starDriftDuration * 0.35), .fadeOut(duration: Self.starDriftDuration * 0.65)])
            star.runAction(.sequence([.group([fly, grow, spin, fade]), .removeFromParentNode()]))
        }
    }

    /// Stage 2b: the month's kraft label is slapped onto the front of the glass like a sticker. It drifts in
    /// from just in front of the jar, a little large and tilted, presses flat onto the glass with a tiny squash,
    /// and settles. It rides with the jar from then on.
    func applyMonthSticker(_ month: String) {
        guard isRitualActive else { return }
        jarPivotNode.childNode(withName: "ritual.sticker", recursively: false)?.removeFromParentNode()
        let radius = Float(JarLayout.outerRadius + 0.05)
        let labelY = Float(JarLayout.labelY - JarLayout.height / 2)  // pivot coordinates: origin at the jar's middle

        // The holder's origin is the label's center on the glass, so it can tilt and squash about that point.
        let holder = SCNNode()
        holder.name = "ritual.sticker"
        let label = JarSceneProps.makeMonthLabel(month)
        label.simdPosition = SIMD3(0, 0, -radius)
        holder.addChildNode(label)
        holder.castsShadow = false
        label.castsShadow = false

        let onGlass = SIMD3<Float>(0, labelY, radius)
        holder.simdPosition = onGlass + SIMD3(0, 1.6, 6)
        holder.simdScale = SIMD3(repeating: 1.22)
        holder.simdEulerAngles = SIMD3(-0.32, 0.18, -0.2)
        holder.opacity = 0
        jarPivotNode.addChildNode(holder)

        let pressDuration = Self.stickerPress, settleDuration = Self.stickerSettle  // plain values for the render-thread blocks
        let approach = SCNAction.group([
            .fadeIn(duration: Self.stickerApproach * 0.6),
            .move(to: SCNVector3(onGlass + SIMD3(0, 0.5, 2.2)), duration: Self.stickerApproach),
            .rotateTo(x: -0.12, y: 0.06, z: -0.07, duration: Self.stickerApproach, usesShortestUnitArc: true),
            .scale(to: 1.1, duration: Self.stickerApproach),
        ])
        approach.timingMode = .easeOut
        let press = SCNAction.group([
            .move(to: SCNVector3(onGlass), duration: Self.stickerPress),
            .rotateTo(x: 0, y: 0, z: 0, duration: Self.stickerPress, usesShortestUnitArc: true),
            .customAction(duration: Self.stickerPress) { node, elapsed in
                // Flattens onto the glass: a slight squash (wider, shorter) right at contact.
                let t = Float(elapsed / CGFloat(pressDuration))
                let s = 1.1 - 0.1 * t
                node.simdScale = SIMD3(s * (1 + 0.04 * t), s * (1 - 0.05 * t), s)
            },
        ])
        press.timingMode = .easeIn
        let settle = SCNAction.customAction(duration: settleDuration) { node, elapsed in
            let t = Float(elapsed / CGFloat(settleDuration))
            let ease = t * t * (3 - 2 * t)
            node.simdScale = SIMD3(1 + 0.04 * (1 - ease), 1 - 0.05 * (1 - ease), 1)
        }
        holder.runAction(.sequence([approach, press, settle, .run { node in node.simdScale = SIMD3(repeating: 1) }]))
    }

    /// Stage 3: the sealed jar (glass, contents and cork as one) floats up along an arc to the shelf slot, shrinking
    /// to shelf size, while the camera follows it and settles into the Shelf framing. Precomputed keyframes, so the
    /// motion runs on SceneKit's render clock. The jar's contents leave the active jar's item list here.
    func flyJarToShelf(slotIndex: Int) {
        guard isRitualActive, !anchors.shelfSlots.isEmpty else { return }
        let slot = anchors.shelfSlots[min(max(slotIndex, 0), anchors.shelfSlots.count - 1)]

        // Cork rides on the jar.
        let corkWorld = corkLidNode.presentation.worldTransform
        corkLidNode.removeAllActions()
        corkBody = corkLidNode.physicsBody
        corkLidNode.physicsBody = nil
        corkLidNode.removeFromParentNode()
        jarPivotNode.addChildNode(corkLidNode)
        corkLidNode.transform = jarPivotNode.convertTransform(corkWorld, from: nil)

        // Lit like the shelf jars from takeoff (shelf fill, no real-time shadow), so it looks the same on landing as
        // the copy that replaces it.
        flightLighting = []
        jarPivotNode.enumerateHierarchy { node, _ in
            flightLighting.append((node, node.categoryBitMask, node.castsShadow))
            node.categoryBitMask |= JarSceneProps.shelfLightCategory
            node.castsShadow = false
        }

        // The contents are archived with the month: the active jar is logically empty from now on.
        sealedItemNodes = items.map(\.node)
        items.removeAll()
        heldBodies.removeAll()
        itemCount = 0
        contentsChanged(settling: false)

        let start = jarPivotNode.presentation.simdPosition
        let scale = Self.shelfJarScale
        // Turn on the way so the sticker faces the Shelf view, like the other jars' labels.
        let eye = CameraView.shelf.position
        let yaw = Float(JarSceneProps.labelYaw(at: slot, facing: SIMD2(eye.x, eye.z)))
        let startTurn = jarPivotNode.presentation.simdOrientation
        let endTurn = simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0))
        let end = slot + SIMD3(0, Float(JarLayout.height) / 2 * scale, 0)
        let control = (start + end) / 2 + SIMD3(0, 24, 6)  // up and a little toward the room, clear of the shelf
        let camStart = cameraNode.presentation.simdPosition
        let camEnd = CameraView.shelf.position
        let camStartTarget = heroTarget
        let samples = 96

        var jarPositions: [NSValue] = [], jarScales: [NSValue] = [], jarTurns: [NSValue] = []
        var camPositions: [NSValue] = [], camOrientations: [NSValue] = []
        var previous: simd_quatf?
        for i in 0...samples {
            let t = Float(i) / Float(samples)
            let e = t * t * (3 - 2 * t)  // ease in-out
            let u = 1 - e
            let p = u * u * start + 2 * u * e * control + e * e * end
            let s = 1 + (scale - 1) * e
            jarPositions.append(NSValue(scnVector3: SCNVector3(p.x, p.y, p.z)))
            jarScales.append(NSValue(scnVector3: SCNVector3(s, s, s)))
            let turn = simd_slerp(startTurn, endTurn, e)
            jarTurns.append(NSValue(scnVector4: SCNVector4(turn.imag.x, turn.imag.y, turn.imag.z, turn.real)))

            // The camera eases from the close-up to the Shelf view while watching the jar, then hands off to the
            // Shelf view's own target over the last stretch.
            let eye = camStart + (camEnd - camStart) * e
            let jarLook = p + (camStartTarget - start) * u
            let blend = max(0, min(1, (e - 0.55) / 0.45))
            let settle = blend * blend * (3 - 2 * blend)
            let target = jarLook + (CameraView.shelf.target - jarLook) * settle
            var q = Self.lookOrientation(from: eye, to: target)
            if let previous, simd_dot(previous.vector, q.vector) < 0 { q = simd_quatf(vector: -q.vector) }
            previous = q
            camPositions.append(NSValue(scnVector3: SCNVector3(eye.x, eye.y, eye.z)))
            camOrientations.append(NSValue(scnVector4: SCNVector4(q.imag.x, q.imag.y, q.imag.z, q.real)))
        }

        // Model values jump to the end; the keyframes play from the start on top of them.
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        jarPivotNode.simdPosition = end
        jarPivotNode.simdScale = SIMD3(repeating: scale)
        jarPivotNode.simdOrientation = endTurn
        cameraNode.simdPosition = camEnd
        cameraNode.simdOrientation = Self.lookOrientation(from: camEnd, to: CameraView.shelf.target)
        SCNTransaction.commit()
        func keyframes(_ keyPath: String, _ values: [NSValue]) -> SCNAnimation {
            let animation = CAKeyframeAnimation(keyPath: keyPath)
            animation.values = values
            animation.duration = Self.flightDuration
            animation.calculationMode = .linear
            animation.timingFunction = CAMediaTimingFunction(name: .linear)
            return SCNAnimation(caAnimation: animation)
        }
        jarPivotNode.addAnimation(keyframes("position", jarPositions), forKey: "ritual.flight.position")
        jarPivotNode.addAnimation(keyframes("scale", jarScales), forKey: "ritual.flight.scale")
        jarPivotNode.addAnimation(keyframes("orientation", jarTurns), forKey: "ritual.flight.orientation")
        cameraNode.addAnimation(keyframes("position", camPositions), forKey: "ritual.camera.position")
        cameraNode.addAnimation(keyframes("orientation", camOrientations), forKey: "ritual.camera.orientation")
    }

    /// Stage 4a: right after the month is archived, the landed jar becomes that month's shelf jar: a copy of it,
    /// exactly where it stands (real keepsakes, cork and sticker), replaces the generated jar for this session,
    /// and the flying original vanishes in the same frame, so nothing visibly changes.
    func revealSealedMonth(_ id: String) {
        guard let shelfJar = shelfJarsNode.childNode(withName: JarSceneProps.monthJarPrefix + id, recursively: true) else {
            jarPivotNode.runAction(.fadeOut(duration: Self.crossfadeDuration))
            return
        }
        let snapshot = jarPivotNode.clone()
        snapshot.name = "sealedJar"
        snapshot.removeAllAnimations()
        snapshot.enumerateHierarchy { node, _ in
            node.physicsBody = nil
            node.removeAllActions()
            node.castsShadow = false
            node.categoryBitMask |= JarSceneProps.shelfLightCategory
            if let name = node.name, name.hasPrefix("jarItem.") { node.name = "sealedItem" + name.dropFirst("jarItem".count) }
        }
        snapshot.transform = shelfJar.convertTransform(jarPivotNode.worldTransform, from: nil)
        snapshot.opacity = 1
        shelfJar.childNodes.forEach { $0.removeFromParentNode() }
        shelfJar.addChildNode(snapshot)
        sealedSnapshots[id] = snapshot
        jarPivotNode.opacity = 0
    }

    /// Stage 4b: a fresh, empty desk jar with its cork back on the desk, physics on again, and the camera gliding
    /// home to the Desk view. Call `endSealRitual()` once the glide has finished.
    func finishSealRitual() {
        for node in sealedItemNodes {
            node.removeAllActions()
            node.removeFromParentNode()
        }
        sealedItemNodes = []
        contentsNode?.removeFromParentNode()
        contentsNode = nil

        jarPivotNode.removeAllAnimations()
        jarPivotNode.removeAllActions()
        jarPivotNode.childNode(withName: "ritual.sticker", recursively: false)?.removeFromParentNode()
        for entry in flightLighting {
            entry.node.categoryBitMask = entry.mask
            entry.node.castsShadow = entry.castsShadow
        }
        flightLighting = []
        corkLidNode.removeFromParentNode()
        corkLidNode.transform = corkRestingTransform
        corkLidNode.physicsBody = corkBody
        corkBody = nil
        scene.rootNode.addChildNode(corkLidNode)
        corkLidNode.physicsBody?.resetTransform()

        jarPivotNode.simdPosition = pivotRestPosition
        jarPivotNode.simdScale = SIMD3(repeating: 1)
        jarPivotNode.simdEulerAngles = .zero
        jarPivotNode.enumerateChildNodes { node, _ in node.physicsBody?.resetTransform() }
        scene.physicsWorld.speed = 1

        // Both fade in at the desk while the camera travels back to it.
        for node in [jarPivotNode, corkLidNode] {
            node.opacity = 0
            node.runAction(.sequence([.wait(duration: Self.returnDuration * 0.35), .fadeIn(duration: Self.returnDuration * 0.6)]))
        }

        cameraNode.removeAllAnimations()
        let desk = CameraView.desk
        SCNTransaction.begin()
        SCNTransaction.animationDuration = Self.returnDuration
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        cameraNode.simdPosition = desk.position
        cameraNode.simdOrientation = Self.lookOrientation(from: desk.position, to: desk.target)
        SCNTransaction.commit()
        currentView = .desk
    }

    func endSealRitual() {
        isRitualActive = false
    }

    // MARK: - Jar inspection

    static let inspectPitchLimit: Float = 18 * .pi / 180
    /// Lifted while held so an 18° tilt clears the coaster.
    static let inspectLift: Float = 3.5

    /// Picks the jar up: pauses physics so the contents ride along rigidly, and hands items that already
    /// spilled out of the jar back to the room so they don't swing with it.
    func beginInspecting() {
        guard currentView == .desk, !isInspecting, !isRitualActive else { return }
        isInspecting = true
        inspectionToken += 1
        scene.physicsWorld.speed = 0
        releaseSpilledItems()
        for item in items where item.node.parent === jarPivotNode {
            guard let body = item.node.physicsBody else { continue }
            item.node.simdWorldTransform = item.node.presentation.simdWorldTransform
            item.node.physicsBody = nil
            heldBodies.append((item.node, body))
        }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.18
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeOut)
        jarPivotNode.simdPosition = pivotRestPosition + SIMD3(0, Self.inspectLift, 0)
        SCNTransaction.commit()
    }

    /// Drag translation in points → yaw (unlimited) and pitch (clamped to ±18°).
    func updateInspection(translation: CGSize) {
        guard isInspecting else { return }
        let yaw = Float(translation.width) * 0.6 * .pi / 180
        let pitch = min(max(Float(translation.height) * 0.3 * .pi / 180, -Self.inspectPitchLimit), Self.inspectPitchLimit)
        jarPivotNode.simdEulerAngles = SIMD3(pitch, yaw, 0)
    }

    /// Springs the jar back upright, sets it down, then resumes physics.
    func endInspecting() {
        guard isInspecting else { return }
        // Drop whole turns first (visually identical) so the spring never unwinds several revolutions.
        var angles = jarPivotNode.simdEulerAngles
        angles.y = remainderf(angles.y, 2 * .pi)
        jarPivotNode.simdEulerAngles = angles

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.45
        // Slight overshoot for a springy settle.
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.4, 0.64, 1)
        jarPivotNode.simdEulerAngles = .zero
        SCNTransaction.commit()

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.45
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeOut)
        jarPivotNode.simdPosition = pivotRestPosition
        SCNTransaction.commit()

        // Resume on a timer rather than the transaction's completion block, so physics can never stay paused
        // if a callback is missed. The token ignores this resume if the jar was grabbed again meanwhile.
        let token = inspectionToken
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(470))
            self?.finishInspecting(token: token)
        }
    }

    private func finishInspecting(token: Int) {
        guard isInspecting, token == inspectionToken else { return }
        isInspecting = false
        // The pivot is back at rest, so each item is exactly where physics left it; hand the bodies back at rest.
        for (node, body) in heldBodies where node.parent != nil {
            body.velocity = SCNVector3Zero
            body.angularVelocity = SCNVector4Zero
            node.physicsBody = body
        }
        heldBodies.removeAll()
        scene.physicsWorld.speed = 1
        contentsChanged(settling: true)  // the contents may have shifted while held
    }

    private func releaseSpilledItems() {
        let center = SIMD2<Float>(jarBase.x, jarBase.z)
        // Items still growing (no body yet) hover over the mouth and stay with the jar.
        for item in items where item.node.parent === jarPivotNode && item.node.physicsBody != nil {
            let world = item.node.presentation.simdWorldTransform
            let position = SIMD3(world.columns.3.x, world.columns.3.y, world.columns.3.z)
            let radial = simd_length(SIMD2(position.x, position.z) - center)
            let outside = radial > Float(JarLayout.innerRadius) || position.y < floorY - 0.5
                || position.y > rimY + item.radius
            guard outside else { continue }
            item.node.removeFromParentNode()
            item.node.simdTransform = world
            scene.rootNode.addChildNode(item.node)
        }
    }

    /// Screen-space bounds of the jar in desk view, for starting a drag only when it begins on the jar.
    /// `size` is the SceneView's size in points (origin top-left).
    func jarScreenRect(in size: CGSize) -> CGRect? {
        guard currentView == .desk, size.width > 0, size.height > 0, let camera = cameraNode.camera else { return nil }
        let view = cameraNode.presentation.simdWorldTransform.inverse
        let tanHalf = Float(tan(camera.fieldOfView * .pi / 360))
        let aspect = Float(size.width / size.height)
        let r = Float(JarLayout.outerRadius)
        let c = pivotRestPosition
        let halfHeight = Float(JarLayout.height / 2)
        var minPoint = CGPoint(x: CGFloat.infinity, y: .infinity)
        var maxPoint = CGPoint(x: -CGFloat.infinity, y: -.infinity)
        for dx in [-r, r] { for dy in [-halfHeight, halfHeight] { for dz in [-r, r] {
            let q = view * SIMD4(c.x + dx, c.y + dy, c.z + dz, 1)
            guard q.z < 0 else { return nil }
            let x = CGFloat((q.x / -q.z) / (tanHalf * aspect))
            let y = CGFloat((q.y / -q.z) / tanHalf)
            let point = CGPoint(x: (x + 1) / 2 * size.width, y: (1 - y) / 2 * size.height)
            minPoint = CGPoint(x: min(minPoint.x, point.x), y: min(minPoint.y, point.y))
            maxPoint = CGPoint(x: max(maxPoint.x, point.x), y: max(maxPoint.y, point.y))
        }}}
        return CGRect(x: minPoint.x, y: minPoint.y, width: maxPoint.x - minPoint.x, height: maxPoint.y - minPoint.y)
            .insetBy(dx: -12, dy: -12)
    }

    // MARK: - Contact sounds

    /// Impact speeds (cm/s) that shape the sounds. Below `minimum` it's settling or jitter and stays silent; light
    /// hits tink, hard ones thud. Heavier keepsakes thud sooner (speed is weighted by √(mass / 0.15 kg)), and the
    /// glass takes a harder hit to thud, so the jar mostly rings.
    static let contactMinimumSpeed: Float = 40
    static let thudSpeed: Float = 170
    static let glassThudSpeed: Float = 230

    private struct MotionSample {
        var position: SIMD3<Float>
        var time: CFTimeInterval
        /// Fastest speed seen over the last ~0.1 s: the speed just before an impact, which the impact itself ends.
        var peakSpeed: Float
        var peakTime: CFTimeInterval
    }
    @ObservationIgnored private var motion: [String: MotionSample] = [:]
    @ObservationIgnored private var motionTrackingRunning = false

    /// Tracks every keepsake's on-screen speed ~60× a second. SceneKit doesn't report body velocities or useful
    /// impulses at contact time, so the impact strength comes from here.
    private func startMotionTracking() {
        guard !motionTrackingRunning else { return }
        motionTrackingRunning = true
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .milliseconds(16))
                guard let self else { return }
                self.sampleMotion()
            }
        }
    }

    private func sampleMotion() {
        let now = CACurrentMediaTime()
        var next: [String: MotionSample] = [:]
        next.reserveCapacity(items.count)
        for item in items where item.node.physicsBody != nil {
            guard let name = item.node.name else { continue }
            let position = item.node.presentation.simdWorldPosition
            var sample = motion[name] ?? MotionSample(position: position, time: now, peakSpeed: 0, peakTime: now)
            let dt = Float(now - sample.time)
            if dt > 0.004 {
                let speed = simd_distance(position, sample.position) / dt
                if speed >= sample.peakSpeed || now - sample.peakTime > 0.1 {
                    sample.peakSpeed = speed
                    sample.peakTime = now
                }
                sample.position = position
                sample.time = now
            }
            next[name] = sample
        }
        motion = next
    }

    /// Called on the main actor when a keepsake touches something.
    fileprivate func contactBegan(_ nameA: String?, _ nameB: String?) {
        guard !isRitualActive, !isInspecting, scene.physicsWorld.speed > 0 else { return }
        let itemPrefix = "jarItem."
        let aIsItem = nameA?.hasPrefix(itemPrefix) == true, bIsItem = nameB?.hasPrefix(itemPrefix) == true
        guard aIsItem || bIsItem else { return }  // only keepsakes make sounds
        // The faster of the two keepsakes is the one doing the hitting.
        let candidates = [aIsItem ? nameA : nil, bIsItem ? nameB : nil].compactMap { $0 }
        guard let source = candidates.max(by: { (motion[$0]?.peakSpeed ?? 0) < (motion[$1]?.peakSpeed ?? 0) }),
              let sample = motion[source] else { return }
        let speed = sample.peakSpeed
        guard speed >= Self.contactMinimumSpeed else { return }
        motion[source]?.peakSpeed = 0  // spent: the same hit can't sound twice

        let other = source == nameA ? nameB : nameA
        let againstGlass = other == "jar"
        let mass = items.first { $0.node.name == source }.flatMap { prototypes[$0.kind]?.item.mass } ?? 0.15
        let weighted = speed * Float((mass / 0.15).squareRoot())
        let sounds = SoundManager.shared
        if weighted >= (againstGlass ? Self.glassThudSpeed : Self.thudSpeed) {
            sounds.playImpact(.thud, source: source, speed: weighted, fullVolumeSpeed: 520, minimumSpeed: Self.contactMinimumSpeed, maxVolume: 0.7)
            onContactSound?(.thud, speed)
        } else {
            sounds.playImpact(.tink, source: source, speed: speed, fullVolumeSpeed: Self.thudSpeed * 1.1,
                              minimumSpeed: Self.contactMinimumSpeed, maxVolume: againstGlass ? 0.5 : 0.38)
            onContactSound?(.tink, speed)
        }
    }

    // MARK: - Jitter watchdog

    /// A crowded pile can trap bodies in tiny contact fights: they twitch forever instead of sleeping. Several times
    /// a second this looks for items that keep moving but go nowhere, then calms them, more firmly each time:
    /// velocities cleared and damping raised. An item that later really travels (pushed by a new drop, or tipped
    /// out) gets its normal damping back so it falls naturally.
    private struct JitterTrack {
        var positions: [SIMD3<Float>] = []
        var orientations: [simd_quatf] = []
        var level = 0
    }

    static let jitterSampleInterval: Duration = .milliseconds(200)
    /// Samples per judgement window (8 × 0.2 s = 1.6 s).
    static let jitterWindow = 8
    /// Damping per calm level: level 0 is the item's normal body.
    private static let calmDamping: [(linear: CGFloat, angular: CGFloat)] = [(0.08, 0.35), (0.6, 0.85), (0.9, 0.97), (0.98, 0.995)]

    /// Off only for measuring the raw physics in tests.
    static var jitterWatchEnabled = true

    private func startJitterWatch() {
        guard Self.jitterWatchEnabled, !jitterWatchRunning else { return }
        jitterWatchRunning = true
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: Self.jitterSampleInterval)
                guard let self else { return }  // held only for the sample, never across the sleep
                self.sampleJitter()
            }
        }
    }

    private func sampleJitter() {
        let live = Set(items.map(\.id))
        jitterTracks = jitterTracks.filter { live.contains($0.key) }
        guard scene.physicsWorld.speed > 0, !isInspecting, !isRitualActive else { return }
        for item in items {
            guard let body = item.node.physicsBody, item.node.parent === jarPivotNode,
                  item.spawnedAt.duration(to: .now) > .seconds(1.5) else { continue }
            var track = jitterTracks[item.id] ?? JitterTrack()
            let presented = item.node.presentation
            track.positions.append(presented.simdWorldPosition)
            track.orientations.append(presented.simdWorldOrientation)
            if track.positions.count > Self.jitterWindow {
                track.positions.removeFirst()
                track.orientations.removeFirst()
            }
            defer { jitterTracks[item.id] = track }
            guard track.positions.count == Self.jitterWindow else { continue }

            var path: Float = 0, turning: Float = 0
            for i in 1..<track.positions.count {
                path += simd_distance(track.positions[i], track.positions[i - 1])
                turning += Self.angle(between: track.orientations[i], and: track.orientations[i - 1])
            }
            let net = simd_distance(track.positions.last!, track.positions.first!)
            let netTurn = Self.angle(between: track.orientations.last!, and: track.orientations.first!)

            if net > 3 {
                // Really on the move: let it fall like a normal item again.
                if track.level > 0 { track.level = 0; Self.applyCalm(0, to: body) }
                continue
            }
            let moving = path > 0.2 || turning > 0.12
            let goingNowhere = net < max(0.6, path * 0.35) && netTurn < max(0.1, turning * 0.35)
            guard moving, goingNowhere, !body.isResting else { continue }

            track.level = min(track.level + 1, Self.calmDamping.count - 1)
            body.velocity = SCNVector3Zero
            body.angularVelocity = SCNVector4Zero
            Self.applyCalm(track.level, to: body)
            track.positions.removeAll()  // judge the calmed body afresh
            track.orientations.removeAll()
            logger.debug("Calmed a jittering \(item.kind.rawValue) (level \(track.level)).")
        }
    }

    private static func applyCalm(_ level: Int, to body: SCNPhysicsBody) {
        let damping = calmDamping[level]
        body.damping = damping.linear
        body.angularDamping = damping.angular
    }

    private static func angle(between a: simd_quatf, and b: simd_quatf) -> Float {
        let dot = min(1, abs(simd_dot(a.vector, b.vector)))
        return 2 * acos(dot)
    }

    private func makeBody(for prototype: ItemPrototype) -> SCNPhysicsBody {
        let body = SCNPhysicsBody(type: .dynamic, shape: prototype.physicsShape)
        body.mass = prototype.item.mass
        body.friction = 0.7
        body.restitution = 0.15
        body.damping = 0.08
        body.angularDamping = 0.35
        body.allowsResting = true
        body.contactTestBitMask = Int(bitPattern: SCNPhysicsCollisionCategory.all.rawValue)  // report contacts, for the impact sounds
        // Continuous collision detection kicks in once an item moves more than its thinnest half-extent per step.
        body.continuousCollisionDetectionThreshold = CGFloat(prototype.smallestHalfExtent)
        body.angularVelocity = SCNVector4(
            CGFloat.random(in: -1...1), CGFloat.random(in: -1...1), CGFloat.random(in: -1...1),
            CGFloat.random(in: 0.5...3))
        return body
    }

    /// Anything that bounced off the desk entirely is removed so it doesn't simulate forever.
    private func removeFallenItems() {
        let floor = Float(JarLayout.deskTopY) - 60
        let before = items.count
        items.removeAll { item in
            guard item.node.presentation.simdWorldPosition.y < floor else { return false }
            item.node.removeFromParentNode()
            return true
        }
        if items.count != before {
            itemCount = items.count
            contentsChanged(settling: false)
        }
    }

    private struct DroppedItem {
        let id: UUID
        let kind: JarItem
        let node: SCNNode
        let radius: Float
        let spawnHeight: Float
        let spawnedAt: ContinuousClock.Instant

        /// Highest point of the item's bounding sphere. The presentation tree only reflects a new node after
        /// the next frame commits, so very fresh items (e.g. key auto-repeat) report their spawn height instead.
        func currentTop() -> Float {
            let presented = node.presentation.simdWorldPosition.y
            if spawnedAt.duration(to: .now) < .milliseconds(150) {
                return max(presented, spawnHeight) + radius
            }
            return presented + radius
        }
    }

    private static func randomOrientation() -> simd_quatf {
        var axis = SIMD3<Float>(.random(in: -1...1), .random(in: -1...1), .random(in: -1...1))
        if simd_length(axis) < 0.01 { axis = SIMD3(0, 1, 0) }
        return simd_quatf(angle: .random(in: 0..<(2 * .pi)), axis: simd_normalize(axis))
    }

    // MARK: - World

    private func configureWorld() {
        scene.physicsWorld.gravity = SCNVector3(0, -980, 0)  // cm/s²
        // 240 Hz substeps keep ~2.5 m/s impacts under 1.1 cm per step against 3 cm walls.
        scene.physicsWorld.timeStep = 1.0 / 240.0

        scene.background.contents = NSColor(srgbRed: 0.16, green: 0.12, blue: 0.10, alpha: 1)
        scene.lightingEnvironment.contents = ProceduralTextures.lightingEnvironment()
        // Kept low so the window and fill lights shape the room; the IBL mostly feeds the glass reflections.
        scene.lightingEnvironment.intensity = 0.35
    }

    // MARK: - Cork lid

    /// Leaning toward the jar at `rest` (x, z), tilted 25° so its jar-side edge is up, and raised so its low
    /// rim sits on the desk. The anchor gives the spot; the height follows from the tilt, because the
    /// anchor's own height (3 cm) would sink a 25°-tilted 15 cm cork about 1.3 cm into the tabletop.
    private static func corkResting(at rest: SIMD3<Float>) -> SCNMatrix4 {
        let tilt = JarLayout.corkTilt
        let drop = JarLayout.corkRadius * sin(tilt) + JarLayout.corkHeight / 2 * cos(tilt)
        let placement = SCNNode()
        placement.position = SCNVector3(CGFloat(rest.x), JarLayout.deskTopY + drop, CGFloat(rest.z))
        placement.eulerAngles.z = -tilt
        return placement.transform
    }

    // MARK: - Lights

    private func addLights() {
        // Real-time lights only shape the jar, cork and keepsakes; the room's light is baked. They match the
        // bake: cool winter daylight from behind-left through the window, warm fill from the front right.
        // Directional, because PBR spot and omni lights fall off with distance and are nearly spent at desk
        // scale in centimeters. The baked walls don't cast shadows, so it reaches the desk.
        let window = SCNLight()
        window.type = .directional
        window.color = NSColor(srgbRed: 0.78, green: 0.86, blue: 1.0, alpha: 1)
        window.intensity = 850
        window.castsShadow = true
        window.automaticallyAdjustsShadowProjection = false
        window.orthographicScale = 70
        window.zNear = 1
        window.zFar = 400
        window.shadowMapSize = CGSize(width: 2048, height: 2048)
        window.shadowSampleCount = 24
        window.shadowRadius = 5  // soft edges, like the baked shadows
        window.shadowColor = NSColor(white: 0, alpha: 0.28)  // light, to blend with the baked coaster shadow
        // Deferred: shadows are applied as a screen-space pass, so they also darken the unlit baked desk (which
        // ignores lights). Only the active jar's cork and keepsakes cast them; the shelf props don't, so
        // nothing throws stray shadows onto the baked walls.
        window.shadowMode = .deferred
        // Only the node's orientation affects lighting; its position anchors the shadow frustum.
        addLight(window, named: "light.window", at: SCNVector3(-0.3 * JarLayout.m, 0.5 * JarLayout.m, -0.5 * JarLayout.m),
                 lookingAt: SCNVector3(0, 0, 0))

        // Warm indoor fill from the front right for cozy contrast with the cool window, matched to the lifted
        // bake: 3600 K and 25% brighter than before so the jar, items and month jars sit in the room.
        let fill = SCNLight()
        fill.type = .spot
        fill.color = NSColor.white
        fill.temperature = 3600
        fill.intensity = 17_500  // Lumens; high because PBR spots fall off over the ~75 cm throw.
        fill.spotInnerAngle = 25
        fill.spotOuterAngle = 70
        addLight(fill, named: "light.fill", at: SCNVector3(45, 40, 50), lookingAt: SCNVector3(0, 8, -5))

        addShelfFill()
    }

    /// Warm fill for the shelf jars only (via `categoryBitMask`): a wide spot from the top-left, the same side
    /// as the window, aimed into the L-shelf corner. Its cone is strongest in the corner, which evens out the
    /// otherwise steady fall-off from the left end of the shelf toward the corner. Casts no shadows, so
    /// nothing reappears on the walls, and never touches the desk jar.
    static let shelfFillIntensity: CGFloat = 13_200  // soft: keeps a light-to-dark wrap on the glass and corks
    static let shelfFillPosition = SCNVector3(-4, 66, 44)
    static let shelfFillTarget = SCNVector3(66, 30, -10)

    private func addShelfFill() {
        let light = SCNLight()
        light.type = .spot
        light.color = NSColor.white
        light.temperature = 3500
        light.intensity = Self.shelfFillIntensity
        light.spotInnerAngle = 5
        light.spotOuterAngle = 62
        light.castsShadow = false
        light.categoryBitMask = JarSceneProps.shelfLightCategory
        addLight(light, named: "light.shelfFill", at: Self.shelfFillPosition, lookingAt: Self.shelfFillTarget)
    }

    private func addLight(_ light: SCNLight, named name: String, at position: SCNVector3, lookingAt target: SCNVector3) {
        let node = SCNNode()
        node.name = name
        node.light = light
        node.position = position
        node.look(at: target)
        scene.rootNode.addChildNode(node)
    }

    fileprivate static func makeCameraNode() -> SCNNode {
        let camera = SCNCamera()
        camera.fieldOfView = 52
        // A tight depth range keeps depth precision high at desk scale.
        camera.zNear = 2
        camera.zFar = 800
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.exposureOffset = 0
        camera.bloomIntensity = 0
        camera.saturation = 0.94
        camera.vignettingIntensity = 0.3  // gentle: a stronger vignette muddies the shelf corner
        camera.vignettingPower = 1.0
        // SSAO stays off: on the large back wall it bands and smudges, and the key light's soft shadows already ground the items.
        camera.screenSpaceAmbientOcclusionIntensity = 0

        let node = SCNNode()
        node.name = "camera"
        node.camera = camera
        node.simdPosition = CameraView.desk.position
        node.simdOrientation = lookOrientation(from: CameraView.desk.position, to: CameraView.desk.target)
        return node
    }
}

/// Receives physics contacts on SceneKit's render thread and forwards keepsake contacts to the controller on the
/// main actor, at most one per keepsake every 40 ms (SceneKit repeats `didBegin` for bodies that stay in touch).
/// Only touched from the render thread, so its throttle needs no lock.
nonisolated final class ContactSoundRelay: NSObject, SCNPhysicsContactDelegate {
    weak var controller: JarSceneController?
    private var lastForward: [String: CFTimeInterval] = [:]

    func physicsWorld(_ world: SCNPhysicsWorld, didBegin contact: SCNPhysicsContact) {
        let nameA = contact.nodeA.name, nameB = contact.nodeB.name
        let key: String
        if let nameB, nameB.hasPrefix("jarItem.") { key = nameB }
        else if let nameA, nameA.hasPrefix("jarItem.") { key = nameA }
        else { return }
        let now = CACurrentMediaTime()
        if let last = lastForward[key], now - last < 0.04 { return }
        lastForward[key] = now
        if lastForward.count > 200 { lastForward = lastForward.filter { now - $0.value < 1 } }
        let controller = controller
        Task { @MainActor in controller?.contactBegan(nameA, nameB) }
    }
}
