//
//  MatteMaterialProcessor.swift
//  Grain
//

import AppKit
import SceneKit

/// Earthy palette for models that arrive without any color of their own.
enum GrainPalette {
    static let terracotta = NSColor(srgbRed: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255, alpha: 1)  // #D97757
    static let forestGreen = NSColor(srgbRed: 0x2F / 255, green: 0x52 / 255, blue: 0x3B / 255, alpha: 1) // #2F523B
    static let honeyYellow = NSColor(srgbRed: 0xE2 / 255, green: 0xA6 / 255, blue: 0x3E / 255, alpha: 1) // #E2A63E
    static let warmWhite = NSColor(srgbRed: 0xF3 / 255, green: 0xEA / 255, blue: 0xDB / 255, alpha: 1)   // #F3EADB
}

/// Gives every imported model the same warm, matte, physically based finish.
///
/// The decision is made per model, not per material: a model counts as *untextured* only when none of
/// its materials carries a texture and every material is a neutral gray/white. That keeps deliberate
/// grays (like a piano's white keys sitting next to colored parts) from being repainted.
enum MatteMaterialProcessor {
    static let roughness: CGFloat = 0.8
    static let paletteRoughness: CGFloat = 0.85
    static let metalnessCeiling: CGFloat = 0.1
    /// Metalness used when the source drove metalness from a texture we no longer sample.
    static let texturedMetalness: CGFloat = 0.05

    enum Treatment: String {
        case authoredTouchUp = "authored colors kept, matte touch-up"
        case palette = "untextured, matte palette applied"
    }

    struct Report: CustomStringConvertible {
        let treatment: Treatment
        let materialCount: Int
        let texturedMaterialCount: Int

        var description: String {
            "\(treatment.rawValue) (\(materialCount) materials, \(texturedMaterialCount) textured)"
        }
    }

    @discardableResult
    static func apply(to root: SCNNode, fallbackColor: NSColor) -> Report {
        var geometries: [SCNGeometry] = []
        root.enumerateHierarchy { node, _ in
            if let geometry = node.geometry { geometries.append(geometry) }
        }
        let materials = geometries.flatMap(\.materials)
        let texturedCount = materials.filter { hasImageContents($0) }.count
        let hasAuthoredLook = materials.contains { hasImageContents($0) || !hasNeutralDiffuse($0) }

        if hasAuthoredLook {
            for material in materials { applyMatteTouchUp(material) }
            return Report(treatment: .authoredTouchUp, materialCount: materials.count, texturedMaterialCount: texturedCount)
        }

        for geometry in geometries {
            let doubleSided = geometry.materials.contains(where: \.isDoubleSided)
            geometry.materials = [paletteMaterial(color: fallbackColor, doubleSided: doubleSided)]
        }
        return Report(treatment: .palette, materialCount: materials.count, texturedMaterialCount: 0)
    }

    // MARK: - Treatments

    /// Keeps base color, normal, occlusion and opacity slots; only flattens the shine.
    private static func applyMatteTouchUp(_ material: SCNMaterial) {
        let sourceRoughness = scalarValue(of: material.roughness) ?? 0
        let sourceMetalness = scalarValue(of: material.metalness)

        material.lightingModel = .physicallyBased
        material.roughness.contents = NSNumber(value: Double(max(sourceRoughness, roughness)))
        let metalness = sourceMetalness.map { min(max($0, 0), 1) * metalnessCeiling } ?? texturedMetalness
        material.metalness.contents = NSNumber(value: Double(metalness))
        material.clearCoat.contents = NSNumber(value: 0)
        material.emission.contents = NSColor.black
        material.selfIllumination.contents = NSColor.black
    }

    private static func paletteMaterial(color: NSColor, doubleSided: Bool) -> SCNMaterial {
        let material = SCNMaterial()
        material.name = "grain.matte"
        material.lightingModel = .physicallyBased
        material.diffuse.contents = color
        material.roughness.contents = NSNumber(value: Double(paletteRoughness))
        material.metalness.contents = NSNumber(value: 0)
        material.isDoubleSided = doubleSided
        return material
    }

    // MARK: - Classification

    private static func imageSlots(of material: SCNMaterial) -> [SCNMaterialProperty] {
        [material.diffuse, material.normal, material.roughness, material.metalness,
         material.ambientOcclusion, material.emission, material.multiply, material.transparent]
    }

    /// Anything that is not a plain color or number is an image source (URL, NSImage, CGImage, MDLTexture...).
    private static func hasImageContents(_ material: SCNMaterial) -> Bool {
        imageSlots(of: material).contains { property in
            guard let contents = property.contents else { return false }
            return !(contents is NSColor) && !(contents is NSNumber)
        }
    }

    private static func hasNeutralDiffuse(_ material: SCNMaterial) -> Bool {
        guard let contents = material.diffuse.contents else { return true }
        if contents is NSNumber { return true }
        guard let color = (contents as? NSColor)?.usingColorSpace(.sRGB) else { return false }
        let channels = [color.redComponent, color.greenComponent, color.blueComponent]
        return (channels.max()! - channels.min()!) < 0.06
    }

    private static func scalarValue(of property: SCNMaterialProperty) -> CGFloat? {
        switch property.contents {
        case let number as NSNumber:
            return CGFloat(number.doubleValue)
        case let color as NSColor:
            return color.usingColorSpace(.genericGray)?.whiteComponent
        default:
            return nil
        }
    }
}
