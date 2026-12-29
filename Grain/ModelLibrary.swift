//
//  ModelLibrary.swift
//  Grain
//

import Foundation
import SceneKit
import simd

/// A normalized, ready-to-clone model: Y-up, centered on its origin, in scene units (centimeters),
/// with matte materials and a precomputed convex-hull collision shape.
struct ItemPrototype {
    let item: JarItem
    /// Template node; never added to the scene itself. `clone()` shares its geometry and materials.
    let template: SCNNode
    let physicsShape: SCNPhysicsShape
    /// Axis-aligned size in centimeters.
    let size: SIMD3<Float>
    let hullPointCount: Int
    let materialReport: MatteMaterialProcessor.Report

    var boundingRadius: Float { simd_length(size) / 2 }
    var smallestHalfExtent: Float { size.min() / 2 }
}

enum ModelLibrary {
    /// The scene is authored in centimeters; the USDZ files are in meters.
    static let sceneUnitsPerMeter: Float = 100

    /// Every keepsake is a charm: this fraction of its file's real-world size, so a month of drops (about 75)
    /// settles below the seated cork. Measured: at 0.78 only ~36 fit; at 0.58, 75 settle with room to spare.
    static let charmScale: Float = 0.58

    /// Size relative to the file's real-world size: the charm scale, with a per-model trim so the keepsakes read
    /// as one set in the jar.
    static func sizeFactor(for item: JarItem) -> Float {
        switch item {
        case .code: charmScale * 0.82  // Clawd ran large beside the dumbbell and piano
        default: charmScale
        }
    }
    /// Collision margin in centimeters. SceneKit's default (0.04 units) is fine at this scale; stated for clarity.
    static let collisionMargin: CGFloat = 0.04
    /// Directions sampled to build the reduced hull. More directions = tighter hull, slower contacts.
    static let hullDirectionCount = 128

    enum LoadError: LocalizedError {
        case missingResource(String)
        case noGeometry(String)

        var errorDescription: String? {
            switch self {
            case .missingResource(let name): "Missing bundled resource \(name)"
            case .noGeometry(let name): "\(name) contains no renderable geometry"
            }
        }
    }

    /// Loads a scene baked by scripts/build_room.py (room_shell, desk). Unlike the keepsake models these are
    /// already Y-up and in centimeters, so they are used exactly as exported: no up-axis fix, no scaling,
    /// and nothing stripped (the room's anchors are empty transforms that must survive).
    static func loadBakedScene(named name: String, in bundle: Bundle = .main) throws -> SCNNode {
        guard let url = bundle.url(forResource: name, withExtension: "usdz") else {
            throw LoadError.missingResource("\(name).usdz")
        }
        let source = try SCNScene(url: url, options: nil)
        let root = SCNNode()
        root.name = name
        for child in source.rootNode.childNodes {
            root.addChildNode(child)
        }
        return root
    }

    static func loadPrototype(for item: JarItem, in bundle: Bundle = .main) throws -> ItemPrototype {
        let fileName = "\(item.resourceName).usdz"
        guard let url = bundle.url(forResource: item.resourceName, withExtension: "usdz") else {
            throw LoadError.missingResource(fileName)
        }
        let source = try SCNScene(url: url, options: nil)

        // 1. Keep geometry only. Blender's USD export also carries a DomeLight and material scopes.
        let model = SCNNode()
        for child in source.rootNode.childNodes {
            model.addChildNode(child)
        }
        stripNonGeometry(from: model)

        // 2. SceneKit does not reorient Z-up USD files, so rotate the stage's up axis onto +Y.
        let oriented = SCNNode()
        model.simdOrientation = upAxisCorrection(for: source)
        oriented.addChildNode(model)

        // 3. Matte PBR pass.
        let report = MatteMaterialProcessor.apply(to: model, fallbackColor: item.fallbackColor)

        // 4. Center on the true vertex bounds and convert meters to centimeters.
        let points = vertexPositions(in: model, relativeTo: oriented)
        guard let first = points.first else { throw LoadError.noGeometry(fileName) }
        var lower = first
        var upper = first
        for point in points {
            lower = simd_min(lower, point)
            upper = simd_max(upper, point)
        }
        let center = (lower + upper) / 2
        // The same scale feeds the collision hull and the reported size below, so the hull keeps hugging the mesh.
        let scale = sceneUnitsPerMeter * sizeFactor(for: item)
        oriented.simdScale = SIMD3(repeating: scale)
        oriented.simdPosition = -center * scale

        let template = SCNNode()
        template.name = "jarItem.\(item.rawValue)"
        template.addChildNode(oriented)

        // 5. Collision hull from a reduced set of extreme points, already in item space.
        let hullPoints = supportPoints(of: points.map { ($0 - center) * scale })
        let shape = convexHullShape(through: hullPoints)

        return ItemPrototype(
            item: item,
            template: template,
            physicsShape: shape,
            size: (upper - lower) * scale,
            hullPointCount: hullPoints.count,
            materialReport: report
        )
    }

    // MARK: - Scene cleanup

    private static func stripNonGeometry(from node: SCNNode) {
        for child in node.childNodes {
            stripNonGeometry(from: child)
            child.light = nil
            child.camera = nil
            child.removeAllAnimations()
            if child.geometry == nil && child.childNodes.isEmpty {
                child.removeFromParentNode()
            }
        }
    }

    private static func upAxisCorrection(for scene: SCNScene) -> simd_quatf {
        let identity = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
        guard let value = scene.attribute(forKey: SCNScene.Attribute.upAxis.rawValue) as? NSValue else {
            return identity
        }
        let up = value.scnVector3Value
        let axis = SIMD3<Float>(Float(up.x), Float(up.y), Float(up.z))
        guard simd_length(axis) > 0.5 else { return identity }
        return simd_quatf(from: simd_normalize(axis), to: SIMD3(0, 1, 0))
    }

    // MARK: - Geometry sampling

    private static func vertexPositions(in root: SCNNode, relativeTo space: SCNNode) -> [SIMD3<Float>] {
        var result: [SIMD3<Float>] = []
        root.enumerateHierarchy { node, _ in
            guard let geometry = node.geometry else { return }
            let toSpace = node.simdConvertTransform(matrix_identity_float4x4, to: space)
            for local in positions(of: geometry) {
                let world = toSpace * SIMD4(local, 1)
                result.append(SIMD3(world.x, world.y, world.z))
            }
        }
        return result
    }

    static func positions(of geometry: SCNGeometry) -> [SIMD3<Float>] {
        guard let source = geometry.sources(for: .vertex).first,
              source.usesFloatComponents,
              source.componentsPerVector >= 3 else { return [] }

        let count = source.vectorCount
        let stride = source.dataStride
        let offset = source.dataOffset
        let componentSize = source.bytesPerComponent
        var result: [SIMD3<Float>] = []
        result.reserveCapacity(count)

        source.data.withUnsafeBytes { raw in
            guard raw.count >= offset + max(count - 1, 0) * stride + 3 * componentSize else { return }
            for index in 0..<count {
                let base = offset + index * stride
                switch componentSize {
                case MemoryLayout<Float>.size:
                    result.append(SIMD3(
                        raw.loadUnaligned(fromByteOffset: base, as: Float.self),
                        raw.loadUnaligned(fromByteOffset: base + 4, as: Float.self),
                        raw.loadUnaligned(fromByteOffset: base + 8, as: Float.self)))
                case MemoryLayout<Double>.size:
                    result.append(SIMD3(
                        Float(raw.loadUnaligned(fromByteOffset: base, as: Double.self)),
                        Float(raw.loadUnaligned(fromByteOffset: base + 8, as: Double.self)),
                        Float(raw.loadUnaligned(fromByteOffset: base + 16, as: Double.self))))
                default:
                    return
                }
            }
        }
        return result
    }

    /// A triangle element's corners as indices into the vertex positions, three per triangle (empty for any other
    /// primitive). USD models index positions, normals and UVs separately; positions are the first channel.
    static func vertexIndices(of element: SCNGeometryElement) -> [Int] {
        guard element.primitiveType == .triangles, element.bytesPerIndex == 2 || element.bytesPerIndex == 4 else { return [] }
        let size = element.bytesPerIndex, corners = element.primitiveCount * 3
        let step = element.hasInterleavedIndicesChannels ? max(element.indicesChannelCount, 1) : 1
        return element.data.withUnsafeBytes { raw in
            guard corners > 0, raw.count >= ((corners - 1) * step + 1) * size else { return [] }
            return (0..<corners).map { corner in
                let offset = corner * step * size
                return size == 2 ? Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                                 : Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
            }
        }
    }

    // MARK: - Collision hull

    /// The extreme vertex along each of `hullDirectionCount` evenly spread directions (a Fibonacci sphere).
    /// Every selected point lies on the true hull, so the reduced hull sits just inside the real silhouette
    /// while staying cheap for the solver, even for the 7.6k-vertex piano.
    private static func supportPoints(of points: [SIMD3<Float>]) -> [SIMD3<Float>] {
        guard points.count > hullDirectionCount else { return points }
        let golden = Float.pi * (3 - Float(5).squareRoot())
        var chosen = Set<Int>()
        for k in 0..<hullDirectionCount {
            let y = 1 - (Float(k) + 0.5) / Float(hullDirectionCount) * 2
            let ring = (1 - y * y).squareRoot()
            let theta = golden * Float(k)
            let direction = SIMD3(cos(theta) * ring, y, sin(theta) * ring)

            var bestIndex = 0
            var bestDot = -Float.greatestFiniteMagnitude
            for index in points.indices {
                let d = simd_dot(points[index], direction)
                if d > bestDot {
                    bestDot = d
                    bestIndex = index
                }
            }
            chosen.insert(bestIndex)
        }
        return chosen.sorted().map { points[$0] }
    }

    private static func convexHullShape(through points: [SIMD3<Float>]) -> SCNPhysicsShape {
        let source = SCNGeometrySource(vertices: points.map { SCNVector3($0) })
        var indices = (0..<Int32(points.count)).map { $0 }
        while indices.count % 3 != 0 { indices.append(indices[indices.count - 1]) }
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let cloud = SCNGeometry(sources: [source], elements: [element])
        return SCNPhysicsShape(geometry: cloud, options: [
            .type: SCNPhysicsShape.ShapeType.convexHull,
            .collisionMargin: collisionMargin,
        ])
    }
}
