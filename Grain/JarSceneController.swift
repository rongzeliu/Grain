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

    /// Desk: the jar as the centerpiece, straight ahead (horizontally centered) from 80 cm back on a slightly long
    /// lens, looking about 10° down: the window and both shelves around it, the cork beside it, and the jar's foot
    /// clear of the counter under it even at the smallest window (760 x 560). The camera stays over the desk, so
    /// there's no dark gap under its front edge.
    var position: SIMD3<Float> {
        switch self {
        case .desk: SIMD3(0, 37, 80)
        case .shelf: SIMD3(5, 36, 48)
        }
    }

    var target: SIMD3<Float> {
        switch self {
        case .desk: SIMD3(0, 20, -10)
        case .shelf: SIMD3(48, 36, -12)
        }
    }

    /// Vertical field of view in degrees.
    var fieldOfView: CGFloat {
        switch self {
        case .desk: 44
        case .shelf: 52
        }
    }

    /// Focus mode's Desk framing (the goals sidebar hidden): closer in on the centered jar, so Grain reads as a calm
    /// companion left open on a desk or a second screen. The jar's foot still clears the counter.
    static let deskFocus = (position: SIMD3<Float>(0, 38, 78), target: SIMD3<Float>(0, 15, -10), fieldOfView: CGFloat(37))

    /// The small window's: looking down a little more, so the whole jar stands above the strip along the bottom.
    static let deskSmall = (position: SIMD3<Float>(0, 38, 78), target: SIMD3<Float>(0, 11.8, -10), fieldOfView: CGFloat(37.5))
}

/// How the Desk view is framed: beside the goals sidebar, closer in with it hidden (focus mode), or in the small window.
enum DeskFraming {
    case regular, focus, small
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
    /// Called (on the main actor) when the scene starts or stops needing a frame every display refresh: true while
    /// physics is live (a charm is falling or settling), the seal ritual runs, the jar is held, or just after a
    /// transition was asked for. When false the view draws only when something in the scene changes (SceneKit's
    /// own transactions, actions and animations), so an idle diorama costs no GPU time.
    @ObservationIgnored var onRenderDemandChanged: ((Bool) -> Void)? {
        didSet { onRenderDemandChanged?(needsContinuousRendering) }
    }
    @ObservationIgnored private(set) var needsContinuousRendering = false
    @ObservationIgnored private var renderAwakeUntil = ContinuousClock.now
    @ObservationIgnored private var renderIdleWatchRunning = false
    /// Extra time drawn after the last activity, so eased tails and the last physics steps are never cut short.
    static let renderTail: Duration = .milliseconds(400)
    /// The desk jar's own glass, cork and rim geometry, set aside while the flying jar wears copies that ease to
    /// the shelf look.
    /// The sealed jar's own geometries by the original they stand in for, between `prepareFlight` and `readyFlight`.
    @ObservationIgnored private var flightCopies: [ObjectIdentifier: SCNGeometry] = [:]
    @ObservationIgnored private var isFlightReady = false
    /// Loads geometry and materials into the view ahead of their first frame; set by the view.
    @ObservationIgnored var onPrepare: (([Any]) -> Void)?
    /// True while the ritual waits on the shelf for a click: nothing moves, so nothing needs drawing.
    @ObservationIgnored private var isRestingOnShelf = false
    @ObservationIgnored private var flightGeometries: [(node: SCNNode, geometry: SCNGeometry)] = []
    /// Where the flight ends, committed to the model only once it has landed (see `settleFlight`).
    private struct FlightEnd {
        var jarPosition: SIMD3<Float>, jarScale: Float, jarTurn: simd_quatf
        var cameraPosition: SIMD3<Float>, cameraOrientation: simd_quatf
    }
    @ObservationIgnored private var pendingFlightEnd: FlightEnd?
    /// Jars sealed this session, kept on the shelf as they landed (real keepsakes, sticker and all), by month.
    @ObservationIgnored private var sealedSnapshots: [String: SCNNode] = [:]
    /// The other shelf jars, by month, as last built for their slot, and the models their keepsakes are made from.
    @ObservationIgnored private var builtShelfJars: [String: (month: ArchivedMonth, slot: Int, node: SCNNode)] = [:]
    @ObservationIgnored private var shelfTemplates: [JarItem: SCNNode] = [:]
    /// The flying jar's keepsakes, noted at takeoff (the active jar's list is emptied there); nil outside a seal.
    @ObservationIgnored private var flightCharms: [SavedJarItem]?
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
    @ObservationIgnored private var sawScenePause = false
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

    // MARK: - Shop appearance

    /// The window views. Auto-Season picks one from the calendar month (northern-hemisphere seasons).
    enum Season: String, CaseIterable {
        case winter, spring, summer, autumn

        static func of(month: Int) -> Season {
            switch month {
            case 3...5: .spring
            case 6...8: .summer
            case 9...11: .autumn
            default: .winter
            }
        }

        /// Bundled backdrop (winter is the one baked into room_shell.usdz).
        var backdropResource: String? { self == .winter ? nil : "\(self == .autumn ? "fall" : rawValue)_backdrop_soft" }

        /// The window glass's faint tint (color, alpha): frosted white, blush pink, green-blue, warm orange. The
        /// alpha stays low so the view outside stays crisp.
        var paneTint: (color: NSColor, alpha: CGFloat) {
            switch self {
            case .winter: (NSColor(srgbRed: 0.95, green: 0.97, blue: 1.0, alpha: 1), 0.14)
            case .spring: (NSColor(srgbRed: 1.0, green: 0.84, blue: 0.87, alpha: 1), 0.10)
            case .summer: (NSColor(srgbRed: 0.78, green: 0.93, blue: 0.94, alpha: 1), 0.10)
            case .autumn: (NSColor(srgbRed: 1.0, green: 0.80, blue: 0.58, alpha: 1), 0.11)
            }
        }

        /// The window light's color: cool snow light, fresh spring, golden summer, amber autumn.
        var windowLight: NSColor {
            switch self {
            case .winter: NSColor(srgbRed: 0.78, green: 0.86, blue: 1.0, alpha: 1)
            case .spring: NSColor(srgbRed: 0.86, green: 0.91, blue: 0.97, alpha: 1)
            case .summer: NSColor(srgbRed: 1.0, green: 0.93, blue: 0.80, alpha: 1)
            case .autumn: NSColor(srgbRed: 1.0, green: 0.87, blue: 0.72, alpha: 1)
            }
        }
    }

    /// The room's light and the hour outside.
    struct Mood {
        /// Stops of overall exposure.
        var exposure: CGFloat = 0
        /// Bloom: how strong, from what brightness, and how it spreads. One blur ends in a visible outline; several,
        /// each wider than the last, thin out until there's nothing to see. So does no threshold: nothing cuts in.
        var glow: CGFloat = 0
        var glowThreshold: CGFloat = 1
        var glowRadius: CGFloat = 4
        var glowPasses = 1
        var glowSpread: CGFloat = 0
        var saturation: CGFloat = 0.94
        var vignette: CGFloat = 0.3
        /// Candlelight over the baked room (0…1).
        var candle: Float = 0
        var windowIntensity: CGFloat = 850
        var fillTemperature: CGFloat = 3600
        /// 0 leaves the view outside as photographed, 1 is night.
        var nightfall: Float = 0
        var bulbGlow: Float = 1

        /// The light's color over the baked room, and over the view outside by day (linear multipliers).
        var roomTint = SCNVector3(1, 1, 1)
        var viewTint = SCNVector3(1, 1, 1)
        /// How softly the view outside is drawn by day.
        var viewHaze: Float = 0

        /// As baked and photographed, before a season is chosen.
        static let plain = Mood()

        /// Every season is cozy at its own hour: a candlelit winter night, a soft spring morning, summer's clear
        /// evening sun and a low amber autumn afternoon. Only winter goes dark outside, where the tree has its lights.
        static func of(_ season: Season) -> Mood {
            var mood = Mood()
            mood.glowThreshold = 0
            mood.glowRadius = 20
            mood.glowPasses = 8
            mood.glowSpread = 2
            switch season {
            case .winter:
                mood.exposure = -0.42
                mood.glow = 0.35
                mood.saturation = 1
                mood.vignette = 0.55
                mood.candle = 0.9
                mood.windowIntensity = 420
                mood.fillTemperature = 2500
                mood.nightfall = 0.85
                mood.bulbGlow = 1.6
            case .spring:
                mood.exposure = -0.2
                mood.glow = 0.3
                mood.saturation = 1.02
                mood.candle = 0.3
                mood.fillTemperature = 3400
                mood.roomTint = SCNVector3(1.05, 0.98, 0.94)
                mood.viewTint = SCNVector3(1.10, 0.97, 0.93)
                mood.viewHaze = 0.3
            case .summer:
                mood.exposure = -0.1
                mood.glow = 0.2
                mood.saturation = 1.04
                mood.vignette = 0.35
                mood.candle = 0.35
                mood.windowIntensity = 950
                mood.fillTemperature = 3400
                mood.roomTint = SCNVector3(1.04, 1.0, 0.94)
                mood.viewTint = SCNVector3(1.16, 1.03, 0.82)
                mood.viewHaze = 0.08
            case .autumn:
                mood.exposure = -0.3
                mood.glow = 0.34
                mood.saturation = 1.02
                mood.vignette = 0.45
                mood.candle = 0.7
                mood.windowIntensity = 650
                mood.fillTemperature = 2800
                mood.roomTint = SCNVector3(1.08, 0.96, 0.86)
                mood.viewTint = SCNVector3(1.12, 0.76, 0.50)
                mood.viewHaze = 0.3
            }
            return mood
        }
    }

    static let appearanceTransition: TimeInterval = 0.3
    @ObservationIgnored private var mood = Mood.plain
    @ObservationIgnored private var appliedDesk: String?
    @ObservationIgnored private var appliedJar: String?
    @ObservationIgnored private(set) var appliedSeason: Season?
    @ObservationIgnored private var winterBackdrop: Any?
    @ObservationIgnored private var backdropImages: [Season: NSImage] = [:]
    @ObservationIgnored private var feltMat: SCNNode?
    @ObservationIgnored private var paneMaterialReady = false

    /// Dresses the room in the equipped shop items: the desk and coaster finish, the active jar's glass and cork,
    /// and the window view. Cheap when nothing changed. Archived shelf jars keep the look they were sealed with.
    func applyShopAppearance(desk: String, jar: String, window: String, date: Date = .now, animated: Bool) {
        let season: Season = switch window {
        case "window.winter": .winter
        case "window.spring": .spring
        case "window.summer": .summer
        case "window.autumn": .autumn
        default: .of(month: Calendar(identifier: .gregorian).component(.month, from: date))
        }
        if animated { keepRendering(for: Self.appearanceTransition) }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? Self.appearanceTransition : 0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        if season != appliedSeason { applyMood(.of(season)) }
        if desk != appliedDesk { applyDeskFinish(desk) }
        if jar != appliedJar { applyJarFinish(jar) }
        if season != appliedSeason { applySeason(season, animated: animated) }
        SCNTransaction.commit()
        appliedDesk = desk
        appliedJar = jar
        appliedSeason = season
    }

    /// Sets the camera's grade, the live lights and the baked room's candlelight. The window follows in
    /// `applySeason`.
    func applyMood(_ mood: Mood) {
        self.mood = mood
        if let camera = cameraNode.camera {
            camera.exposureOffset = mood.exposure
            camera.bloomIntensity = mood.glow
            camera.bloomThreshold = mood.glowThreshold
            camera.bloomBlurRadius = mood.glowRadius
            camera.bloomIterationCount = mood.glowPasses
            camera.bloomIterationSpread = mood.glowSpread
            camera.saturation = mood.saturation
            camera.vignettingIntensity = mood.vignette
        }
        windowLight?.intensity = mood.windowIntensity
        for name in ["light.fill", "light.shelfFill", "light.flightFill"] {
            scene.rootNode.childNode(withName: name, recursively: false)?.light?.temperature = mood.fillTemperature
        }
        scene.rootNode.enumerateHierarchy { node, _ in
            for material in node.geometry?.materials ?? [] where material.name?.hasSuffix("_Baked") == true {
                material.setValue(NSNumber(value: mood.candle), forKey: "candle")
                material.setValue(NSValue(scnVector3: mood.roomTint), forKey: "roomTint")
            }
        }
    }

    /// The hour outside: nightfall, or daylight in the season's color.
    private func dressBackdrop(_ material: SCNMaterial) {
        material.diffuse.mipFilter = .linear
        guard mood.nightfall > 0 else {
            material.shaderModifiers = [.fragment: JarSceneProps.softDaylightShader]
            material.setValue(NSValue(scnVector3: mood.viewTint), forKey: "viewTint")
            material.setValue(NSNumber(value: mood.viewHaze), forKey: "viewHaze")
            return
        }
        material.shaderModifiers = [.fragment: JarSceneProps.nightfallShader]
        material.setValue(NSNumber(value: mood.nightfall), forKey: "nightfall")
        material.setValue(NSNumber(value: mood.bulbGlow), forKey: "bulbGlow")
    }

    /// Baked surfaces keep their Cycles lighting and oak grain; a multiply tint turns the wood darker or redder.
    /// The coaster takes the same tint more gently, so the set reads as one. Felt adds a mat over the oak.
    /// A stain alone only darkens the oak evenly, which flattens it; each finish also grades the wood (see
    /// `JarSceneProps.finishGradeShader`): Dark Walnut deeper and cooler with its grain drawn up by contrast,
    /// Matte Cedar a warm red-brown held back from orange. Oak is drawn exactly as baked.
    private func applyDeskFinish(_ id: String) {
        let finish: (tint: (r: CGFloat, g: CGFloat, b: CGFloat), contrast: Double, saturation: Double) = switch id {
        case "desk.darkWalnut": ((0.56, 0.42, 0.35), 1.3, 0.92)
        case "desk.matteCedar": ((0.86, 0.63, 0.50), 1.15, 0.88)
        default: ((1, 1, 1), 1, 1)
        }
        let tint = finish.tint
        let base = JarSceneProps.bakedTint.usingColorSpace(.sRGB) ?? JarSceneProps.bakedTint
        for (name, strength) in [("Desk", CGFloat(1)), ("Coaster", CGFloat(0.65))] {
            guard let material = JarSceneProps.meshNode(named: name, in: scene.rootNode)?.geometry?.firstMaterial else { continue }
            func mix(_ c: CGFloat) -> CGFloat { 1 + (c - 1) * strength }
            material.multiply.contents = NSColor(srgbRed: base.redComponent * mix(tint.r), green: base.greenComponent * mix(tint.g),
                                                 blue: base.blueComponent * mix(tint.b), alpha: 1)
            if material.shaderModifiers?[.fragment] != JarSceneProps.finishGradeShader {
                material.shaderModifiers = [.fragment: JarSceneProps.finishGradeShader]
                material.setValue(NSNumber(value: JarSceneProps.bakedLift), forKey: "liftAmount")
                material.setValue(NSNumber(value: JarSceneProps.bakedLiftKnee), forKey: "liftKnee")
                material.setValue(NSNumber(value: 0.18), forKey: "gradePivot")
            }
            // The coaster takes the grade as gently as the stain.
            material.setValue(NSNumber(value: 1 + (finish.contrast - 1) * Double(strength)), forKey: "gradeContrast")
            material.setValue(NSNumber(value: 1 + (finish.saturation - 1) * Double(strength)), forKey: "gradeSaturation")
        }
        let showsFelt = id == "desk.forestFelt"
        if showsFelt, feltMat == nil { feltMat = makeFeltMat() }
        feltMat?.opacity = showsFelt ? 1 : 0
    }

    /// Forest felt mat: size, corner radius, thickness and rounded bevel (cm), and the seam stitches round its edge.
    private enum FeltMat {
        static let width: CGFloat = 46
        static let length: CGFloat = 30
        static let cornerRadius: CGFloat = 4.5
        static let thickness: CGFloat = 0.45
        static let bevel: CGFloat = 0.2
        /// One tile of the cloth covers this many centimeters.
        static let tileSize: CGFloat = 14
        static let stitchInset: CGFloat = 1.4
        static let stitchLength: Float = 0.62
        static let stitchGap: Float = 0.42
        static let threadColor: UInt32 = 0x2B4333
    }

    /// A pressed-felt mat under the coaster and the resting cork: a rounded slab with a soft rolled edge, cloth
    /// texture (Poly Haven's Curly Teddy, tinted forest green by scripts/make_felt_texture.py) and a running stitch
    /// inset from the edge in a darker thread. No physics: the jar, coaster and cork behave exactly as before.
    private func makeFeltMat() -> SCNNode {
        let deskTop: Float = {
            guard let desk = JarSceneProps.meshNode(named: "Desk", in: scene.rootNode) else { return anchors.jar.y - 1.5 }
            let (_, hi) = desk.boundingBox
            return desk.simdConvertPosition(SIMD3(0, Float(hi.y), 0), to: nil).y
        }()
        let mat = SCNNode()
        mat.name = "desk.feltMat"
        mat.simdPosition = SIMD3(anchors.jar.x + 6, deskTop, anchors.jar.z + 1)
        mat.opacity = 0

        let outline = NSBezierPath(roundedRect: NSRect(x: -FeltMat.width / 2, y: -FeltMat.length / 2,
                                                       width: FeltMat.width, height: FeltMat.length),
                                   xRadius: FeltMat.cornerRadius, yRadius: FeltMat.cornerRadius)
        outline.flatness = 0.05
        let shape = SCNShape(path: outline, extrusionDepth: FeltMat.thickness)
        shape.chamferRadius = FeltMat.bevel
        // A rolled (quarter-round) edge instead of a hard 45° chamfer: felt is soft at its cut edge.
        let profile = NSBezierPath()
        profile.move(to: NSPoint(x: 0, y: 1))
        profile.curve(to: NSPoint(x: 1, y: 0), controlPoint1: NSPoint(x: 0.55, y: 1), controlPoint2: NSPoint(x: 1, y: 0.45))
        shape.chamferProfile = profile
        shape.materials = [feltMaterial()]
        let slab = SCNNode(geometry: shape)
        slab.name = "desk.feltMat.slab"
        slab.eulerAngles.x = -.pi / 2  // the extrusion (+Z) points up
        slab.position.y = FeltMat.thickness / 2
        slab.castsShadow = false
        mat.addChildNode(slab)

        let stitches = makeFeltStitches()
        stitches.position.y = FeltMat.thickness
        mat.addChildNode(stitches)
        scene.rootNode.addChildNode(mat)
        return mat
    }

    private func feltMaterial() -> SCNMaterial {
        let diffuse: Any = Bundle.main.url(forResource: "felt_cloth_diff", withExtension: "jpg").flatMap(NSImage.init(contentsOf:))
            ?? JarSceneProps.srgb(0x45614B)
        let material = JarSceneProps.matte(diffuse, name: "desk.felt", roughness: 0.93)
        if let normal = Bundle.main.url(forResource: "felt_cloth_nor", withExtension: "png").flatMap(NSImage.init(contentsOf:)) {
            material.normal.contents = normal
            material.normal.intensity = 0.8
        }
        // The front face maps the mat's bounds to 0…1; repeat the cloth in square tiles across it.
        let repeats = SCNMatrix4MakeScale(FeltMat.width / FeltMat.tileSize, FeltMat.length / FeltMat.tileSize, 1)
        for property in [material.diffuse, material.normal] {
            property.wrapS = .repeat
            property.wrapT = .repeat
            property.contentsTransform = repeats
            property.mipFilter = .linear
        }
        return material
    }

    /// Short thread dashes following the rounded perimeter, inset from the edge, merged into one node. Each sits
    /// half sunk in the felt, so it reads as a stitch pulled into the cloth rather than a stripe floating on it.
    private func makeFeltStitches() -> SCNNode {
        let halfW = Float(FeltMat.width / 2 - FeltMat.stitchInset)
        let halfL = Float(FeltMat.length / 2 - FeltMat.stitchInset)
        let radius = Float(max(FeltMat.cornerRadius - FeltMat.stitchInset, 0.6))
        let straightW = 2 * (halfW - radius), straightL = 2 * (halfL - radius), arc = radius * .pi / 2
        // Walk the inset outline counterclockwise (seen from above), from the start of the front edge.
        let segments: [(length: Float, point: (Float) -> (SIMD2<Float>, Float))] = [
            (straightW, { d in (SIMD2(-halfW + radius + d, halfL), 0) }),
            (arc, { d in let a = .pi / 2 - d / radius; return (SIMD2(halfW - radius + radius * cos(a), halfL - radius + radius * sin(a)), a + .pi / 2) }),
            (straightL, { d in (SIMD2(halfW, halfL - radius - d), .pi / 2) }),
            (arc, { d in let a = -d / radius; return (SIMD2(halfW - radius + radius * cos(a), -halfL + radius + radius * sin(a)), a + .pi / 2) }),
            (straightW, { d in (SIMD2(halfW - radius - d, -halfL), .pi) }),
            (arc, { d in let a = -.pi / 2 - d / radius; return (SIMD2(-halfW + radius + radius * cos(a), -halfL + radius + radius * sin(a)), a + .pi / 2) }),
            (straightL, { d in (SIMD2(-halfW, -halfL + radius + d), 3 * .pi / 2) }),
            (arc, { d in let a = .pi - d / radius; return (SIMD2(-halfW + radius + radius * cos(a), halfL - radius + radius * sin(a)), a + .pi / 2) }),
        ]
        let perimeter = segments.reduce(0) { $0 + $1.length }
        let pitch = FeltMat.stitchLength + FeltMat.stitchGap
        let count = Int((perimeter / pitch).rounded())
        let step = perimeter / Float(count)  // evenly spaced all the way round, no short dash where it closes

        let dash = SCNCapsule(capRadius: 0.07, height: CGFloat(FeltMat.stitchLength))
        dash.radialSegmentCount = 8
        dash.heightSegmentCount = 1
        dash.materials = [JarSceneProps.matte(JarSceneProps.srgb(FeltMat.threadColor), name: "desk.felt.thread", roughness: 0.95)]
        let holder = SCNNode()
        for index in 0..<count {
            var d = (Float(index) + 0.5) * step
            var segment = 0
            while d > segments[segment].length, segment < segments.count - 1 { d -= segments[segment].length; segment += 1 }
            let (p, heading) = segments[segment].point(d)
            let stitch = SCNNode(geometry: dash)
            // Capsules run along Y: lay it along X, then turn it to the outline's heading (plan y is world −Z, and a
            // turn of θ about Y points +X at plan direction (cos θ, sin θ)).
            stitch.simdOrientation = simd_quatf(angle: heading, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1))
            stitch.simdPosition = SIMD3(p.x, 0.02, -p.y)
            holder.addChildNode(stitch)
        }
        let stitches = holder.flattenedClone()
        stitches.name = "desk.feltMat.stitches"
        stitches.castsShadow = false
        return stitches
    }

    /// Glass: clear, a faint honey cast, or softly frosted (rougher and a little more opaque). The brass rim is a
    /// matte brass collar round the top of the cork.
    private func applyJarFinish(_ id: String) {
        if let materials = jarPivotNode.childNode(withName: "jar", recursively: false)?.geometry?.materials {
            let look: JarSceneProps.GlassLook = switch id {
            case "jar.amber": .amber
            case "jar.frosted": .frosted
            default: .clear
            }
            for material in materials {
                JarSceneProps.apply(material.name == "jar.glass.base" ? look.base : look, to: material)
            }
        }
        let rimName = "cork.brassRim"
        let existing = corkLidNode.childNode(withName: rimName, recursively: false)
        if id == "jar.brassCork" {
            guard existing == nil else { return }
            let rim = JarSceneProps.makeBrassRim()
            rim.opacity = 0
            corkLidNode.addChildNode(rim)
            rim.opacity = 1
        } else if let existing {
            existing.removeFromParentNode()
        }
    }

    /// Tints the window's glass pane for the season (inside the caller's 0.3 s transaction, so it crossfades with
    /// the view), and shows the corner frost only in winter.
    private func tintWindowGlass(for season: Season) {
        if let pane = JarSceneProps.meshNode(named: "WindowGlass", in: scene.rootNode)?.geometry?.firstMaterial {
            if !paneMaterialReady {
                // An even, unlit, see-through sheet: color from `diffuse`, strength from `transparency`.
                pane.lightingModel = .constant
                pane.multiply.contents = NSColor.white
                pane.emission.contents = NSColor.black
                pane.transparent.contents = nil
                pane.transparencyMode = .aOne
                pane.blendMode = .alpha
                pane.writesToDepthBuffer = false
                pane.isDoubleSided = true
                paneMaterialReady = true
            }
            // At night a pale pane would fog the view: it takes the dusk's blue instead.
            let tint = mood.nightfall > 0 ? (color: NSColor(srgbRed: 0.36, green: 0.44, blue: 0.62, alpha: 1), alpha: CGFloat(0.10))
                : season.paneTint
            pane.diffuse.contents = tint.color
            pane.transparency = tint.alpha
        }
        let frost = JarSceneProps.meshNode(named: "WindowFrost", in: scene.rootNode)
        frost?.opacity = season == .winter ? 1 : 0
        frost?.geometry?.firstMaterial?.multiply.contents = mood.nightfall > 0 ? JarSceneProps.srgb(0x7C8CB4) : NSColor.white
    }

    /// Crossfades the window backdrop to the season's photo and retints the window light to match.
    private func applySeason(_ season: Season, animated: Bool) {
        if let light = scene.rootNode.childNode(withName: "light.window", recursively: true)?.light {
            light.color = season.windowLight
        }
        tintWindowGlass(for: season)
        guard let backdrop = JarSceneProps.meshNode(named: "WinterBackdrop", in: scene.rootNode),
              let material = backdrop.geometry?.firstMaterial else { return }
        if winterBackdrop == nil { winterBackdrop = material.diffuse.contents }
        let contents: Any? = season.backdropResource.map { name in
            if let cached = backdropImages[season] { return cached }
            let image = Bundle.main.url(forResource: name, withExtension: "jpg").flatMap(NSImage.init(contentsOf:))
            backdropImages[season] = image
            return image as Any
        } ?? winterBackdrop
        guard let contents else { return }
        guard animated, let geometry = backdrop.geometry?.copy() as? SCNGeometry else {
            material.diffuse.contents = contents
            dressBackdrop(material)
            return
        }
        // A copy just in front of the backdrop (still behind the window) fades in with the new view, then hands off.
        let overlay = SCNMaterial()
        overlay.lightingModel = .constant
        overlay.diffuse.contents = contents
        overlay.diffuse.wrapS = material.diffuse.wrapS
        overlay.diffuse.wrapT = material.diffuse.wrapT
        overlay.diffuse.contentsTransform = material.diffuse.contentsTransform
        dressBackdrop(overlay)
        geometry.materials = [overlay]
        let fade = SCNNode(geometry: geometry)
        fade.name = "backdrop.crossfade"
        backdrop.parent?.addChildNode(fade)
        fade.simdTransform = backdrop.simdTransform
        let towardRoom = simd_normalize(CameraView.desk.position - backdrop.simdWorldPosition)
        fade.simdWorldPosition = backdrop.simdWorldPosition + towardRoom * 0.2
        fade.opacity = 0
        fade.runAction(.sequence([.fadeIn(duration: Self.appearanceTransition)]))
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.appearanceTransition + 0.05))
            guard self != nil else { return }
            material.diffuse.contents = contents
            self?.dressBackdrop(material)
            fade.removeFromParentNode()
        }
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
    /// `playsSound: false` when the caller plays the check-off pop itself (the store does, for every completion).
    @discardableResult
    func drop(_ item: JarItem, playsSound: Bool = true) -> UUID? {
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
        if playsSound { SoundManager.shared.play(.pop, volume: 0.55, pitchVariation: 0.04) }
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

    // MARK: - Overflow poof

    static let poofPopInDuration: TimeInterval = 0.12
    static let poofHoldDuration: TimeInterval = 0.18
    static let poofSmokeDuration: TimeInterval = 0.35
    @ObservationIgnored private var activePoofs = 0

    /// Shows the keepsake an overflow completion would have dropped, without adding it to the jar: it pops in above
    /// the rim (no physics body, so the pile is never disturbed), hangs for a beat, then bursts into matte smoke and
    /// is gone. `onPoof` gets the burst's world position at the moment of the poof (for the coin that flies out).
    func poofOverflowKeepsake(_ item: JarItem, onPoof: @escaping (SIMD3<Float>) -> Void = { _ in }) {
        let fallback = SIMD3(jarBase.x, rimY + 6, jarBase.z)
        guard let prototype = prototype(for: item) else { onPoof(fallback); return }
        let radius = prototype.boundingRadius
        // Several at once stack upward instead of overlapping.
        let lift = Float(activePoofs) * (radius * 2 + 0.5)
        let position = SIMD3(jarBase.x + .random(in: -1.2...1.2), rimY + radius + 4 + lift, jarBase.z + .random(in: -0.8...0.8))
        activePoofs += 1

        let node = prototype.template.clone()
        node.name = "overflowKeepsake.\(item.rawValue)"
        node.simdWorldPosition = position
        node.simdOrientation = simd_quatf(angle: .random(in: -0.5...0.5), axis: SIMD3(0, 1, 0))
            * simd_quatf(angle: .random(in: -0.25...0.25), axis: SIMD3(1, 0, 0))
        node.simdScale = SIMD3(repeating: 0.01)
        node.castsShadow = false
        scene.rootNode.addChildNode(node)
        let swell = SCNAction.scale(to: 1.1, duration: Self.poofPopInDuration * 0.7)
        swell.timingMode = .easeOut
        let settle = SCNAction.scale(to: 1, duration: Self.poofPopInDuration * 0.3)
        settle.timingMode = .easeInEaseOut
        let turn = SCNAction.rotateBy(x: 0, y: 0.5, z: 0, duration: Self.poofPopInDuration + Self.poofHoldDuration)
        node.runAction(.group([.sequence([swell, settle]), turn]))  // the check-off pop is the store's

        // Main-actor timers rather than action completion handlers (those run on the render thread).
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.poofPopInDuration + Self.poofHoldDuration))
            guard let self else { return }
            let vanish = SCNAction.scale(to: 0, duration: 0.07)
            vanish.timingMode = .easeIn
            node.runAction(.sequence([vanish, .removeFromParentNode()]), completionHandler: nil)  // not the async overload
            self.burstSmoke(at: position, size: radius)
            SoundManager.shared.playPoof()
            onPoof(position)
            try? await Task.sleep(for: .seconds(Self.poofSmokeDuration))
            self.activePoofs = max(0, self.activePoofs - 1)
        }
    }

    /// A cartoon puff: a soft central ball plus a ring of smaller matte parchment balls that burst outward and
    /// shrink away, so the keepsake seems to vanish into smoke. Unlit-looking but still matte, with no glow.
    private func burstSmoke(at center: SIMD3<Float>, size: Float) {
        let colors = [JarSceneProps.srgb(0xF6EFE4), JarSceneProps.srgb(0xF2E6CF), JarSceneProps.srgb(0xFBF7EF)]
        let count = 7
        let duration = Self.poofSmokeDuration
        func puff(radius: Float, color: NSColor) -> SCNNode {
            let sphere = SCNSphere(radius: CGFloat(radius))
            sphere.segmentCount = 18
            let material = JarSceneProps.matte(color, name: "poof.smoke", roughness: 1)
            material.emission.contents = color.withAlphaComponent(1)
            material.emission.intensity = 0.35  // stays creamy under the warm key light instead of going grey
            sphere.materials = [material]
            let node = SCNNode(geometry: sphere)
            node.castsShadow = false
            node.name = "poof.puff"
            return node
        }
        func animate(_ node: SCNNode, by offset: SIMD3<Float>, peak: CGFloat) {
            let move = SCNAction.move(by: SCNVector3(offset), duration: duration)
            move.timingMode = .easeOut
            let grow = SCNAction.scale(to: peak, duration: duration * 0.3)
            grow.timingMode = .easeOut
            let shrink = SCNAction.scale(to: 0, duration: duration * 0.7)
            shrink.timingMode = .easeOut
            let fade = SCNAction.sequence([.wait(duration: duration * 0.35), .fadeOut(duration: duration * 0.65)])
            node.runAction(.sequence([.group([move, .sequence([grow, shrink]), fade]), .removeFromParentNode()]))
        }

        let core = puff(radius: size * 0.55, color: colors[0])
        core.simdWorldPosition = center
        core.simdScale = SIMD3(repeating: 0.5)
        scene.rootNode.addChildNode(core)
        animate(core, by: SIMD3(0, size * 0.25, 0), peak: 1.15)

        for index in 0..<count {
            let angle = Float(index) / Float(count) * 2 * .pi + .random(in: -0.3...0.3)
            let tilt = Float.random(in: -0.45...0.7)  // mostly sideways, a little more up than down
            let direction = simd_normalize(SIMD3(cos(angle) * cos(tilt), sin(tilt), sin(angle) * cos(tilt)))
            let node = puff(radius: size * .random(in: 0.28...0.4), color: colors[index % colors.count])
            node.simdWorldPosition = center + direction * size * 0.25
            node.simdScale = SIMD3(repeating: 0.4)
            scene.rootNode.addChildNode(node)
            animate(node, by: direction * size * Float.random(in: 0.9...1.3) + SIMD3(0, size * 0.2, 0), peak: CGFloat.random(in: 1...1.25))
        }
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
        unfreezeAll()  // anything resting on it must be free to fall into the gap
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

    /// The jar's keepsakes as they rest inside it, relative to the jar itself (so they can be redrawn in its shelf
    /// jar), for sealing with the month. Keeps the scale of a pile tucked under the cork. Anything not in the jar
    /// (still above the rim, or fallen out) is left out.
    func charmsForSealing() -> [SavedJarItem] {
        if let flightCharms { return flightCharms }
        let toPivot = jarPivotNode.presentation.simdWorldTransform.inverse
        let halfHeight = Float(JarLayout.height) / 2, radius = Float(JarLayout.innerRadius)
        return items.compactMap { item in
            let isFresh = item.spawnedAt.duration(to: .now) < .milliseconds(500)
            guard !isFresh else { return nil }
            let m = toPivot * item.node.presentation.simdWorldTransform
            let p = m.columns.3
            guard abs(p.y) < halfHeight, simd_length(SIMD2(p.x, p.z)) < radius else { return nil }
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
        keepRendering()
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

    private(set) var deskFraming = DeskFraming.regular

    /// Where the Desk view's camera stands right now.
    private var deskPose: (position: SIMD3<Float>, target: SIMD3<Float>, fieldOfView: CGFloat) {
        switch deskFraming {
        case .regular: (CameraView.desk.position, CameraView.desk.target, CameraView.desk.fieldOfView)
        case .focus: CameraView.deskFocus
        case .small: CameraView.deskSmall
        }
    }

    func setView(_ view: CameraView) {
        guard view != currentView, !isRitualActive else { return }
        if isInspecting { endInspecting() }
        if view != .shelf { selectMonth(nil) }
        currentView = view
        let pose = view == .desk ? deskPose : (view.position, view.target, view.fieldOfView)
        moveCamera(to: pose, duration: 0.6)
    }

    /// On the desk, the camera eases between the framings. (Elsewhere, or during
    /// the seal ritual, the next return to the desk uses the new framing.)
    func setDeskFraming(_ framing: DeskFraming, animated: Bool = true) {
        guard framing != deskFraming else { return }
        deskFraming = framing
        guard currentView == .desk, !isRitualActive else { return }
        // From wherever the camera is now (a glide toggled back mid-way turns around smoothly), looking at the point
        // straight ahead at the same distance as the framings' targets.
        let eye = cameraNode.simdPosition
        let ahead = cameraNode.simdWorldFront * simd_distance(deskPose.position, deskPose.target)
        let from = (eye, eye + ahead, cameraNode.camera?.fieldOfView ?? deskPose.fieldOfView)
        glideCamera(from: from, to: deskPose, duration: animated ? 0.8 : 0)
    }

    private static let glideKey = "camera.glide"

    /// Between two framings (the Desk's two, or a landed jar's and the whole shelf), frame by frame: the eye, the point it looks at and the lens all move together
    /// along straight lines (ease in-out), so the jar grows or shrinks in place, its foot steady, instead of dipping
    /// toward the counter as an independently eased turn and lens change would make it.
    private func glideCamera(from start: (position: SIMD3<Float>, target: SIMD3<Float>, fieldOfView: CGFloat),
                                 to end: (position: SIMD3<Float>, target: SIMD3<Float>, fieldOfView: CGFloat),
                                 duration: TimeInterval) {
        cameraNode.removeAction(forKey: Self.glideKey)
        guard duration > 0 else {
            moveCamera(to: end, duration: 0)
            return
        }
        keepRendering(for: duration + 0.1)
        let glide = SCNAction.customAction(duration: duration) { node, elapsed in
            let t = Float(min(max(elapsed / CGFloat(duration), 0), 1))
            let eased = t * t * (3 - 2 * t)
            let position = simd_mix(start.position, end.position, SIMD3(repeating: eased))
            let target = simd_mix(start.target, end.target, SIMD3(repeating: eased))
            node.simdPosition = position
            node.simdOrientation = Self.lookOrientation(from: position, to: target)
            node.camera?.fieldOfView = start.fieldOfView + (end.fieldOfView - start.fieldOfView) * CGFloat(eased)
        }
        cameraNode.runAction(glide, forKey: Self.glideKey)
    }

    private func moveCamera(to pose: (position: SIMD3<Float>, target: SIMD3<Float>, fieldOfView: CGFloat),
                            duration: TimeInterval) {
        cameraNode.removeAction(forKey: Self.glideKey)
        keepRendering(for: duration)
        SCNTransaction.begin()
        SCNTransaction.animationDuration = duration
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        cameraNode.simdPosition = pose.position
        cameraNode.simdOrientation = Self.lookOrientation(from: pose.position, to: pose.target)
        cameraNode.camera?.fieldOfView = pose.fieldOfView  // the lens change rides the same eased move
        SCNTransaction.commit()
    }

    /// The seal ritual's close-up, flight and shelf framings were composed for this lens.
    static let ritualFieldOfView: CGFloat = 52

    private static func lookOrientation(from position: SIMD3<Float>, to target: SIMD3<Float>) -> simd_quatf {
        let probe = SCNNode()
        probe.simdPosition = position
        probe.simdLook(at: target)
        return probe.simdOrientation
    }

    // MARK: - Shelf archive

    /// Puts one jar per archived month on the shelf slots, in order (the most recent ones if there are more months
    /// than slots), labels turned toward the shelf camera.
    /// Lays the sealed months out oldest-first, left to right: ShelfSlot_01 (far left of the lower shelf) holds the
    /// oldest, each later month takes the next slot (along the back wall, round the side wing, then the upper shelf
    /// the same way). Sorted here rather than trusting the saved order, so a relaunch always looks the same. Once
    /// the shelf is full the newest `slotCount` months show, still in order.
    func showArchivedMonths(_ months: [ArchivedMonth]) {
        let slots = anchors.shelfSlots
        let shown = Array(months.sorted { $0.id < $1.id }.suffix(slots.count))
        shelfJarsNode.childNodes.forEach { $0.removeFromParentNode() }
        let eye = CameraView.shelf.position
        sealedSnapshots = sealedSnapshots.filter { id, _ in shown.contains { $0.id == id } }
        // Jars that haven't changed are put back as they are, so a new one landing costs the others nothing.
        var ready = sealedSnapshots
        for (index, month) in shown.enumerated() where ready[month.id] == nil {
            if let built = builtShelfJars[month.id], built.month == month, built.slot == index { ready[month.id] = built.node }
        }
        let jars = JarSceneProps.makeMonthJars(shown, on: slots, facing: SIMD2(eye.x, eye.z), ready: ready) { month in
            // Mid-ritual the month just archived gets the landed jar itself in the same frame (`revealSealedMonth`).
            isRitualActive ? nil : ShelfCharms.makeNode(for: month, template: shelfTemplate)
        }
        builtShelfJars = [:]
        for (index, (month, jar)) in zip(shown, jars.childNodes).enumerated() where sealedSnapshots[month.id] == nil {
            guard let body = jar.childNodes.first, !isRitualActive || ready[month.id] != nil else { continue }
            builtShelfJars[month.id] = (month, index, body)
        }
        shelfJarsNode.addChildNode(jars)
        if let selectedMonthID, !shown.contains(where: { $0.id == selectedMonthID }) {
            self.selectedMonthID = nil
        } else if let selectedMonthID {
            setHighlight(selectedMonthID, on: true, animated: false)  // the rebuilt jar starts unlifted
        }
    }

    /// A keepsake model with the shelf's lifted materials, shared by every shelf jar.
    private func shelfTemplate(for item: JarItem) -> SCNNode? {
        if let made = shelfTemplates[item] { return made }
        guard let template = prototype(for: item)?.template.clone() else { return nil }
        template.enumerateHierarchy { node, _ in
            guard let geometry = node.geometry?.copy() as? SCNGeometry else { return }
            geometry.materials = geometry.materials.map { JarSceneProps.liftedForShelf($0) }
            node.geometry = geometry
        }
        shelfTemplates[item] = template
        return template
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
    /// On the desk, a click on the jar plays the soft pop a task's keepsake makes as it drops in.
    func handleShelfClick(at point: CGPoint, in size: CGSize) {
        if currentView == .desk {
            handleDeskJarTap(at: point, in: size)
            return
        }
        guard currentView == .shelf, !isRitualActive else { return }
        let id = monthID(at: point, in: size)
        if id != nil { selectedMonthIsOnRight = point.x > size.width / 2 }
        selectMonth(id)
    }

    /// When the last tap on the desk jar played its tink: taps closer together than this stay quiet, so a burst of
    /// clicks never stacks into a clatter.
    private var lastJarTapSound: Date = .distantPast

    /// A tap on the desk jar (a click, not a drag: dragging picks it up): a light glass tink, like a fingernail on
    /// the jar. Only a sound; it never interrupts a drop, a hold or the ritual.
    private func handleDeskJarTap(at point: CGPoint, in size: CGSize) {
        guard !isRitualActive, !isInspecting, jarScreenRect(in: size)?.contains(point) == true else { return }
        let now = Date.now
        guard now.timeIntervalSince(lastJarTapSound) > 0.12 else { return }
        lastJarTapSound = now
        SoundManager.shared.play(.tink, volume: 0.4, pitchVariation: 0.04)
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
    /// The camera's pan from the close-up to the destination slot, within the flight (ease in-out).
    static let flightPanDuration: TimeInterval = 0.8
    /// With the ritual's 0.5 s beat after it, the return prompt appears 0.9 s after landing.
    static let crossfadeDuration: TimeInterval = 0.4
    static let shelfZoomOutDuration: TimeInterval = 1.4
    static let returnDuration: TimeInterval = 0.8
    /// How far the camera stands from the destination jar when it frames it (the jar and its neighbors in view).
    static let slotFramingDistance: Float = 50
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
    /// Where the ritual camera is looking right now (the close-up, then the slightly wider sealing shot), so the
    /// flight to the shelf starts from exactly what's on screen.
    @ObservationIgnored private var ritualLookTarget = SIMD3<Float>.zero

    /// As the cork pops on, the camera eases back a little (and looks a touch higher) so the stars thrown off the
    /// rim stay fully in frame: 30 cm from the jar becomes about 37.
    static let sealPullBack: Float = 1.25
    static let sealPullBackLift: Float = 1.2
    static let sealPullBackDuration: TimeInterval = 0.6

    /// Stage 1: takes over the view, glides the camera to the jar close-up and fades in the slowly turning rays.
    /// Returns false (and does nothing) if a ritual is already running or the jar is being held.
    @discardableResult
    func beginSealRitual() -> Bool {
        guard !isRitualActive, !isInspecting else { return false }
        isRitualActive = true
        cameraNode.removeAction(forKey: Self.glideKey)
        keepRendering()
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
        prepareFlight()

        SCNTransaction.begin()
        SCNTransaction.animationDuration = Self.ritualZoomDuration
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        cameraNode.simdPosition = heroEye
        cameraNode.simdOrientation = Self.lookOrientation(from: heroEye, to: heroTarget)
        cameraNode.camera?.fieldOfView = Self.ritualFieldOfView
        ritualLookTarget = heroTarget
        SCNTransaction.commit()
        return true
    }

    /// Makes the copies the sealed jar will wear on its way to the shelf, looking exactly as it does now, and has the
    /// view load them in the background while the camera moves in: one per keepsake model, shared by every keepsake
    /// of that kind, plus the glass and cork. The shop's jar finish stays on the desk jar's originals.
    private func prepareFlight() {
        flightCopies = [:]
        isFlightReady = false
        func copy(_ geometry: SCNGeometry, isItem: Bool) {
            guard flightCopies[ObjectIdentifier(geometry)] == nil, let copy = geometry.copy() as? SCNGeometry else { return }
            copy.materials = geometry.materials.map { material in
                let own = material.copy() as! SCNMaterial
                if isItem {
                    own.emission.contents = material.diffuse.contents
                    own.emission.intensity = 0
                }
                return own
            }
            flightCopies[ObjectIdentifier(geometry)] = copy
        }
        for item in items { item.node.enumerateHierarchy { node, _ in node.geometry.map { copy($0, isItem: true) } } }
        for root in [jarPivotNode, corkLidNode] {
            root.enumerateHierarchy { node, _ in
                guard Self.flightPartNames.contains(node.name ?? "") else { return }
                node.geometry.map { copy($0, isItem: false) }
            }
        }
        onPrepare?(Array(flightCopies.values))
    }

    /// Swaps those copies in and adds the flight fill's light (dark until takeoff). Nothing changes on screen; done
    /// while the ritual waits for the click, so the takeoff itself has nothing left to load.
    func readyFlight(month: String) {
        guard isRitualActive, !isFlightReady else { return }
        isFlightReady = true
        jarPivotNode.addChildNode(makeSticker(month))
        flightLighting = []
        flightGeometries = []
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        for root in corkLidNode.parent === jarPivotNode ? [jarPivotNode] : [jarPivotNode, corkLidNode] {
            root.enumerateHierarchy { node, _ in
                joinFlight(node)
                guard let geometry = node.geometry, let copy = flightCopies[ObjectIdentifier(geometry)] else { return }
                if Self.flightPartNames.contains(node.name ?? "") { flightGeometries.append((node, geometry)) }
                node.geometry = copy
            }
        }
        SCNTransaction.commit()
        flightCopies = [:]
        onPrepare?([shelfJarsNode])  // out of view since the close-up; loaded again before the flight shows it
    }

    private static let flightPartNames: Set<String> = ["jar", "corkLid", "cork.brassRim"]

    /// Lets the flight fill (the shelf fill's twin) reach a node, so it can brighten to the shelf jars' look on the way.
    private func joinFlight(_ node: SCNNode) {
        flightLighting.append((node, node.categoryBitMask, node.castsShadow))
        node.categoryBitMask |= Self.flightLightCategory
    }

    /// Screen rect of the jar during the ritual (for "click the jar to seal").
    func ritualJarScreenRect(in size: CGSize) -> CGRect? {
        isRitualActive ? jarScreenRect(in: size) : nil
    }

    /// Stage 2: freezes the contents, pops the cork from the desk onto the jar mouth (lift, swing level, drop snug
    /// with a tiny settle), bursts matte stars off the rim as it lands, and fades the rays away.
    func sealJarWithCork() {
        guard isRitualActive else { return }
        onPrepare?([shelfJarsNode])  // once more, in case the click was long in coming
        freezeContents()
        tuckContentsUnderCork()
        pullBackForStars()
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

    static var corkBottomClearanceY: Float {
        Float(JarLayout.sealedCorkY - JarLayout.corkHeight / 2 - JarLayout.height / 2) - corkClearanceMargin
    }
    static var jarFloorY: Float { Float(JarLayout.baseThickness - JarLayout.height / 2) }

    /// A month of keepsakes: once the jar holds this many, completions earn overflow coins instead of drops.
    static let itemCapacity = 75
    /// Items younger than this may still be falling, so they don't count toward the pile height.
    static let settleTime: Duration = .seconds(2)

    /// True once the jar can't take another keepsake: it holds `itemCapacity` items, or its settled pile has
    /// reached the seated cork's clearance line.
    var isFull: Bool {
        if items.count >= Self.itemCapacity { return true }
        guard let top = pileTopInJar(settledOnly: true) else { return false }
        return top >= Self.corkBottomClearanceY
    }

    /// Highest point of the keepsakes in pivot coordinates (from their bounding boxes, so it errs high).
    /// `settledOnly` skips items dropped within `settleTime`, which may still be in the air.
    func pileTopInJar(settledOnly: Bool = false) -> Float? {
        var top: Float?
        let toPivot = jarPivotNode.presentation.simdWorldTransform.inverse
        for item in items where item.node.parent != nil && item.node.parent !== scene.rootNode {
            if settledOnly, item.spawnedAt.duration(to: .now) < Self.settleTime { continue }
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
        container.simdPosition = SIMD3(0, Self.jarFloorY, 0)
        jarPivotNode.addChildNode(container)
        for node in keepsakes {
            let world = node.simdWorldTransform
            node.removeFromParentNode()
            container.addChildNode(node)
            node.simdWorldTransform = world
        }
        contentsNode = container

        guard let pileTop = pileTopInJar(), pileTop > Self.corkBottomClearanceY else { return }
        let scale = max(Self.minimumTuckScale, (Self.corkBottomClearanceY - Self.jarFloorY) / (pileTop - Self.jarFloorY))
        let tuck = SCNAction.scale(to: CGFloat(scale), duration: Self.corkPopDuration)
        tuck.timingMode = .easeOut
        container.runAction(tuck)
        logger.info("Tucked an overfilled jar to \(scale, format: .fixed(precision: 2))× under the cork.")
    }

    /// Eases the camera back along its line of sight (and lifts its gaze slightly) while the cork pops on, starting
    /// with the lift and settling as the stars spread. A soft ease-out: the move reads as a breath, not a cut.
    private func pullBackForStars() {
        let target = heroTarget + SIMD3(0, Self.sealPullBackLift, 0)
        let eye = target + (heroEye - heroTarget) * Self.sealPullBack
        SCNTransaction.begin()
        SCNTransaction.animationDuration = Self.sealPullBackDuration
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.1, 0.25, 1)
        cameraNode.simdPosition = eye
        cameraNode.simdOrientation = Self.lookOrientation(from: eye, to: target)
        SCNTransaction.commit()
        ritualLookTarget = target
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
            // Stars thrown toward the camera rise a little less: seen from close up, their arc climbs fastest on
            // screen, and it must stay below the top of the frame.
            let towardCamera = max(0, outward.z)
            let end = start + outward * Float.random(in: 5...8.5) + SIMD3(0, Float.random(in: 2.5...6) * (1 - 0.4 * towardCamera), 0)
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

    /// The middle of the label on the front of the glass, in pivot coordinates (origin at the jar's middle).
    private static var stickerPosition: SIMD3<Float> {
        SIMD3(0, Float(JarLayout.labelY - JarLayout.height / 2), Float(JarLayout.outerRadius + 0.05))
    }

    /// The month's label, in place on the glass but too faint to see: drawn, so it's loaded by the time it's slapped on.
    private func makeSticker(_ month: String) -> SCNNode {
        // The holder's origin is the label's center on the glass, so it can tilt and squash about that point.
        let holder = SCNNode()
        holder.name = "ritual.sticker"
        let label = JarSceneProps.makeMonthLabel(month)
        label.simdPosition = SIMD3(0, 0, -Self.stickerPosition.z)
        holder.addChildNode(label)
        holder.castsShadow = false
        label.castsShadow = false
        holder.simdPosition = Self.stickerPosition
        holder.opacity = 0.002
        return holder
    }

    /// Stage 2b: the month's kraft label is slapped onto the front of the glass like a sticker. It drifts in
    /// from just in front of the jar, a little large and tilted, presses flat onto the glass with a tiny squash,
    /// and settles. It rides with the jar from then on.
    func applyMonthSticker() {
        guard isRitualActive, let holder = jarPivotNode.childNode(withName: "ritual.sticker", recursively: false) else { return }
        let onGlass = Self.stickerPosition
        holder.simdPosition = onGlass + SIMD3(0, 1.6, 6)
        holder.simdScale = SIMD3(repeating: 1.22)
        holder.simdEulerAngles = SIMD3(-0.32, 0.18, -0.2)
        holder.opacity = 0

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

        // The handoff from the seated cork to the flight changes nothing on screen in its first frame: every swap here
        // is instant and invisible (same transforms, same light, same materials), and every change of look (shelf
        // fill, shadow, shelf glass and keepsake lift) eases in over the flight instead of popping at takeoff.
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        // Cork rides on the jar, exactly where it sits.
        let corkWorld = corkLidNode.presentation.simdWorldTransform
        corkLidNode.removeAllActions()
        corkBody = corkLidNode.physicsBody
        corkLidNode.physicsBody = nil
        corkLidNode.removeFromParentNode()
        jarPivotNode.addChildNode(corkLidNode)
        corkLidNode.simdWorldTransform = corkWorld

        SCNTransaction.commit()

        // Over the flight: the shelf fill comes up, the shelf glass and keepsake lift ease in, and the jar's shadow
        // on the desk fades as it lifts away.
        SCNTransaction.begin()
        SCNTransaction.animationDuration = Self.flightDuration
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        flightFill?.intensity = Self.shelfFillIntensity
        jarPivotNode.enumerateHierarchy { node, _ in
            guard let materials = node.geometry?.materials else { return }
            for material in materials {
                if material.name?.hasPrefix("jar.glass") == true {
                    JarSceneProps.useShelfGlass(material)
                } else if node.parentChain.contains(where: { $0.name?.hasPrefix("jarItem.") == true }) {
                    material.emission.intensity = 0.3
                }
            }
        }
        SCNTransaction.commit()
        SCNTransaction.begin()
        SCNTransaction.animationDuration = Self.flightDuration * 0.35
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeIn)
        windowLight?.shadowColor = NSColor(white: 0, alpha: 0)
        SCNTransaction.commit()

        // The contents are archived with the month: the active jar is logically empty from now on.
        flightCharms = charmsForSealing()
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
        let camStartTarget = ritualLookTarget
        let (camEnd, camEndTarget) = slotFraming(for: end)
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

            // The camera pans over the first `flightPanDuration` (ease in-out) to frame the destination slot, then
            // holds still while the jar arcs in and lands.
            let pan = min(1, t * Float(Self.flightDuration / Self.flightPanDuration))
            let c = pan * pan * (3 - 2 * pan)
            let eye = camStart + (camEnd - camStart) * c
            let target = camStartTarget + (camEndTarget - camStartTarget) * c
            var q = Self.lookOrientation(from: eye, to: target)
            if let previous, simd_dot(previous.vector, q.vector) < 0 { q = simd_quatf(vector: -q.vector) }
            previous = q
            camPositions.append(NSValue(scnVector3: SCNVector3(eye.x, eye.y, eye.z)))
            camOrientations.append(NSValue(scnVector4: SCNVector4(q.imag.x, q.imag.y, q.imag.z, q.real)))
        }

        // The model stays at the start pose while the keyframes play, held on their last frame when done; the end
        // pose is committed only once the jar has landed (`settleFlight`). Setting it first would let a frame
        // drawn before the keyframes attach show the jar already on the shelf and the camera already there.
        pendingFlightEnd = FlightEnd(jarPosition: end, jarScale: scale, jarTurn: endTurn, cameraPosition: camEnd,
                                     cameraOrientation: Self.lookOrientation(from: camEnd, to: camEndTarget))
        func keyframes(_ keyPath: String, _ values: [NSValue]) -> SCNAnimation {
            let animation = CAKeyframeAnimation(keyPath: keyPath)
            animation.values = values
            animation.duration = Self.flightDuration
            animation.calculationMode = .linear
            animation.timingFunction = CAMediaTimingFunction(name: .linear)
            let scnAnimation = SCNAnimation(caAnimation: animation)
            scnAnimation.isRemovedOnCompletion = false
            scnAnimation.fillsForward = true
            return scnAnimation
        }
        let landing = keyframes("position", camPositions)
        landing.animationDidStop = { [weak self] _, _, finished in
            guard finished else { return }
            Task { @MainActor in self?.settleFlight() }
        }
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        jarPivotNode.addAnimation(keyframes("position", jarPositions), forKey: Self.flightKeys[0])
        jarPivotNode.addAnimation(keyframes("scale", jarScales), forKey: Self.flightKeys[1])
        jarPivotNode.addAnimation(keyframes("orientation", jarTurns), forKey: Self.flightKeys[2])
        cameraNode.addAnimation(landing, forKey: Self.flightKeys[3])
        cameraNode.addAnimation(keyframes("orientation", camOrientations), forKey: Self.flightKeys[4])
        SCNTransaction.commit()
    }

    private static let flightKeys = ["ritual.flight.position", "ritual.flight.scale", "ritual.flight.orientation",
                                     "ritual.camera.position", "ritual.camera.orientation"]

    /// Once landed: the model takes the flight's end pose and the held keyframes come off in the same transaction
    /// (the same pose either way, so nothing moves), and the flight fill hands over to the shelf fill itself (equal
    /// light by now). Safe to call more than once; the landing calls it, and so does anything that needs the pose.
    private func settleFlight() {
        guard let end = pendingFlightEnd else { return }
        pendingFlightEnd = nil
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        jarPivotNode.simdPosition = end.jarPosition
        jarPivotNode.simdScale = SIMD3(repeating: end.jarScale)
        jarPivotNode.simdOrientation = end.jarTurn
        cameraNode.simdPosition = end.cameraPosition
        cameraNode.simdOrientation = end.cameraOrientation
        for key in Self.flightKeys.prefix(3) { jarPivotNode.removeAnimation(forKey: key) }
        for key in Self.flightKeys.suffix(2) { cameraNode.removeAnimation(forKey: key) }
        for entry in flightLighting {
            entry.node.categoryBitMask = (entry.node.categoryBitMask & ~Self.flightLightCategory) | JarSceneProps.shelfLightCategory
            entry.node.castsShadow = false
        }
        flightFill?.intensity = 0
        SCNTransaction.commit()
    }

    /// Where the camera settles while a sealed jar lands at `jarCenter`. A slot the Desk view already shows (the
    /// lower back shelf) only gets a subtle shift: the Desk view, turned a little toward the jar. Any other slot gets
    /// its own framing: `slotFramingDistance` from the jar on its line to the Shelf view's eye (so the sticker, which
    /// faces that eye, faces the camera), a touch above it.
    func slotFraming(for jarCenter: SIMD3<Float>) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let desk = CameraView.desk
        if isVisibleFromDesk(jarCenter) {
            return (desk.position, desk.target + (jarCenter - desk.target) * 0.3)
        }
        let toEye = simd_normalize(CameraView.shelf.position - jarCenter)
        let eye = jarCenter + toEye * Self.slotFramingDistance + SIMD3(0, 4, 0)
        return (eye, jarCenter)
    }

    /// Whether a point sits comfortably inside the Desk view at the narrowest window (760 x 560), with a margin.
    private func isVisibleFromDesk(_ point: SIMD3<Float>) -> Bool {
        let desk = CameraView.desk
        var pose = simd_float4x4(Self.lookOrientation(from: desk.position, to: desk.target))
        pose.columns.3 = SIMD4(desk.position, 1)
        let view = pose.inverse
        let q = view * SIMD4(point, 1)
        guard q.z < 0 else { return false }
        let tanHalf = Float(tan(desk.fieldOfView * .pi / 360))
        let x = (q.x / -q.z) / (tanHalf * Float(760.0 / 560.0))
        let y = (q.y / -q.z) / tanHalf
        return abs(x) < 0.85 && abs(y) < 0.85
    }

    /// Stage 4a: right after the month is archived, the landed jar becomes that month's shelf jar: a copy of it,
    /// exactly where it stands (real keepsakes, cork and sticker), replaces the generated jar for this session,
    /// and the flying original vanishes in the same frame, so nothing visibly changes.
    func revealSealedMonth(_ id: String) {
        settleFlight()
        guard let shelfJar = shelfJarsNode.childNode(withName: JarSceneProps.monthJarPrefix + id, recursively: true) else {
            jarPivotNode.runAction(.fadeOut(duration: Self.crossfadeDuration))
            return
        }
        let snapshot = jarPivotNode.clone()
        snapshot.name = "sealedJar"
        snapshot.removeAllAnimations()
        snapshot.enumerateHierarchy { node, _ in
            // Its glass, cork and keepsakes are the flight's own copies, already in their shelf look, so they're kept as
            // they are: nothing new to load, and later shop changes to the desk jar can't reach sealed history.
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

    /// Between 4a and 4b: the camera eases out from the landed jar to the Shelf view and stays there for as long as the
    /// user likes. Meanwhile the desk gets
    /// its fresh, empty jar, with the cork back beside it and physics on again, all loaded for the way back.
    func restOnShelf() {
        settleFlight()
        for entry in flightGeometries { entry.node.geometry = entry.geometry }
        flightGeometries = []
        for node in sealedItemNodes {
            node.removeAllActions()
            node.removeFromParentNode()
        }
        sealedItemNodes = []
        flightCharms = nil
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
        // Both fade in as the view widens (its edge can take in the desk), so they're simply there on the way back.
        for node in [jarPivotNode, corkLidNode] {
            node.opacity = 0
            node.runAction(.fadeIn(duration: Self.returnDuration * 0.6))
        }
        onPrepare?([scene])
        isRestingOnShelf = true

        let eye = cameraNode.simdPosition, shelf = CameraView.shelf
        let ahead = cameraNode.simdWorldFront * simd_distance(shelf.position, shelf.target)
        glideCamera(from: (eye, eye + ahead, cameraNode.camera?.fieldOfView ?? Self.ritualFieldOfView),
                    to: (shelf.position, shelf.target, shelf.fieldOfView), duration: Self.shelfZoomOutDuration)
    }

    /// Stage 4b: the camera glides home to the Desk view and its fresh jar. Call `endSealRitual()` once
    /// the glide has finished.
    func finishSealRitual() {
        isRestingOnShelf = false
        keepRendering()
        cameraNode.removeAction(forKey: Self.glideKey)  // a click mid-zoom turns back from wherever it is

        cameraNode.removeAllAnimations()
        let desk = deskPose  // back to whichever Desk framing is current (focus mode's, if the sidebar is hidden)
        SCNTransaction.begin()
        SCNTransaction.animationDuration = Self.returnDuration
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        cameraNode.simdPosition = desk.position
        cameraNode.simdOrientation = Self.lookOrientation(from: desk.position, to: desk.target)
        cameraNode.camera?.fieldOfView = desk.fieldOfView
        windowLight?.shadowColor = Self.windowShadowColor  // the fresh jar's shadow returns
        SCNTransaction.commit()
        currentView = .desk
    }

    func endSealRitual() {
        isRitualActive = false
        keepRendering(for: 0.3)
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
        keepRendering()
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
        startJitterWatch()
        startMotionTracking()
        keepRendering(for: 0.5)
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
    /// Where a world point lands on the stage (top-left origin, points), as `SCNView.projectPoint` would give it;
    /// nil if it's behind the camera. SwiftUI's `SceneView` exposes no `SCNView`, so this uses the camera directly.
    func screenPoint(of world: SIMD3<Float>, in size: CGSize) -> CGPoint? {
        guard size.width > 0, size.height > 0, let camera = cameraNode.camera else { return nil }
        let q = cameraNode.presentation.simdWorldTransform.inverse * SIMD4(world, 1)
        guard q.z < 0 else { return nil }
        let tanHalf = Float(tan(camera.fieldOfView * .pi / 360))
        let x = CGFloat((q.x / -q.z) / (tanHalf * Float(size.width / size.height)))
        let y = CGFloat((q.y / -q.z) / tanHalf)
        return CGPoint(x: (x + 1) / 2 * size.width, y: (1 - y) / 2 * size.height)
    }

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
                if !self.hasLiveBodies {  // no falling keepsakes, so no impacts to hear
                    self.motionTrackingRunning = false
                    self.motion = [:]
                    return
                }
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
        var stillSamples = 0
        /// When watching (re)started: the item's drop, or the moment it was unfrozen.
        var since = ContinuousClock.now
    }

    static let jitterSampleInterval: Duration = .milliseconds(200)
    /// Samples per judgement window (8 × 0.2 s = 1.6 s).
    static let jitterWindow = 8
    /// Damping per calm level: level 0 is the item's normal body.
    private static let calmDamping: [(linear: CGFloat, angular: CGFloat)] = [(0.4, 0.55), (0.7, 0.88), (0.9, 0.97), (0.98, 0.995)]
    static let itemFriction: CGFloat = 0.8
    static let itemRestitution: CGFloat = 0.08

    /// Settling: a charm that has stayed still this long (by `stillDistance` / `stillTurn` per sample) is frozen in
    /// place as a static body, so a finished pile sits perfectly still. `settleTimeout` after it was dropped (or set
    /// moving again), a charm that is merely creeping (under `creepDistance` per sample) is frozen too. New drops
    /// stay dynamic and land on it.
    static let stillSamples = 6  // × 0.2 s = 1.2 s
    static let stillDistance: Float = 0.04
    static let stillTurn: Float = 0.02
    static let settleTimeout: Duration = .seconds(3)
    static let creepDistance: Float = 0.3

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
                if !self.hasLiveBodies {  // everything frozen: nothing to watch until the next drop
                    self.jitterWatchRunning = false
                    return
                }
            }
        }
    }

    /// True while any keepsake has a dynamic body (falling, settling, not yet frozen) or is held with the jar.
    private var hasLiveBodies: Bool {
        !heldBodies.isEmpty || items.contains { $0.node.physicsBody?.type == .dynamic }
    }

    /// Asks for continuous drawing now and for at least `seconds` more (plus `renderTail`); it stops by itself once
    /// the scene is still. Called for anything physics-driven or timed outside SceneKit; SceneKit's own eased
    /// changes redraw on their own, and the transitions call this too so their frames are never throttled.
    func keepRendering(for seconds: Double = 0) {
        let until = ContinuousClock.now + .milliseconds(Int(seconds * 1000)) + Self.renderTail
        if until > renderAwakeUntil { renderAwakeUntil = until }
        setRenderDemand(true)
        guard !renderIdleWatchRunning else { return }
        renderIdleWatchRunning = true
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                let busy = (self.isRitualActive && !self.isRestingOnShelf) || self.isInspecting || self.hasLiveBodies || ContinuousClock.now < self.renderAwakeUntil
                if !busy {
                    self.setRenderDemand(false)
                    self.renderIdleWatchRunning = false
                    return
                }
            }
        }
    }

    private func setRenderDemand(_ on: Bool) {
        guard on != needsContinuousRendering else { return }
        needsContinuousRendering = on
        onRenderDemandChanged?(on)
    }

    private func sampleJitter() {
        let live = Set(items.map(\.id))
        jitterTracks = jitterTracks.filter { live.contains($0.key) }
        // While the scene is paused (its window is hidden) nothing moves, which says nothing about settling: skip,
        // and give every charm a fresh settle clock once it runs again, so none is ever frozen where it hung.
        if scene.isPaused {
            sawScenePause = true
            return
        }
        if sawScenePause {
            sawScenePause = false
            for id in jitterTracks.keys { jitterTracks[id] = JitterTrack() }
        }
        guard scene.physicsWorld.speed > 0, !isInspecting, !isRitualActive else { return }
        for item in items {
            // Every keepsake freezes once still, also one that spilled onto the desk (so physics, and with it the
            // view's drawing, can rest); the calming levels below only apply inside the jar.
            guard let body = item.node.physicsBody, body.type != .static,
                  item.spawnedAt.duration(to: .now) > .seconds(1.5) else { continue }
            var track = jitterTracks[item.id] ?? JitterTrack()
            let presented = item.node.presentation
            track.positions.append(presented.simdWorldPosition)
            track.orientations.append(presented.simdWorldOrientation)
            if track.positions.count >= 2 {
                let n = track.positions.count
                let moved = simd_distance(track.positions[n - 1], track.positions[n - 2])
                let turned = Self.angle(between: track.orientations[n - 1], and: track.orientations[n - 2])
                // Exactly no motion while the engine doesn't call the body resting means physics didn't step (the
                // view isn't drawing, e.g. its window is minimized): that's no evidence of settling, so a charm in
                // mid-air is never frozen there.
                let simulated = moved > 0 || turned > 0 || body.isResting
                track.stillSamples = simulated && moved < Self.stillDistance && turned < Self.stillTurn ? track.stillSamples + 1 : 0
                let timedOut = simulated && track.since.duration(to: .now) > Self.settleTimeout && moved < Self.creepDistance
                if track.stillSamples >= Self.stillSamples || timedOut {
                    freeze(item.node, body)
                    jitterTracks[item.id] = JitterTrack()
                    continue
                }
            }
            guard item.node.parent === jarPivotNode else {
                if track.positions.count > 2 { track.positions.removeFirst(); track.orientations.removeFirst() }
                jitterTracks[item.id] = track
                continue
            }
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

    /// Pins a settled charm exactly where it rests: velocities cleared, body made static.
    private func freeze(_ node: SCNNode, _ body: SCNPhysicsBody) {
        let transform = node.presentation.simdTransform
        node.physicsBody = nil
        node.simdTransform = transform
        body.velocity = SCNVector3Zero
        body.angularVelocity = SCNVector4Zero
        body.type = .static
        node.physicsBody = body
    }

    /// Lets every frozen charm move again (normal damping), e.g. when one is taken out from under the others.
    /// They settle and freeze again on their own.
    private func unfreezeAll() {
        for item in items {
            guard let body = item.node.physicsBody, body.type == .static else { continue }
            let transform = item.node.presentation.simdTransform
            item.node.physicsBody = nil
            item.node.simdTransform = transform
            body.type = .dynamic
            body.velocity = SCNVector3Zero
            body.angularVelocity = SCNVector4Zero
            Self.applyCalm(0, to: body)
            item.node.physicsBody = body
            jitterTracks[item.id] = JitterTrack()
        }
        startJitterWatch()
        startMotionTracking()
        keepRendering()
    }

    /// How many charms are frozen in place (for tests and diagnostics).
    var frozenCount: Int { items.count { $0.node.physicsBody?.type == .static } }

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
        // Grippy and barely bouncy, with enough damping that a charm lands and stops instead of skittering about.
        body.friction = Self.itemFriction
        body.restitution = Self.itemRestitution
        body.damping = Self.calmDamping[0].linear
        body.angularDamping = Self.calmDamping[0].angular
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
        // 1024² over the 140 cm frustum with 16 samples: under the 5 cm soft radius it matches 2048² / 24 samples
        // (mean difference 0.05 of 255) at a quarter of the shadow map and a third fewer samples per pixel.
        window.shadowMapSize = CGSize(width: 1024, height: 1024)
        window.shadowSampleCount = 16
        window.shadowRadius = 5  // soft edges, like the baked shadows
        window.shadowColor = Self.windowShadowColor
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

    /// Light, to blend with the baked coaster shadow.
    static let windowShadowColor = NSColor(white: 0, alpha: 0.28)
    /// Lights only the flying sealed jar: the shelf fill's twin, which brightens from dark over the flight.
    static let flightLightCategory = 1 << 3
    private var windowLight: SCNLight? { scene.rootNode.childNode(withName: "light.window", recursively: false)?.light }
    private var flightFill: SCNLight? { scene.rootNode.childNode(withName: "light.flightFill", recursively: false)?.light }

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

        let twin = light.copy() as! SCNLight
        twin.intensity = 0
        twin.categoryBitMask = Self.flightLightCategory
        addLight(twin, named: "light.flightFill", at: Self.shelfFillPosition, lookingAt: Self.shelfFillTarget)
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
        camera.fieldOfView = CameraView.desk.fieldOfView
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
        // SSAO grounds the lit props: charms against each other and the glass floor, the cork and the felt mat
        // where they meet the coaster and desk. The baked room is unlit, so it never smudges the walls. A tight
        // radius (centimeters) and depth threshold keep it to crisp contact shading with no halos.
        camera.screenSpaceAmbientOcclusionIntensity = 0.7
        camera.screenSpaceAmbientOcclusionRadius = 3
        camera.screenSpaceAmbientOcclusionBias = 0.03
        camera.screenSpaceAmbientOcclusionDepthThreshold = 0.2
        camera.screenSpaceAmbientOcclusionNormalThreshold = 0.3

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

private extension SCNNode {
    /// This node and its ancestors, nearest first.
    var parentChain: [SCNNode] {
        var chain: [SCNNode] = [], node: SCNNode? = self
        while let current = node { chain.append(current); node = current.parent }
        return chain
    }
}
