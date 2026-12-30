//
//  ProceduralTextures.swift
//  Grain
//

import AppKit
import CoreGraphics

/// Small, deterministic textures drawn at launch so the scene needs no extra image assets.
enum ProceduralTextures {

    /// Warm oak grain running along the image width. 2:1 to match the desk top.
    static func woodGrain(width: Int = 2048, height: Int = 1024, seed: UInt64 = 7) -> CGImage? {
        guard let context = makeContext(width: width, height: height) else { return nil }
        var rng = SplitMix64(seed: seed)
        let w = CGFloat(width)
        let h = CGFloat(height)

        context.setFillColor(srgb(0.58, 0.40, 0.26))
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))

        // Broad, soft tonal bands across the board.
        var bandY: CGFloat = 0
        while bandY < h {
            let band = CGFloat.random(in: 30...140, using: &rng)
            let tone = CGFloat.random(in: -1...1, using: &rng)
            context.setFillColor(tone > 0
                ? srgb(0.70, 0.49, 0.32, 0.04 + 0.08 * tone)
                : srgb(0.36, 0.22, 0.12, 0.04 - 0.10 * tone))
            context.fill(CGRect(x: 0, y: bandY, width: w, height: band))
            bandY += band
        }

        // Shared low-frequency flow so neighbouring growth lines bend together, like a real board.
        let flowPhaseA = CGFloat.random(in: 0...(2 * .pi), using: &rng)
        let flowPhaseB = CGFloat.random(in: 0...(2 * .pi), using: &rng)
        func flow(_ x: CGFloat) -> CGFloat {
            18 * sin(2 * .pi * x / 1900 + flowPhaseA) + 7 * sin(2 * .pi * x / 650 + flowPhaseB)
        }

        func stroke(_ path: CGPath, color: CGColor, width lineWidth: CGFloat) {
            context.addPath(path)
            context.setStrokeColor(color)
            context.setLineWidth(lineWidth)
            context.strokePath()
        }

        // Growth-ring lines.
        context.setLineCap(.round)
        var ringY: CGFloat = -40
        while ringY < h + 40 {
            ringY += CGFloat.random(in: 5...24, using: &rng)
            let wobble = CGFloat.random(in: 0.5...3, using: &rng)
            let wobbleLength = CGFloat.random(in: 150...500, using: &rng)
            let phase = CGFloat.random(in: 0...(2 * .pi), using: &rng)
            let flowWeight = 0.6 + 0.4 * sin(ringY / h * .pi)

            let path = CGMutablePath()
            for x in stride(from: CGFloat(0), through: w, by: 8) {
                let point = CGPoint(x: x, y: ringY + flow(x) * flowWeight + wobble * sin(2 * .pi * x / wobbleLength + phase))
                if x == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            stroke(path, color: srgb(0.24, 0.13, 0.07, CGFloat.random(in: 0.06...0.20, using: &rng)),
                   width: CGFloat.random(in: 0.8...2.6, using: &rng))
            if Int.random(in: 0..<5, using: &rng) == 0 {
                stroke(path.copy(using: [CGAffineTransform(translationX: 0, y: 2.5)]) ?? path,
                       color: srgb(0.82, 0.62, 0.43, CGFloat.random(in: 0.05...0.09, using: &rng)), width: 1.2)
            }
        }

        // Pores: short dark ticks along the grain.
        for _ in 0..<2600 {
            let x = CGFloat.random(in: 0...w, using: &rng)
            let y = CGFloat.random(in: 0...h, using: &rng) + flow(x) * 0.3
            let length = CGFloat.random(in: 3...14, using: &rng)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + length, y: y + (flow(x + length) - flow(x)) * 0.5))
            stroke(path, color: srgb(0.20, 0.11, 0.05, CGFloat.random(in: 0.06...0.14, using: &rng)),
                   width: CGFloat.random(in: 0.6...1.0, using: &rng))
        }
        return context.makeImage()
    }

    /// Equirectangular image-based lighting: warm ceiling, honey horizon, dark wood below,
    /// plus a soft window and a small lamp glow so the glass has something gentle to reflect.
    static func lightingEnvironment(width: Int = 1024, height: Int = 512) -> CGImage? {
        guard let context = makeContext(width: width, height: height) else { return nil }
        let w = CGFloat(width)
        let h = CGFloat(height)

        let stops: [(CGFloat, CGColor)] = [
            (0.00, srgb(0.18, 0.12, 0.08)),
            (0.36, srgb(0.36, 0.24, 0.16)),
            (0.50, srgb(0.78, 0.58, 0.41)),
            (0.66, srgb(0.95, 0.82, 0.66)),
            (1.00, srgb(1.00, 0.94, 0.85)),
        ]
        if let gradient = CGGradient(colorsSpace: sRGB, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0)) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: h), options: [])
        }

        glow(in: context, center: CGPoint(x: 0.30 * w, y: 0.66 * h), radius: 0.16 * h, color: (1.0, 0.95, 0.86), alpha: 0.85)
        glow(in: context, center: CGPoint(x: 0.72 * w, y: 0.74 * h), radius: 0.07 * h, color: (1.0, 0.80, 0.55), alpha: 0.9)
        return context.makeImage()
    }

    // MARK: - Helpers

    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    private static func makeContext(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    private static func glow(in context: CGContext, center: CGPoint, radius: CGFloat,
                             color: (CGFloat, CGFloat, CGFloat), alpha: CGFloat) {
        let colors = [srgb(color.0, color.1, color.2, alpha), srgb(color.0, color.1, color.2, 0)] as CFArray
        guard let gradient = CGGradient(colorsSpace: sRGB, colors: colors, locations: [0, 1]) else { return }
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: radius, options: [])
    }
}

// MARK: - Room diorama textures

extension ProceduralTextures {

    /// Winter view for the window: cool sky, snowy hills, pine silhouettes and one warm-lit Christmas tree.
    static func winterBackdrop(width: Int = 1024, height: Int = 768, seed: UInt64 = 12) -> CGImage? {
        guard let context = makeContext(width: width, height: height) else { return nil }
        var rng = SplitMix64(seed: seed)
        let w = CGFloat(width)
        let h = CGFloat(height)
        let horizon = 0.34 * h

        // Sky: deep winter blue fading to a pale horizon.
        let skyStops: [(CGFloat, CGColor)] = [
            (0.0, srgb(0.70, 0.79, 0.90)), (0.45, srgb(0.47, 0.60, 0.78)), (1.0, srgb(0.24, 0.35, 0.56)),
        ]
        if let sky = CGGradient(colorsSpace: sRGB, colors: skyStops.map(\.1) as CFArray, locations: skyStops.map(\.0)) {
            context.drawLinearGradient(sky, start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: h), options: [.drawsBeforeStartLocation])
        }

        // Far pine row, hazy.
        var x: CGFloat = -20
        while x < w + 20 {
            let treeHeight = CGFloat.random(in: 60...120, using: &rng)
            pine(in: context, base: CGPoint(x: x, y: horizon - 6), height: treeHeight, color: srgb(0.36, 0.45, 0.56))
            x += CGFloat.random(in: 18...40, using: &rng)
        }

        // Snowy rolling ground.
        let ground = CGMutablePath()
        ground.move(to: CGPoint(x: 0, y: 0))
        ground.addLine(to: CGPoint(x: 0, y: horizon + 8))
        ground.addCurve(to: CGPoint(x: w, y: horizon - 4),
                        control1: CGPoint(x: 0.35 * w, y: horizon + 34), control2: CGPoint(x: 0.65 * w, y: horizon - 28))
        ground.addLine(to: CGPoint(x: w, y: 0))
        ground.closeSubpath()
        context.addPath(ground)
        context.setFillColor(srgb(0.86, 0.90, 0.96))
        context.fillPath()

        // Near pines, darker and larger, leaving room for the lit tree.
        for treeX in [0.08, 0.18, 0.62, 0.74, 0.88, 0.97] as [CGFloat] {
            let treeHeight = CGFloat.random(in: 190...280, using: &rng)
            pine(in: context, base: CGPoint(x: treeX * w, y: horizon - 30), height: treeHeight, color: srgb(0.14, 0.22, 0.24))
        }

        // The warm-lit Christmas tree, center-left, with a soft glow on the snow.
        let treeBase = CGPoint(x: 0.38 * w, y: horizon - 40)
        let treeHeight: CGFloat = 300
        glow(in: context, center: CGPoint(x: treeBase.x, y: treeBase.y + 0.4 * treeHeight), radius: 220,
             color: (1.0, 0.72, 0.38), alpha: 0.35)
        pine(in: context, base: treeBase, height: treeHeight, color: srgb(0.12, 0.26, 0.18))
        for _ in 0..<70 {
            let t = CGFloat.random(in: 0.08...0.92, using: &rng)
            let halfWidth = (1 - t) * treeHeight * 0.34
            let point = CGPoint(x: treeBase.x + CGFloat.random(in: -halfWidth...halfWidth, using: &rng),
                                y: treeBase.y + t * treeHeight)
            let warm = Bool.random(using: &rng)
            context.setFillColor(warm ? srgb(1.0, 0.82, 0.45) : srgb(1.0, 0.62, 0.32))
            context.fillEllipse(in: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6))
        }
        glow(in: context, center: CGPoint(x: treeBase.x, y: treeBase.y + treeHeight + 4), radius: 22,
             color: (1.0, 0.88, 0.55), alpha: 0.9)

        // A few falling flakes.
        context.setFillColor(srgb(1, 1, 1, 0.75))
        for _ in 0..<160 {
            let size = CGFloat.random(in: 1.5...4, using: &rng)
            context.fillEllipse(in: CGRect(x: CGFloat.random(in: 0...w, using: &rng),
                                           y: CGFloat.random(in: horizon...h, using: &rng), width: size, height: size))
        }
        return context.makeImage()
    }

    /// Speckled tan cork.
    static func cork(size: Int = 512, seed: UInt64 = 21) -> CGImage? {
        guard let context = makeContext(width: size, height: size) else { return nil }
        var rng = SplitMix64(seed: seed)
        let s = CGFloat(size)
        context.setFillColor(srgb(0.74, 0.57, 0.39))
        context.fill(CGRect(x: 0, y: 0, width: s, height: s))
        for _ in 0..<5000 {
            let dark = Bool.random(using: &rng)
            let dot = CGFloat.random(in: 1.5...6, using: &rng)
            context.setFillColor(dark
                ? srgb(0.45, 0.31, 0.19, CGFloat.random(in: 0.25...0.6, using: &rng))
                : srgb(0.86, 0.71, 0.52, CGFloat.random(in: 0.2...0.5, using: &rng)))
            context.fillEllipse(in: CGRect(x: CGFloat.random(in: 0...s, using: &rng), y: CGFloat.random(in: 0...s, using: &rng),
                                           width: dot, height: dot * CGFloat.random(in: 0.6...1.4, using: &rng)))
        }
        return context.makeImage()
    }

    /// End grain for the wood-slice coaster: growth rings and a darker bark edge.
    static func woodSlice(size: Int = 512, seed: UInt64 = 33) -> CGImage? {
        guard let context = makeContext(width: size, height: size) else { return nil }
        var rng = SplitMix64(seed: seed)
        let s = CGFloat(size)
        let center = CGPoint(x: s / 2 + 6, y: s / 2 - 4)
        context.setFillColor(srgb(0.38, 0.24, 0.14))
        context.fillEllipse(in: CGRect(x: 0, y: 0, width: s, height: s))
        context.setFillColor(srgb(0.80, 0.63, 0.43))
        context.fillEllipse(in: CGRect(x: 12, y: 12, width: s - 24, height: s - 24))
        var radius: CGFloat = 6
        context.setLineWidth(1.6)
        while radius < s / 2 - 16 {
            context.setStrokeColor(srgb(0.55, 0.38, 0.23, CGFloat.random(in: 0.25...0.6, using: &rng)))
            context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius * 0.97,
                                             width: radius * 2, height: radius * 1.94))
            radius += CGFloat.random(in: 5...14, using: &rng)
        }
        return context.makeImage()
    }

    /// Kraft-paper label with a hand-stamped month, laid out in `width` × `height` and drawn `scale` times as fine.
    static func kraftLabel(_ text: String, width: Int = 256, height: Int = 128, scale: Int = 2) -> CGImage? {
        guard let context = makeContext(width: width * scale, height: height * scale) else { return nil }
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(srgb(0.78, 0.65, 0.47))
        context.fill(bounds)
        context.setStrokeColor(srgb(0.45, 0.33, 0.22, 0.6))
        context.setLineWidth(4)
        context.stroke(bounds.insetBy(dx: 10, dy: 10))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let font = NSFont.systemFont(ofSize: 58, weight: .bold)
        let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 58) } ?? font
        let attributes: [NSAttributedString.Key: Any] = [
            .font: rounded,
            .foregroundColor: NSColor(srgbRed: 0.13, green: 0.07, blue: 0.04, alpha: 1),
            .kern: 4,
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        string.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    private static func pine(in context: CGContext, base: CGPoint, height: CGFloat, color: CGColor) {
        let tiers = 4
        let width = height * 0.68
        context.setFillColor(color)
        context.fill(CGRect(x: base.x - width * 0.05, y: base.y, width: width * 0.1, height: height * 0.12))
        for tier in 0..<tiers {
            let t = CGFloat(tier) / CGFloat(tiers)
            let bottom = base.y + height * (0.1 + 0.62 * t)
            let tierWidth = width * (1 - 0.6 * t)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: base.x - tierWidth / 2, y: bottom))
            path.addLine(to: CGPoint(x: base.x + tierWidth / 2, y: bottom))
            path.addLine(to: CGPoint(x: base.x, y: min(bottom + height * 0.42, base.y + height)))
            path.closeSubpath()
            context.addPath(path)
            context.fillPath()
        }
    }
}

/// Deterministic generator so the wood grain looks the same on every launch.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
