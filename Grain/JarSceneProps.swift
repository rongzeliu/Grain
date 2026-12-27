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

    // Active jar: 16 cm outer diameter, 19 cm tall.
    static let active = JarShape(innerRadius: 7.65, wallThickness: 0.35, height: 0.19 * m, baseThickness: 1.0,
                                 heel: 1.3, innerFillet: 0.5, beadHeight: 1.5, beadBulge: 0.2)
    static var innerRadius: CGFloat { active.innerRadius }
    static var outerRadius: CGFloat { active.outerRadius }
    static var height: CGFloat { active.height }
    static var baseThickness: CGFloat { active.baseThickness }
    /// The jar stands a hair above its anchor (the coaster top) so the glass never z-fights with the wood.
    static let jarLift: CGFloat = 0.05

    // Cork lid
    static let corkRadius = 0.075 * m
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
    var outerRadius: CGFloat { innerRadius + wallThickness }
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
    /// its pillars' colors in proportion to how many goals of each pillar the month logged. A month in
    /// `snapshots` (a jar sealed this session, with its real keepsakes) uses that node instead.
    static func makeMonthJars(_ months: [ArchivedMonth], on slots: [SIMD3<Float>], facing viewer: SIMD2<Float>,
                              snapshots: [String: SCNNode] = [:]) -> SCNNode {
        let group = SCNNode()
        group.name = "monthJars"
        let shape = JarLayout.active
        let jarGeometry = latheGeometry(profile: jarProfile(shape), segments: 72)
        jarGeometry.materials = [glassMaterial()]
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

            body.addChildNode(SCNNode(geometry: jarGeometry))
            let lid = SCNNode(geometry: cork)
            lid.position = SCNVector3(0, JarLayout.sealedCorkY, 0)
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
            geometry.materials = [matte(pillar.nsColor, name: "monthJar.mini.\(pillar.rawValue)")]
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
        let geometry = latheGeometry(profile: jarProfile(JarLayout.active), segments: 120)
        geometry.materials = [glassMaterial()]

        // Built with its base center at the origin; the controller places it on the jar anchor.
        let jar = node(geometry, "jar", at: SCNVector3(0, 0, 0),
                       // SceneKit shadows are opaque; a solid jar-shaped shadow would read as a tin can, not glass.
                       castsShadow: false)
        jar.physicsBody = makeJarPhysicsBody()
        return jar
    }

    static func glassMaterial() -> SCNMaterial {
        let glass = SCNMaterial()
        glass.name = "jar.glass"
        glass.lightingModel = .physicallyBased
        glass.diffuse.contents = NSColor(srgbRed: 0.93, green: 0.97, blue: 0.95, alpha: 1)
        glass.metalness.contents = NSNumber(value: 0)
        glass.roughness.contents = NSNumber(value: 0.12)
        // PBR ignores the scalar `transparency`; opacity has to come through the `transparent` slot.
        glass.transparent.contents = NSColor(white: 1, alpha: 0.13)
        glass.transparencyMode = .aOne
        glass.blendMode = .alpha
        // Without depth writes both the near and far walls blend, so the back rim shows through like real glass.
        // Items are opaque and drawn first, so they still hide the glass behind them.
        glass.writesToDepthBuffer = false
        glass.isDoubleSided = false
        return glass
    }

    /// Static compound collider: a ring of thick box segments for the walls (thin near the lip so items
    /// cannot rest on an invisible ledge) and a thick slab whose top is the glass floor.
    static func makeJarPhysicsBody() -> SCNPhysicsBody {
        var shapes: [SCNPhysicsShape] = []
        var transforms: [NSValue] = []
        let segments = JarLayout.colliderSegments
        let innerFace = JarLayout.innerRadius - JarLayout.colliderInset

        func addRing(thickness: CGFloat, from bottom: CGFloat, to top: CGFloat) {
            let width = 2 * (innerFace + thickness) * tan(.pi / CGFloat(segments)) + 0.1
            let box = SCNBox(width: width, height: top - bottom, length: thickness, chamferRadius: 0)
            let shape = SCNPhysicsShape(geometry: box, options: nil)
            for index in 0..<segments {
                let theta = 2 * CGFloat.pi * CGFloat(index) / CGFloat(segments)
                let placement = SCNNode()
                placement.position = SCNVector3((innerFace + thickness / 2) * cos(theta),
                                                (bottom + top) / 2,
                                                (innerFace + thickness / 2) * sin(theta))
                // Local +Z (the box's thickness) points radially outward.
                placement.eulerAngles.y = .pi / 2 - theta
                shapes.append(shape)
                transforms.append(NSValue(scnMatrix4: placement.transform))
            }
        }

        let lipStart = JarLayout.height - JarLayout.colliderLipHeight
        addRing(thickness: JarLayout.colliderThickness, from: 0, to: lipStart)
        addRing(thickness: JarLayout.colliderLipThickness, from: lipStart, to: JarLayout.height)

        let slabHeight: CGFloat = 4
        let slab = SCNCylinder(radius: innerFace + JarLayout.colliderThickness, height: slabHeight)
        shapes.append(SCNPhysicsShape(geometry: slab, options: nil))
        transforms.append(NSValue(scnMatrix4: SCNMatrix4MakeTranslation(0, JarLayout.baseThickness - slabHeight / 2, 0)))

        let body = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(shapes: shapes, transforms: transforms))
        body.friction = 0.35
        body.restitution = 0.2
        return body
    }

    // MARK: - Lathe

    /// Jar cross-section as (radius, height) pairs: outer base, rounded heel, straight wall, a gentle bead
    /// below a rolled lip, then down the inside to the floor. Height 0 is the jar's base.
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

        var points: [CGPoint] = [CGPoint(x: 0, y: 0), CGPoint(x: (rOut - heel) / 2, y: 0)]
        points += arc(center: CGPoint(x: rOut - heel, y: heel), radius: heel, from: -.pi / 2, to: 0, steps: 10)
        points.append(CGPoint(x: rOut, y: h - beadHeight))
        for step in 1...12 {
            let t = CGFloat(step) / 12
            points.append(CGPoint(x: rOut + beadBulge * sin(.pi * t), y: h - beadHeight + t * (beadHeight - lip)))
        }
        points += arc(center: CGPoint(x: rIn + lip, y: h - lip), radius: lip, from: 0, to: .pi, steps: 12).dropFirst()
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
    static func latheGeometry(profile: [CGPoint], segments: Int) -> SCNGeometry {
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

        var indices: [Int32] = []
        indices.reserveCapacity((profile.count - 1) * segments * 6)
        for row in 0..<(profile.count - 1) {
            for step in 0..<segments {
                let a = Int32(row * ring + step)
                let b = a + 1
                let c = a + Int32(ring)
                let d = c + 1
                indices += [a, c, b, b, c, d]
            }
        }

        return SCNGeometry(
            sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
    }
}
