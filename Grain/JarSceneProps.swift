//
//  JarSceneProps.swift
//  Grain
//

import AppKit
import SceneKit
import simd

/// Scene layout. The scene runs in centimeters (SceneKit's default collision margins would swamp 5 cm items
/// at meter scale). The room itself is baked in Blender (scripts/build_room.py) into room_shell.usdz and
/// desk.usdz; where things go comes from that file's anchors. The values here are the jar's own dimensions,
/// plus fallback anchor positions (matching the Blender layout) used only if an anchor is missing.
enum JarLayout {
    /// Scene units per meter.
    static let m: CGFloat = 100

    static let deskTopY: CGFloat = 0

    // Active jar: a shouldered wide-mouth apothecary jar, 16 cm across the body and 19 cm tall. The body runs
    // straight up to 14 cm, rounds in over the shoulder to a 13.8 cm neck with a rolled, beaded lip, and stands on
    // a thick 1.6 cm glass base.
    static let active = JarShape(innerRadius: 7.65, wallThickness: 0.35, height: 0.19 * m, baseThickness: 1.6,
                                 heel: 1.3, innerFillet: 0.5, beadHeight: 1.3, beadBulge: 0.3,
                                 shoulderStart: 14.0, shoulderEnd: 16.2, neckInnerRadius: 6.55)
    static var innerRadius: CGFloat { active.innerRadius }
    static var outerRadius: CGFloat { active.outerRadius }
    static var height: CGFloat { active.height }
    static var baseThickness: CGFloat { active.baseThickness }
    /// The jar stands a hair above its anchor (the coaster top) so the glass never z-fights with the wood.
    static let jarLift: CGFloat = 0.05

    // Cork lid: sized to the neck, 1.5 mm inside the glass all round.
    static let corkRadius: CGFloat = 6.4
    static let corkHeight = 0.025 * m
    static let corkTilt: CGFloat = 25 * .pi / 180

    /// Archived month jars are exact copies of the desk jar at this scale: the largest the shelves allow. Slots
    /// are 13 cm apart (the desk jar is 16.4 cm wide) and the shelves 20 cm apart (a sealed desk jar stands
    /// ~20.5 cm), so 0.72 leaves a ~1 cm gap between neighbors and ~5 cm of headroom.
    static let shelfScale: CGFloat = 0.72
    /// Where a sealed jar's cork sits, above the jar's base.
    static var sealedCorkY: CGFloat { height + corkHeight / 2 - 1 }
    /// The month label's middle, above the jar's base.
    static var labelY: CGFloat { height * 0.45 }

    // Placeholder month jars on the lower shelf
    static let placeholder = JarShape(innerRadius: 3.0, wallThickness: 0.25, height: 9.0, baseThickness: 0.6,
                                      heel: 0.7, innerFillet: 0.3, beadHeight: 0.8, beadBulge: 0.1)

    // Invisible collider: thick segments so fast items cannot tunnel, inset slightly so a resting item
    // never visually touches the glass.
    static let colliderInset: CGFloat = 0.1
    static let colliderThickness: CGFloat = 3
    static let colliderLipThickness: CGFloat = 0.6
    static let colliderLipHeight: CGFloat = 4
    static let colliderSegments = 36
}

/// Placement points authored as empties in Blender and exported in room_shell.usdz, in world space.
struct RoomAnchors {
    static let slotCount = 12
    static var slotNames: [String] { (1...slotCount).map { String(format: "ShelfSlot_%02d", $0) } }
    static var allNames: [String] { ["JarAnchor", "CorkRestAnchor"] + slotNames }

    /// Center of the coaster's top surface, where the active jar stands.
    var jar: SIMD3<Float>
    /// Where the cork lid rests on the desk beside the jar.
    var corkRest: SIMD3<Float>
    /// Shelf tops: 01-06 on the lower shelf, 07-12 on the upper (three along each wing).
    var shelfSlots: [SIMD3<Float>]

    /// The Blender layout's values, used for any anchor the file lacks.
    static let fallback = RoomAnchors(
        jar: SIMD3(0, 1.5, 2),
        corkRest: SIMD3(15, 3, 6),
        shelfSlots: [29, 51].flatMap { y in
            [SIMD3<Float>(22, y, -24.5), SIMD3(35, y, -24.5), SIMD3(48, y, -24.5),
             SIMD3(62, y, -8), SIMD3(62, y, 6), SIMD3(62, y, 20)]
        })

    /// Looks every anchor up by name (recursively) and reports the ones it had to fill from `fallback`.
    static func find(in root: SCNNode) -> (anchors: RoomAnchors, missing: [String]) {
        var missing: [String] = []
        func position(_ name: String, _ fallback: SIMD3<Float>) -> SIMD3<Float> {
            guard let node = root.childNode(withName: name, recursively: true) else {
                missing.append(name)
                return fallback
            }
            return node.simdWorldPosition
        }
        let anchors = RoomAnchors(
            jar: position("JarAnchor", Self.fallback.jar),
            corkRest: position("CorkRestAnchor", Self.fallback.corkRest),
            shelfSlots: zip(slotNames, Self.fallback.shelfSlots).map { position($0, $1) })
        return (anchors, missing)
    }
}

/// Dimensions of a lathed glass jar, in scene units.
struct JarShape {
    var innerRadius: CGFloat
    var wallThickness: CGFloat
    var height: CGFloat
    var baseThickness: CGFloat
    var heel: CGFloat
    var innerFillet: CGFloat
    var beadHeight: CGFloat
    var beadBulge: CGFloat
    /// Optional shoulder: where the body starts rounding in, where the neck begins, and the neck's inner radius.
    /// Without them the jar is a straight cylinder up to its lip.
    var shoulderStart: CGFloat? = nil
    var shoulderEnd: CGFloat? = nil
    var neckInnerRadius: CGFloat? = nil
    var outerRadius: CGFloat { innerRadius + wallThickness }
    var neckRadius: CGFloat { neckInnerRadius ?? innerRadius }
    var hasShoulder: Bool { (shoulderEnd ?? 0) > (shoulderStart ?? 0) && neckRadius < innerRadius }
    /// The shoulder's radius ease (0 at the body, 1 at the neck): vertical where it meets the wall and the neck.
    static func shoulderEase(_ t: CGFloat) -> CGFloat { (1 - cos(.pi * t)) / 2 }
}

enum JarSceneProps {
    static let matteRoughness: CGFloat = 0.85

    static func matte(_ contents: Any, name: String, roughness: CGFloat = matteRoughness) -> SCNMaterial {
        let material = SCNMaterial()
        material.name = name
        material.lightingModel = .physicallyBased
        material.diffuse.contents = contents
        material.roughness.contents = NSNumber(value: Double(roughness))
        material.metalness.contents = NSNumber(value: 0)
        return material
    }

    static func srgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    private static func node(_ geometry: SCNGeometry, _ name: String, at position: SCNVector3, castsShadow: Bool = true) -> SCNNode {
        let node = SCNNode(geometry: geometry)
        node.name = name
        node.position = position
        node.castsShadow = castsShadow
        return node
    }

    // MARK: - Baked room

    /// Brightens the baked lighting without re-baking: the Cycles bake reads dim at the app's exposure.
    /// Applied to baked surfaces only, never the window backdrop or the frosted glass.
    static let bakedLift: Float = 1.42
    /// Above this (linear) value the lift eases off and approaches white smoothly instead of clipping, so the
    /// daylight pool on the desk keeps its detail while the mid-tones get the full lift.
    static let bakedLiftKnee: Float = 0.72
    /// A warm cream wash over the baked surfaces (#FFF4E4) for a cozier, less grey room.
    static let bakedTint = srgb(0xFFF4E4)

    /// Lift with a soft shoulder: linear below the knee, then an exponential roll-off toward 1.
    private static let bakedLiftShader = """
        #pragma arguments
        float liftAmount;
        float liftKnee;
        #pragma body
        float3 lifted = _output.color.rgb * liftAmount;
        float3 over = max(lifted - liftKnee, 0.0);
        float headroom = 1.0 - liftKnee;
        _output.color.rgb = min(lifted, liftKnee) + headroom * (1.0 - exp(-over / headroom));
        """

    /// The lift (as above), then a wood finish's grade: contrast in brightness around a mid-tone pivot (so a darker
    /// stain keeps its grain instead of going flat), and saturation. With both at 1 it draws exactly like `bakedLiftShader`.
    /// Unlit like every baked surface, so no finish can pick up a specular glare.
    static let finishGradeShader = """
        #pragma arguments
        float liftAmount;
        float liftKnee;
        float gradeContrast;
        float gradeSaturation;
        float gradePivot;
        #pragma body
        float3 lifted = _output.color.rgb * liftAmount;
        float3 over = max(lifted - liftKnee, 0.0);
        float headroom = 1.0 - liftKnee;
        float3 c = min(lifted, liftKnee) + headroom * (1.0 - exp(-over / headroom));
        // Contrast on brightness alone, so the stain's hue holds while the grain deepens.
        float luma = dot(c, float3(0.2126, 0.7152, 0.0722));
        float scale = pow(max(luma, 1e-4) / gradePivot, gradeContrast - 1.0);
        c *= scale;
        luma *= scale;
        _output.color.rgb = max(mix(float3(luma), c, gradeSaturation), 0.0);
        """

    /// Makes the baked Blender meshes show their Cycles lighting as is: unlit, the bake in the diffuse slot
    /// (the constant lighting model draws it unchanged), no real-time shadow casting. They still receive the
    /// window light's deferred shadows, so the jar and items ground themselves on the desk.
    static func prepareBaked(_ root: SCNNode) {
        root.enumerateHierarchy { node, _ in
            guard let geometry = node.geometry else { return }
            node.castsShadow = false
            for material in geometry.materials {
                let baked = material.emission.contents ?? material.diffuse.contents
                material.lightingModel = .constant
                material.diffuse.contents = baked
                material.emission.contents = NSColor.black
                // Lift and warm the bakes (the "_Baked" materials); the backdrop and glass keep their exact look.
                if material.name?.hasSuffix("_Baked") == true {
                    material.multiply.contents = bakedTint
                    material.shaderModifiers = [.fragment: bakedLiftShader]
                    material.setValue(NSNumber(value: bakedLift), forKey: "liftAmount")
                    material.setValue(NSNumber(value: bakedLiftKnee), forKey: "liftKnee")
                }
            }
        }
    }

    /// Invisible static colliders for the baked desk, coaster and walls (the USDZ carries no physics), attached
    /// to their meshes. Returns nodes to add to the scene: an invisible floor at the desk top if the desk
    /// failed to load.
    static func addRoomColliders(room: SCNNode?, desk: SCNNode?) -> [SCNNode] {
        func collide(_ name: String, in root: SCNNode?, _ type: SCNPhysicsShape.ShapeType, friction: CGFloat = 0.7) {
            guard let root, let mesh = meshNode(named: name, in: root), let geometry = mesh.geometry else { return }
            let shape = SCNPhysicsShape(geometry: geometry, options: [.type: type])
            let body = SCNPhysicsBody(type: .static, shape: shape)
            body.friction = friction
            body.restitution = 0.2
            mesh.physicsBody = body
        }
        // The desk's box covers its legs too, which is harmless; its top is exactly the tabletop.
        collide("Desk", in: desk, .boundingBox)
        collide("Coaster", in: room, .convexHull)
        collide("BackWall", in: room, .boundingBox)
        collide("RightWall", in: room, .boundingBox)

        guard desk == nil else { return [] }
        let floor = SCNNode()
        floor.name = "fallbackFloor"
        floor.position = SCNVector3(0, JarLayout.deskTopY - 2, 0)
        let slab = SCNBox(width: 140, height: 4, length: 65, chamferRadius: 0)
        let body = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: slab, options: nil))
        body.friction = 0.7
        body.restitution = 0.2
        floor.physicsBody = body
        return [floor]
    }

    /// The node carrying `name`'s geometry. Blender's USD export wraps each mesh in a same-named transform.
    static func meshNode(named name: String, in root: SCNNode) -> SCNNode? {
        var found: SCNNode?
        root.enumerateHierarchy { node, stop in
            if node.name == name, node.geometry != nil {
                found = node
                stop.pointee = true
            }
        }
        return found
    }

    // MARK: - Cork

    static func corkMaterial() -> SCNMaterial {
        let texture: Any = ProceduralTextures.cork() ?? srgb(0xBC9163)
        let material = matte(texture, name: "cork", roughness: 0.95)
        // A faint lift from its own texture: faces turned away from the lights (a lid seen from below, on the upper
        // shelf or while the sealed jar flies) read as cork instead of a black disc. Matte, far below any glow.
        material.emission.contents = texture
        material.emission.intensity = 0.22
        return material
    }

    static func makeCorkLid() -> SCNNode {
        let cylinder = SCNCylinder(radius: JarLayout.corkRadius, height: JarLayout.corkHeight)
        cylinder.radialSegmentCount = 64
        cylinder.materials = [corkMaterial()]
        let lid = SCNNode(geometry: cylinder)
        lid.name = "corkLid"
        // Kinematic: spilled items bump into it, and it will follow the node when sealing is animated.
        let body = SCNPhysicsBody(type: .kinematic, shape: SCNPhysicsShape(geometry: cylinder, options: nil))
        body.friction = 0.8
        lid.physicsBody = body
        return lid
    }

    // MARK: - Month jars (the shelf archive)

    /// Light category for the shelf jars. Nodes carry it alongside the default category (1), so the room's
    /// lights still reach them; the shelf fill light carries only this bit, so it lights nothing else.
    static let shelfLightCategory = 1 << 2

    /// Shelf jars are named `monthJar.<yyyy-MM>`, so a click can be traced back to its month.
    static let monthJarPrefix = "monthJar."

    /// At most this many mini keepsakes fit in a shelf jar; bigger months are shown in proportion.
    static let maxMiniKeepsakes = 14

    /// One sealed jar per archived month on the shelf slots in order: a copy of the desk jar at
    /// `JarLayout.shelfScale`, its label turned toward `viewer` (a point on the xz plane), holding mini keepsakes in
    /// proportion to how many goals of each pillar the month logged. Everything comes from the month's sealed
    /// snapshot (its charm counts and their colors, and the glass and cork it was sealed in), never from the live
    /// goals or today's shop choice. A month in `snapshots` (a jar sealed this session, with its real keepsakes)
    /// uses that node instead.
    static func makeMonthJars(_ months: [ArchivedMonth], on slots: [SIMD3<Float>], facing viewer: SIMD2<Float>,
                              snapshots: [String: SCNNode] = [:]) -> SCNNode {
        let group = SCNNode()
        group.name = "monthJars"
        let shape = JarLayout.active
        let shared = jarGeometry(segments: 72)
        // One glass geometry per look the shelf's jars were sealed in.
        var geometries: [String: SCNGeometry] = [:]
        func glass(for style: String) -> SCNGeometry {
            let (key, look): (String, GlassLook) = switch style {
            case "jar.amber": ("amber", .amber)
            case "jar.frosted": ("frosted", .frosted)
            default: ("clear", .clear)  // the clear glass and the brass-rimmed cork's
            }
            if let made = geometries[key] { return made }
            let geometry = shared.copy() as! SCNGeometry
            geometry.materials = [glassMaterial(shelf: true, look: look), glassMaterial(base: true, shelf: true, look: look)]
            geometries[key] = geometry
            return geometry
        }
        let cork = SCNCylinder(radius: JarLayout.corkRadius, height: JarLayout.corkHeight)
        cork.materials = [corkMaterial()]

        for (month, slot) in zip(months, slots) {
            let jar = SCNNode()
            jar.name = monthJarPrefix + month.id
            jar.simdPosition = slot
            group.addChildNode(jar)

            if let snapshot = snapshots[month.id] {
                snapshot.removeFromParentNode()
                jar.addChildNode(snapshot)
                continue
            }
            // Built at desk size in its own node, then scaled; the label faces +z, so the body turns to the viewer.
            let body = SCNNode()
            body.scale = SCNVector3(JarLayout.shelfScale, JarLayout.shelfScale, JarLayout.shelfScale)
            body.eulerAngles.y = labelYaw(at: slot, facing: viewer)
            jar.addChildNode(body)

            body.addChildNode(SCNNode(geometry: glass(for: month.jarStyle)))
            let lid = SCNNode(geometry: cork)
            lid.position = SCNVector3(0, JarLayout.sealedCorkY, 0)
            if month.jarStyle == "jar.brassCork" { lid.addChildNode(makeBrassRim()) }
            body.addChildNode(lid)
            addMiniKeepsakes(for: month, to: body, shape: shape)
            let label = makeMonthLabel(month.label)
            label.position = SCNVector3(0, JarLayout.labelY, 0)
            body.addChildNode(label)
        }
        // The shelves' shadows are baked; real-time ones from these props would land on the walls below the planks
        // as floating blotches (the baked planks don't block the light).
        group.enumerateHierarchy { node, _ in
            node.castsShadow = false
            node.categoryBitMask |= shelfLightCategory
        }
        return group
    }

    /// Turn about y that points a jar's label (its +z side) from `slot` toward `viewer`.
    static func labelYaw(at slot: SIMD3<Float>, facing viewer: SIMD2<Float>) -> CGFloat {
        let toViewer = viewer - SIMD2<Float>(slot.x, slot.z)
        return CGFloat(atan2(toViewer.x, toViewer.y))
    }

    /// The kraft month label, curved to the desk jar's glass and centered on its +z side. Its origin is on the jar's
    /// axis at the label's middle height, so it sits right when placed at (0, `labelY`, 0) in jar coordinates.
    static func makeMonthLabel(_ month: String) -> SCNNode {
        let node = SCNNode(geometry: curvedLabel(radius: JarLayout.outerRadius + 0.05, arc: 1.27, height: 5, month: month))
        node.name = "monthLabel"
        return node
    }

    /// How many minis each pillar gets: proportional to its count (largest remainder), at least one per pillar
    /// that has entries, never more than `maxMiniKeepsakes` in total.
    static func miniCounts(for counts: [Pillar: Int]) -> [(Pillar, Int)] {
        let present = Pillar.allCases.filter { counts[$0, default: 0] > 0 }
        let total = present.reduce(0) { $0 + counts[$1, default: 0] }
        guard total > 0 else { return [] }
        if total <= maxMiniKeepsakes { return present.map { ($0, counts[$0, default: 0]) } }
        let slots = max(maxMiniKeepsakes, present.count)
        let spare = slots - present.count  // one each is guaranteed
        var shares = present.map { pillar -> (Pillar, Int, Double) in
            let exact = Double(counts[pillar, default: 0]) / Double(total) * Double(spare)
            return (pillar, 1 + Int(exact), exact - exact.rounded(.down))
        }
        var leftover = slots - shares.reduce(0) { $0 + $1.1 }
        for index in shares.indices.sorted(by: { shares[$0].2 > shares[$1].2 }) where leftover > 0 {
            shares[index].1 += 1
            leftover -= 1
        }
        return shares.map { ($0.0, $0.1) }
    }

    /// Minis stacked in loose rings on the jar floor: a chamfered block for Projects, a ball for Fitness,
    /// a flat slab (a little book) for Academic, a short drum for Creative. Placement is seeded by the month,
    /// so a jar looks the same every launch.
    private static func addMiniKeepsakes(for month: ArchivedMonth, to jar: SCNNode, shape: JarShape) {
        var minis: [Pillar] = []
        for (pillar, count) in miniCounts(for: month.pillarCounts) { minis += Array(repeating: pillar, count: count) }
        // Each pillar in the color it was sealed with.
        var colors: [Pillar: NSColor] = [:]
        for bead in month.beads { if let hex = bead.color { colors[bead.pillar] = color(hex: hex) } }
        var rng = SplitMix64(seed: month.id.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 })
        minis.shuffle(using: &rng)
        let perLayer = 5
        let size: CGFloat = 3.1
        for (index, pillar) in minis.enumerated() {
            let layer = index / perLayer, slot = index % perLayer
            let geometry: SCNGeometry = switch pillar {
            case .projects: SCNBox(width: size, height: size, length: size, chamferRadius: size * 0.14)
            case .fitness: SCNSphere(radius: size * 0.5)
            case .academic: SCNBox(width: size * 1.15, height: size * 0.45, length: size * 0.85, chamferRadius: size * 0.06)
            case .creative: SCNCylinder(radius: size * 0.48, height: size * 0.7)
            }
            geometry.materials = [miniMaterial(for: pillar, color: colors[pillar])]
            let mini = SCNNode(geometry: geometry)
            let angle = CGFloat(slot) / CGFloat(perLayer) * 2 * .pi + CGFloat(layer) * 0.63 + CGFloat.random(in: -0.2...0.2, using: &rng)
            let radius = min(shape.innerRadius - size * 0.62, 3.4) * CGFloat.random(in: 0.75...1, using: &rng)
            mini.position = SCNVector3(radius * cos(angle), shape.baseThickness + size * 0.5 + CGFloat(layer) * size * 0.88,
                                       radius * sin(angle))
            mini.eulerAngles = SCNVector3(CGFloat.random(in: -0.25...0.25, using: &rng), CGFloat.random(in: 0...(.pi), using: &rng),
                                          CGFloat.random(in: -0.25...0.25, using: &rng))
            jar.addChildNode(mini)
        }
    }

    /// Shelf minis are small and far away, behind glass, under a soft fill: on plain matte they read as dark grey
    /// lumps. A touch more saturation and brightness, a little lower roughness for shape, and a faint lift from
    /// their own color (well short of a glow, like the cork's) keep each pillar's color recognizable.
    private static func miniMaterial(for pillar: Pillar, color sealed: NSColor? = nil) -> SCNMaterial {
        let original = sealed ?? pillar.nsColor
        let base = original.usingColorSpace(.sRGB) ?? original
        let color = NSColor(hue: base.hueComponent, saturation: min(1, base.saturationComponent * 1.18),
                            brightness: min(1, base.brightnessComponent * 1.1), alpha: 1)
        let material = matte(color, name: "monthJar.mini.\(pillar.rawValue)", roughness: 0.7)
        material.emission.contents = color
        material.emission.intensity = 0.28
        return material
    }

    /// "#RRGGBB" as an sRGB color (nil if it isn't one).
    static func color(hex: String) -> NSColor? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return srgb(value)
    }

    /// The brass rim of the Brass-Rimmed Cork, for a cork of `JarLayout.corkRadius` centered on its own origin.
    static func makeBrassRim() -> SCNNode {
        let tube = SCNTube(innerRadius: JarLayout.corkRadius - 0.1, outerRadius: JarLayout.corkRadius + 0.18, height: 0.8)
        tube.radialSegmentCount = 64
        let brass = matte(srgb(0xB08A48), name: "cork.brass", roughness: 0.5)
        brass.metalness.contents = NSNumber(value: 0.45)  // a soft metallic sheen, still matte
        tube.materials = [brass]
        let rim = SCNNode(geometry: tube)
        rim.name = "cork.brassRim"
        rim.position = SCNVector3(0, JarLayout.corkHeight / 2 - 0.4, 0)
        return rim
    }

    /// A strip of cylinder wall (centered on +z) carrying a kraft label texture.
    private static func curvedLabel(radius: CGFloat, arc: CGFloat, height: CGFloat, month: String) -> SCNGeometry {
        let segments = 16
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uvs: [CGPoint] = []
        for step in 0...segments {
            let t = CGFloat(step) / CGFloat(segments)
            let angle = (t - 0.5) * arc
            let normal = SCNVector3(sin(angle), 0, cos(angle))
            for (v, y) in [(CGFloat(1), -height / 2), (CGFloat(0), height / 2)] {
                vertices.append(SCNVector3(radius * sin(angle), y, radius * cos(angle)))
                normals.append(normal)
                uvs.append(CGPoint(x: t, y: v))
            }
        }
        var indices: [Int32] = []
        for step in 0..<segments {
            let a = Int32(step * 2)
            indices += [a, a + 2, a + 1, a + 1, a + 2, a + 3]
        }
        let geometry = SCNGeometry(
            sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals),
                      SCNGeometrySource(textureCoordinates: uvs)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        geometry.materials = [matte(ProceduralTextures.kraftLabel(month) ?? srgb(0xC6A678), name: "label.kraft", roughness: 0.95)]
        return geometry
    }

    // MARK: - Seal ritual

    /// Soft, slowly turning rays for the seal ritual: a camera-facing disc of cream and honey wedges that fade toward
    /// the rim. Unlit and alpha-blended (never additive), so it reads as matte paper light, not glow. The returned
    /// node faces the camera; its child `rays.disc` is the one to spin. Starts fully transparent.
    static func makeRitualRays(diameter: CGFloat = 92) -> SCNNode {
        let holder = SCNNode()
        holder.name = "ritual.rays"
        holder.constraints = [SCNBillboardConstraint()]
        holder.opacity = 0

        let plane = SCNPlane(width: diameter, height: diameter)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = raysImage(size: 1024)
        material.blendMode = .alpha
        material.writesToDepthBuffer = false
        material.readsFromDepthBuffer = true
        material.isDoubleSided = true
        plane.materials = [material]
        let disc = SCNNode(geometry: plane)
        disc.name = "rays.disc"
        disc.castsShadow = false
        holder.addChildNode(disc)
        // Default rendering order: it's drawn after the opaque room (so the wall can't paint over it) and, being
        // farther away, before the jar's glass in SceneKit's back-to-front pass for blended materials.
        return holder
    }

    private static func raysImage(size: Int) -> CGImage? {
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let center = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
        let radius = CGFloat(size) / 2
        let wedges = 18
        let cream = srgb(0xF4E7CF), honey = srgb(0xE6C487)
        for index in 0..<wedges {
            let start = CGFloat(index) / CGFloat(wedges) * 2 * .pi
            let width = 2 * .pi / CGFloat(wedges) * 0.52  // rays a touch narrower than the gaps
            context.saveGState()
            context.move(to: center)
            context.addArc(center: center, radius: radius, startAngle: start, endAngle: start + width, clockwise: false)
            context.closePath()
            context.clip()
            // Each ray fades out toward the rim: strongest just outside the jar, gone at the edge.
            let color = index % 2 == 0 ? cream : honey
            let colors = [color.withAlphaComponent(0).cgColor, color.withAlphaComponent(0.85).cgColor,
                          color.withAlphaComponent(0.35).cgColor, color.withAlphaComponent(0).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.18, 0.55, 1]) {
                context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
            }
            context.restoreGState()
        }
        return context.makeImage()
    }

    /// A small flat five-point star with matte (fully rough, unlit-free) shading, in one of the ritual's warm colors.
    static func makeMatteStar(color: NSColor, radius: CGFloat = 0.75) -> SCNNode {
        let path = NSBezierPath()
        for point in 0..<10 {
            let r = point % 2 == 0 ? radius : radius * 0.44
            let angle = CGFloat(point) / 10 * 2 * .pi + .pi / 2
            let p = NSPoint(x: r * cos(angle), y: r * sin(angle))
            if point == 0 { path.move(to: p) } else { path.line(to: p) }
        }
        path.close()
        let shape = SCNShape(path: path, extrusionDepth: radius * 0.3)
        shape.chamferRadius = radius * 0.06
        shape.materials = [matte(color, name: "ritual.star", roughness: 1)]
        let node = SCNNode(geometry: shape)
        node.name = "ritual.star"
        node.castsShadow = false
        return node
    }

    // MARK: - Active glass jar

    static func makeJar() -> SCNNode {
        let geometry = jarGeometry(segments: 120)
        geometry.materials = [glassMaterial(), glassMaterial(base: true)]

        // Built with its base center at the origin; the controller places it on the jar anchor.
        let jar = node(geometry, "jar", at: SCNVector3(0, 0, 0),
                       // SceneKit shadows are opaque; a solid jar-shaped shadow would read as a tin can, not glass.
                       castsShadow: false)
        jar.physicsBody = makeJarPhysicsBody()
        return jar
    }

    /// The jar's lathed glass, with its thick base as a second element.
    static func jarGeometry(segments: Int) -> SCNGeometry {
        let shape = JarLayout.active
        return latheGeometry(profile: jarProfile(shape), segments: segments, baseBelow: shape.baseThickness + 0.05)
    }

    /// Glass looks (body color, opacity facing the viewer, roughness) for the Shop's jar finishes.
    struct GlassLook {
        var color: NSColor
        var alpha: CGFloat
        var roughness: CGFloat

        static let clear = GlassLook(color: NSColor(srgbRed: 0.93, green: 0.97, blue: 0.95, alpha: 1), alpha: 0.07, roughness: 0.08)
        static let amber = GlassLook(color: NSColor(srgbRed: 0.99, green: 0.82, blue: 0.55, alpha: 1), alpha: 0.13, roughness: 0.08)
        static let frosted = GlassLook(color: NSColor(srgbRed: 0.97, green: 0.97, blue: 0.96, alpha: 1), alpha: 0.24, roughness: 0.5)

        /// The thick base: the same glass, darker and denser, as light travels through more of it.
        var base: GlassLook {
            GlassLook(color: color.blended(withFraction: 0.22, of: NSColor(srgbRed: 0.35, green: 0.48, blue: 0.42, alpha: 1)) ?? color,
                      alpha: min(alpha * 2.6, 0.6), roughness: roughness)
        }
    }

    /// Grazing-angle Fresnel: the glass is clear where you look straight through it and denser, brighter and more
    /// reflective toward the silhouette, the way thick glass reads against a window. Faces turned away from the
    /// viewer (the far wall seen through the near one) get the same falloff.
    private static let fresnelShader = """
        #pragma arguments
        float fresnelPower;
        float edgeAlpha;
        float edgeLift;
        #pragma body
        float facing = abs(dot(normalize(_surface.normal), normalize(_surface.view)));
        float f = pow(1.0 - facing, fresnelPower);
        float a = max(_output.color.a, 0.001);
        float newA = mix(_output.color.a, max(edgeAlpha, _output.color.a), f);
        float3 edge = mix(float3(1.0), _surface.diffuse.rgb, 0.55) * edgeLift * f;
        _output.color.rgb = _output.color.rgb * (newA / a) + edge * newA;
        _output.color.a = newA;
        """

    /// Physically based glass: low roughness so the shoulders and lip catch soft highlights from the environment
    /// and the window light, Fresnel toward the edges (above), alpha blended without depth writes so the far wall
    /// shows through. `base` is the thick base's denser glass. Shelf jars use a rougher surface, so a light can't
    /// draw a hard white streak down their glass over the label.
    static func glassMaterial(base: Bool = false, shelf: Bool = false, look: GlassLook = .clear) -> SCNMaterial {
        let glass = SCNMaterial()
        glass.name = base ? "jar.glass.base" : "jar.glass"
        glass.lightingModel = .physicallyBased
        glass.metalness.contents = NSNumber(value: 0)
        // PBR ignores the scalar `transparency`; opacity has to come through the `transparent` slot.
        glass.transparencyMode = .aOne
        glass.blendMode = .alpha
        // Without depth writes both the near and far walls blend, so the back rim shows through like real glass.
        // Items are opaque and drawn first, so they still hide the glass behind them.
        glass.writesToDepthBuffer = false
        glass.isDoubleSided = false
        glass.shaderModifiers = [.fragment: fresnelShader]
        glass.setValue(NSNumber(value: 3.0), forKey: "fresnelPower")
        glass.setValue(NSNumber(value: base ? 0.42 : 0.5), forKey: "edgeAlpha")
        glass.setValue(NSNumber(value: base ? 0.15 : (shelf ? 0.25 : 0.4)), forKey: "edgeLift")
        apply(base ? look.base : look, to: glass, shelf: shelf)
        return glass
    }

    /// Turns a desk-jar glass material (a sealed jar's copy) into the shelf version: rougher, softer edges.
    static func useShelfGlass(_ glass: SCNMaterial) {
        let roughness = (glass.roughness.contents as? NSNumber)?.doubleValue ?? 0.08
        glass.roughness.contents = NSNumber(value: max(roughness, 0.36))
        glass.setValue(NSNumber(value: glass.name == "jar.glass.base" ? 0.15 : 0.25), forKey: "edgeLift")
    }

    /// A copy of a keepsake material with a faint lift from its own color, so it reads on the shelf.
    static func liftedForShelf(_ material: SCNMaterial) -> SCNMaterial {
        let copy = material.copy() as! SCNMaterial
        copy.emission.contents = material.diffuse.contents
        copy.emission.intensity = 0.3
        return copy
    }

    /// Sets a glass look on a material made by `glassMaterial`.
    static func apply(_ look: GlassLook, to glass: SCNMaterial, shelf: Bool = false) {
        glass.diffuse.contents = look.color
        glass.transparent.contents = NSColor(white: 1, alpha: look.alpha)
        glass.roughness.contents = NSNumber(value: Double(shelf ? max(look.roughness, 0.36) : look.roughness))
    }

    /// Static compound collider following the glass inside: rings of thick box segments up the body, tilted
    /// bands along the shoulder, a thin ring in the neck (thin so items cannot rest on an invisible ledge at the
    /// lip), and a thick slab whose top is the glass floor (the top of the thick base).
    static func makeJarPhysicsBody() -> SCNPhysicsBody {
        let shape = JarLayout.active
        var shapes: [SCNPhysicsShape] = []
        var transforms: [NSValue] = []
        let segments = JarLayout.colliderSegments
        let inset = JarLayout.colliderInset
        let innerFace = shape.innerRadius - inset

        /// One band of segments whose inner face runs from (r0, y0) to (r1, y1) in the profile plane.
        func addBand(from r0: CGFloat, _ y0: CGFloat, to r1: CGFloat, _ y1: CGFloat, thickness: CGFloat) {
            let dr = Float(r1 - r0), dy = Float(y1 - y0)
            let length = (dr * dr + dy * dy).squareRoot()
            let width = 2 * (max(r0, r1) + thickness) * tan(.pi / CGFloat(segments)) + 0.1
            let box = SCNBox(width: width, height: CGFloat(length), length: thickness, chamferRadius: 0)
            let physics = SCNPhysicsShape(geometry: box, options: nil)
            for index in 0..<segments {
                let theta = 2 * Float.pi * Float(index) / Float(segments)
                let radial = SIMD3<Float>(cos(theta), 0, sin(theta))
                // Box Y runs along the glass, box Z points out of the cavity into the glass, X completes the frame.
                let along = (dr * radial + SIMD3(0, dy, 0)) / length
                let out = (dy * radial - SIMD3(0, dr, 0)) / length
                let side = simd_cross(along, out)
                let middle = Float((r0 + r1) / 2) * radial + SIMD3(0, Float((y0 + y1) / 2), 0) + out * Float(thickness / 2)
                let matrix = simd_float4x4(columns: (SIMD4(side, 0), SIMD4(along, 0), SIMD4(out, 0), SIMD4(middle, 1)))
                shapes.append(physics)
                transforms.append(NSValue(scnMatrix4: SCNMatrix4(matrix)))
            }
        }

        if shape.hasShoulder, let s0 = shape.shoulderStart, let s1 = shape.shoulderEnd {
            let neckFace = shape.neckRadius - inset
            addBand(from: innerFace, 0, to: innerFace, s0, thickness: JarLayout.colliderThickness)
            let bands = 5
            for band in 0..<bands {
                let t0 = CGFloat(band) / CGFloat(bands), t1 = CGFloat(band + 1) / CGFloat(bands)
                addBand(from: innerFace + (neckFace - innerFace) * JarShape.shoulderEase(t0), s0 + (s1 - s0) * t0,
                        to: innerFace + (neckFace - innerFace) * JarShape.shoulderEase(t1), s0 + (s1 - s0) * t1,
                        thickness: 1.5)
            }
            addBand(from: neckFace, s1, to: neckFace, shape.height, thickness: JarLayout.colliderLipThickness)
        } else {
            let lipStart = shape.height - JarLayout.colliderLipHeight
            addBand(from: innerFace, 0, to: innerFace, lipStart, thickness: JarLayout.colliderThickness)
            addBand(from: innerFace, lipStart, to: innerFace, shape.height, thickness: JarLayout.colliderLipThickness)
        }

        let slabHeight: CGFloat = 4
        let slab = SCNCylinder(radius: innerFace + JarLayout.colliderThickness, height: slabHeight)
        shapes.append(SCNPhysicsShape(geometry: slab, options: nil))
        transforms.append(NSValue(scnMatrix4: SCNMatrix4MakeTranslation(0, shape.baseThickness - slabHeight / 2, 0)))

        let body = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(shapes: shapes, transforms: transforms))
        body.friction = 0.35
        body.restitution = 0.2
        return body
    }

    // MARK: - Lathe

    /// Jar cross-section as (radius, height) pairs: outer base, rounded heel, straight wall, the rounded shoulder
    /// into the neck (if any), a gentle bead below a rolled lip, then down the inside (neck, shoulder, wall) to the
    /// floor. Height 0 is the jar's base.
    static func jarProfile(_ shape: JarShape) -> [CGPoint] {
        let rIn = shape.innerRadius
        let rOut = shape.outerRadius
        let h = shape.height
        let base = shape.baseThickness
        let heel = shape.heel
        let innerFillet = shape.innerFillet
        let lip = shape.wallThickness / 2
        let beadHeight = shape.beadHeight
        let beadBulge = shape.beadBulge
        let neckIn = shape.neckRadius
        let neckOut = neckIn + shape.wallThickness
        let shoulderSteps = 18

        var points: [CGPoint] = [CGPoint(x: 0, y: 0), CGPoint(x: (rOut - heel) / 2, y: 0)]
        points += arc(center: CGPoint(x: rOut - heel, y: heel), radius: heel, from: -.pi / 2, to: 0, steps: 10)
        if shape.hasShoulder, let s0 = shape.shoulderStart, let s1 = shape.shoulderEnd {
            points.append(CGPoint(x: rOut, y: s0))
            for step in 1...shoulderSteps {
                let t = CGFloat(step) / CGFloat(shoulderSteps)
                points.append(CGPoint(x: rOut + (neckOut - rOut) * JarShape.shoulderEase(t), y: s0 + (s1 - s0) * t))
            }
        }
        points.append(CGPoint(x: neckOut, y: h - beadHeight))
        for step in 1...12 {
            let t = CGFloat(step) / 12
            points.append(CGPoint(x: neckOut + beadBulge * sin(.pi * t), y: h - beadHeight + t * (beadHeight - lip)))
        }
        points += arc(center: CGPoint(x: neckIn + lip, y: h - lip), radius: lip, from: 0, to: .pi, steps: 12).dropFirst()
        if shape.hasShoulder, let s0 = shape.shoulderStart, let s1 = shape.shoulderEnd {
            // The inside follows the outside, one wall thickness in.
            points.append(CGPoint(x: neckIn, y: s1))
            for step in stride(from: shoulderSteps - 1, through: 0, by: -1) {
                let t = CGFloat(step) / CGFloat(shoulderSteps)
                points.append(CGPoint(x: rIn + (neckIn - rIn) * JarShape.shoulderEase(t), y: s0 + (s1 - s0) * t))
            }
        }
        points.append(CGPoint(x: rIn, y: base + innerFillet))
        points += arc(center: CGPoint(x: rIn - innerFillet, y: base + innerFillet), radius: innerFillet,
                      from: 0, to: -.pi / 2, steps: 6).dropFirst()
        points.append(CGPoint(x: (rIn - innerFillet) / 2, y: base))
        points.append(CGPoint(x: 0, y: base))
        return points
    }

    private static func arc(center: CGPoint, radius: CGFloat, from start: CGFloat, to end: CGFloat, steps: Int) -> [CGPoint] {
        (0...steps).map { step in
            let angle = start + (end - start) * CGFloat(step) / CGFloat(steps)
            return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }
    }

    /// Revolves a profile around +Y. Normals come from the profile tangent; the profile's travel direction
    /// keeps the solid on its left, so (dy, -dr) always points out of the glass.
    static func latheGeometry(profile: [CGPoint], segments: Int, baseBelow: CGFloat? = nil) -> SCNGeometry {
        var profileNormals: [CGPoint] = []
        for index in profile.indices {
            let previous = profile[max(index - 1, 0)]
            let next = profile[min(index + 1, profile.count - 1)]
            let tangent = CGPoint(x: next.x - previous.x, y: next.y - previous.y)
            let length = max(hypot(tangent.x, tangent.y), .ulpOfOne)
            profileNormals.append(CGPoint(x: tangent.y / length, y: -tangent.x / length))
        }

        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        let ring = segments + 1
        vertices.reserveCapacity(profile.count * ring)
        normals.reserveCapacity(profile.count * ring)
        for (point, normal) in zip(profile, profileNormals) {
            for step in 0...segments {
                let theta = 2 * CGFloat.pi * CGFloat(step) / CGFloat(segments)
                vertices.append(SCNVector3(point.x * cos(theta), point.y, point.x * sin(theta)))
                normals.append(SCNVector3(normal.x * cos(theta), normal.y, normal.x * sin(theta)))
            }
        }

        // With `baseBelow`, rows entirely below that height (the thick base: bottom, heel and floor) form a second
        // element, so the base can carry its own, denser glass.
        var indices: [Int32] = []
        var baseIndices: [Int32] = []
        indices.reserveCapacity((profile.count - 1) * segments * 6)
        for row in 0..<(profile.count - 1) {
            let isBase = baseBelow.map { max(profile[row].y, profile[row + 1].y) <= $0 } ?? false
            for step in 0..<segments {
                let a = Int32(row * ring + step)
                let b = a + 1
                let c = a + Int32(ring)
                let d = c + 1
                if isBase { baseIndices += [a, c, b, b, c, d] } else { indices += [a, c, b, b, c, d] }
            }
        }
        var elements = [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        if !baseIndices.isEmpty { elements.append(SCNGeometryElement(indices: baseIndices, primitiveType: .triangles)) }

        return SCNGeometry(
            sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)],
            elements: elements
        )
    }
}
