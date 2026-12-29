//
//  ShelfCharms.swift
//  Grain
//

import SceneKit
import simd

/// The keepsakes inside a sealed shelf jar: the real models, frozen. They come from the poses saved when the month
/// was sealed; a month without any (sealed before poses were kept) gets a pile laid out from its counts, the same
/// one every launch. Either way they're plain nodes with no physics, and every charm of a kind on the shelf shares one
/// mesh and its materials.
///
/// Everything here is in pivot coordinates: the jar's axis, with the origin at its middle height.
enum ShelfCharms {
    /// One jar's charms. `template` returns the shelf's shared model of a keepsake, to clone (nil if missing).
    static func makeNode(for month: ArchivedMonth, template: (JarItem) -> SCNNode?) -> SCNNode {
        let contents = SCNNode()
        contents.name = "sealedCharms"
        var poses = (month.charms ?? []).compactMap { saved -> Pose? in
            guard let item = JarItem(rawValue: saved.item), let transform = saved.worldTransform else { return nil }
            return Pose(item: item, transform: transform)
        }
        if poses.isEmpty { poses = arrangedPile(for: month, template: template) }
        var top = -Float.greatestFiniteMagnitude
        for pose in poses {
            guard let node = template(pose.item)?.clone() else { continue }
            node.simdTransform = pose.transform
            contents.addChildNode(node)
            let (lo, hi) = node.boundingBox
            for x in [lo.x, hi.x] { for y in [lo.y, hi.y] { for z in [lo.z, hi.z] {
                top = max(top, (pose.transform * SIMD4(Float(x), Float(y), Float(z), 1)).y)
            }}}
        }
        // A pile that reaches the cork draws in toward the jar's floor, as it does when the ritual seats the cork.
        let limit = JarSceneController.corkBottomClearanceY, floor = JarSceneController.jarFloorY
        if top > limit + 0.05 {
            let scale = max(JarSceneController.minimumTuckScale, (limit - floor) / (top - floor))
            var tuck = simd_float4x4(diagonal: SIMD4(scale, scale, scale, 1))
            tuck.columns.3.y = floor * (1 - scale)
            for node in contents.childNodes { node.simdTransform = tuck * node.simdTransform }
        }
        return contents
    }

    private struct Pose {
        let item: JarItem
        let transform: simd_float4x4
    }

    // MARK: - Months without saved poses

    /// How many charms each pillar gets: its count, or its share of `limit` (largest remainder, at least one per
    /// pillar that has entries) in a month that logged more than a jar holds.
    static func counts(for counts: [Pillar: Int], limit: Int) -> [(Pillar, Int)] {
        let present = Pillar.allCases.filter { counts[$0, default: 0] > 0 }
        let total = present.reduce(0) { $0 + counts[$1, default: 0] }
        guard total > limit else { return present.map { ($0, counts[$0, default: 0]) } }
        let spare = max(limit - present.count, 0)  // one each is guaranteed
        var shares = present.map { pillar -> (Pillar, Int, Double) in
            let exact = Double(counts[pillar, default: 0]) / Double(total) * Double(spare)
            return (pillar, 1 + Int(exact), exact - exact.rounded(.down))
        }
        var leftover = limit - shares.reduce(0) { $0 + $1.1 }
        for index in shares.indices.sorted(by: { shares[$0].2 > shares[$1].2 }) where leftover > 0 {
            shares[index].1 += 1
            leftover -= 1
        }
        return shares.map { ($0.0, $0.1) }
    }

    /// Lowers the month's charms into the jar one by one onto a height map of the pile so far, each in the lowest
    /// of a few random spots and turns, so they rest on each other without overlapping. Ones that no longer
    /// fit under the cork are left out: the jar is simply full. Seeded by the month.
    private static func arrangedPile(for month: ArchivedMonth, template: (JarItem) -> SCNNode?) -> [Pose] {
        var charms: [JarItem] = []
        for (pillar, count) in counts(for: month.pillarCounts, limit: JarSceneController.itemCapacity) {
            charms += Array(repeating: pillar.item, count: count)
        }
        var rng = SplitMix64(seed: month.id.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 })
        charms.shuffle(using: &rng)

        var surfaces: [JarItem: [SIMD3<Float>]] = [:]
        for item in Set(charms) {
            if let points = template(item).map(surfacePoints), !points.isEmpty { surfaces[item] = points }
        }

        let radius = Float(JarLayout.innerRadius) - 0.15
        let neckRadius = Float(JarLayout.active.neckInnerRadius ?? JarLayout.innerRadius) - 0.15
        let shoulderY = Float((JarLayout.active.shoulderStart ?? JarLayout.height) - JarLayout.height / 2)
        let side = Int((radius * 2 / cell).rounded(.up)) + 1
        var heights = [Float](repeating: JarSceneController.jarFloorY, count: side * side)
        var poses: [Pose] = []

        for item in charms {
            guard let points = surfaces[item] else { continue }
            let reach = points.reduce(Float(0)) { max($0, simd_length($1)) }
            var best: (top: Float, transform: simd_float4x4, tops: [Int: Float])?
            for _ in 0..<triesPerCharm {
                // Flat on one of its six sides, turned any way, leaning a little.
                let faces = [simd_quatf(angle: 0, axis: SIMD3(1, 0, 0)), simd_quatf(angle: .pi, axis: SIMD3(1, 0, 0)),
                             simd_quatf(angle: .pi / 2, axis: SIMD3(1, 0, 0)), simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0)),
                             simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)), simd_quatf(angle: -.pi / 2, axis: SIMD3(0, 0, 1))]
                let leanTurn = Float.random(in: 0..<(2 * .pi), using: &rng)
                let turn = simd_quatf(angle: .random(in: 0...0.35, using: &rng), axis: SIMD3(cos(leanTurn), 0, sin(leanTurn)))
                    * simd_quatf(angle: .random(in: 0..<(2 * .pi), using: &rng), axis: SIMD3(0, 1, 0))
                    * faces[Int.random(in: 0..<faces.count, using: &rng)]
                let spotTurn = Float.random(in: 0..<(2 * .pi), using: &rng)
                let spot = (radius - reach * 0.45) * Float.random(in: 0...1, using: &rng).squareRoot()
                let center = SIMD3(spot * cos(spotTurn), 0, spot * sin(spotTurn))

                let matrix = simd_float3x3(turn)
                var bottoms: [Int: Float] = [:], tops: [Int: Float] = [:]
                var lift = -Float.greatestFiniteMagnitude, top = lift, widest = Float(0), fits = true
                for point in points {
                    let p = matrix * point + center
                    let out = simd_length(SIMD2(p.x, p.z))
                    guard out < radius else { fits = false; break }
                    widest = max(widest, out)
                    let index = Int((p.z + radius) / cell) * side + Int((p.x + radius) / cell)
                    bottoms[index] = min(bottoms[index] ?? p.y, p.y)
                    tops[index] = max(tops[index] ?? p.y, p.y)
                    top = max(top, p.y)
                }
                guard fits else { continue }
                for (index, bottom) in bottoms { lift = max(lift, heights[index] - bottom) }
                guard top + lift < JarSceneController.corkBottomClearanceY else { continue }  // no room under the cork
                if top + lift > shoulderY, widest > neckRadius { continue }  // the glass narrows up there
                if let best, best.top <= top + lift { continue }
                var transform = simd_float4x4(turn)
                transform.columns.3 = SIMD4(center.x, lift, center.z, 1)
                best = (top + lift, transform, tops.mapValues { $0 + lift })
            }
            guard let best else { continue }
            for (index, top) in best.tops { heights[index] = max(heights[index], top) }
            poses.append(Pose(item: item, transform: best.transform))
        }
        return poses
    }

    /// Height map cell, and the spacing of the points a model is measured by, in centimeters.
    private static let cell: Float = 0.5
    private static let triesPerCharm = 60

    /// Points over a model's surface, about one per cell of space it passes through.
    private static func surfacePoints(of model: SCNNode) -> [SIMD3<Float>] {
        var seen = Set<SIMD3<Int32>>()
        var points: [SIMD3<Float>] = []
        func add(_ p: SIMD3<Float>) {
            if seen.insert(SIMD3<Int32>((p / cell).rounded(.down))).inserted { points.append(p) }
        }
        model.enumerateHierarchy { node, _ in
            guard let geometry = node.geometry else { return }
            let toModel = node.simdConvertTransform(matrix_identity_float4x4, to: model)
            let vertices = ModelLibrary.positions(of: geometry).map { v -> SIMD3<Float> in
                let p = toModel * SIMD4(v, 1)
                return SIMD3(p.x, p.y, p.z)
            }
            for element in geometry.elements {
                let corners = ModelLibrary.vertexIndices(of: element)
                for start in stride(from: 0, to: corners.count, by: 3) where corners[start..<(start + 3)].allSatisfy({ $0 < vertices.count }) {
                    let (p, q, r) = (vertices[corners[start]], vertices[corners[start + 1]], vertices[corners[start + 2]])
                    let longest = max(simd_distance(p, q), simd_distance(q, r), simd_distance(r, p))
                    let steps = max(1, Int((longest / (cell * 0.8)).rounded(.up)))
                    for i in 0...steps { for j in 0...(steps - i) {
                        let u = Float(i) / Float(steps), v = Float(j) / Float(steps)
                        add(p + (q - p) * u + (r - p) * v)
                    }}
                }
            }
        }
        return points
    }
}
