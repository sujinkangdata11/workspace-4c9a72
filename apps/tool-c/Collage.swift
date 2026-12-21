import AppKit

protocol EditableArtScene {
    var height: CGFloat { get }
    var images: [String: CGImage] { get }
    func renderEditing(width: Int, height: Int, layout: [CoverPlacement]) throws -> CGImage
}

struct SalesPalette {
    let accent: NSColor
    let pale: NSColor
    let secondary: NSColor
    init(_ name: String) {
        switch name {
        case "sage": accent = NSColor(red: 0.24, green: 0.40, blue: 0.30, alpha: 1); pale = NSColor(red: 0.93, green: 0.96, blue: 0.91, alpha: 1); secondary = NSColor(red: 0.78, green: 0.86, blue: 0.72, alpha: 1)
        case "blue": accent = NSColor(red: 0.23, green: 0.40, blue: 0.62, alpha: 1); pale = NSColor(red: 0.93, green: 0.96, blue: 0.99, alpha: 1); secondary = NSColor(red: 0.78, green: 0.85, blue: 0.94, alpha: 1)
        default: accent = NSColor(red: 0.65, green: 0.24, blue: 0.31, alpha: 1); pale = NSColor(red: 1, green: 0.94, blue: 0.95, alpha: 1); secondary = NSColor(red: 0.94, green: 0.75, blue: 0.79, alpha: 1)
        }
    }
}

/// The still cover and movie share this layout and the exact same PNG layers.
final class CollageScene: EditableArtScene {
    struct Sprite { let filename: String; let image: CGImage; let x: CGFloat; let y: CGFloat; let size: CGFloat; let rotation: CGFloat }
    let settings: StudioSettings
    let total: Int
    let height: CGFloat
    let background: CGImage
    let placements: [CoverPlacement]
    let images: [String: CGImage]

    init(urls: [URL], settings: StudioSettings, loadAllAssets: Bool = false, cachedImages: [String: CGImage] = [:]) throws {
        self.settings = settings; total = urls.count; height = settings.landscape ? 1050 : 1400
        background = try CoverArtwork.background(settings: settings)
        placements = Self.resolvedLayout(urls: urls, saved: settings.coverLayout)
        let visible = Set(placements.filter(\.visible).map(\.filename))
        var loaded: [String: CGImage] = [:]
        for url in urls where loadAllAssets || visible.contains(url.lastPathComponent) {
            if let image = cachedImages[url.lastPathComponent] ?? ImageEngine.previewImage(url, maxSize: loadAllAssets ? 700 : 1000) { loaded[url.lastPathComponent] = image }
        }
        loaded[CoverArtwork.titleID] = try CoverArtwork.title(settings: settings, count: urls.count)
        images = loaded
    }
    static func resolvedLayout(urls: [URL], saved: [CoverPlacement]?) -> [CoverPlacement] {
        let dense: [(Double, Double, Double)] = [(0.095,0.13,0.15),(0.257,0.13,0.15),(0.419,0.13,0.15),(0.581,0.13,0.15),(0.743,0.13,0.15),(0.905,0.13,0.15),(0.89,0.34,0.18),(0.89,0.51,0.18),(0.89,0.68,0.18),(0.905,0.87,0.15),(0.743,0.87,0.15),(0.581,0.87,0.15),(0.419,0.87,0.15),(0.257,0.87,0.15),(0.095,0.87,0.15),(0.11,0.68,0.18),(0.11,0.51,0.18),(0.11,0.34,0.18)]
        let medium: [(Double, Double, Double)] = [(0.16,0.16,0.20),(0.39,0.16,0.20),(0.62,0.16,0.20),(0.85,0.16,0.20),(0.865,0.40,0.21),(0.865,0.64,0.21),(0.85,0.85,0.20),(0.62,0.85,0.20),(0.39,0.85,0.20),(0.16,0.85,0.20),(0.135,0.64,0.21),(0.135,0.40,0.21)]
        let sparse: [(Double, Double, Double)] = [(0.17,0.16,0.20),(0.50,0.16,0.20),(0.83,0.16,0.20),(0.87,0.50,0.22),(0.83,0.85,0.20),(0.50,0.85,0.20),(0.17,0.85,0.20),(0.13,0.50,0.22)]
        let count = min(18, urls.count), slots = count <= 8 ? sparse : count <= 12 ? medium : dense
        let available = Set(urls.map(\.lastPathComponent) + [CoverArtwork.titleID])
        var seen = Set<String>()
        var result = (saved ?? []).filter { available.contains($0.filename) && seen.insert($0.filename).inserted }.map { p -> CoverPlacement in
            var p = p
            p.x = p.x.isFinite ? min(1, max(0, p.x)) : 0.5
            p.y = p.y.isFinite ? min(1, max(0, p.y)) : 0.5
            p.scale = p.scale.isFinite ? min(0.8, max(0.04, p.scale)) : 0.23
            p.rotation = p.rotation.isFinite ? min(180, max(-180, p.rotation)) : 0
            return p
        }
        for (index, url) in urls.enumerated() where !seen.contains(url.lastPathComponent) {
            let slot = index < count ? slots[Int(Double(index) * Double(slots.count) / Double(max(1, count)))] : (0.2, 0.5, 0.23)
            result.append(CoverPlacement(filename: url.lastPathComponent, x: slot.0, y: slot.1, scale: slot.2, rotation: Double((index * 7) % 17 - 8), visible: saved == nil && index < count))
        }
        if !seen.contains(CoverArtwork.titleID) { result.append(CoverPlacement(filename: CoverArtwork.titleID, x: 0.5, y: 0.5, scale: 0.38, rotation: 0)) }
        return result
    }
    func render(width: Int, height outputHeight: Int, time: Double = 10, animated: Bool = false, layout: [CoverPlacement]? = nil) throws -> CGImage {
        let sprites: [Sprite] = (layout ?? placements).filter(\.visible).compactMap { p in
            guard let image = images[p.filename] else { return nil }
            return Sprite(filename: p.filename, image: image, x: p.x * 1400, y: (1 - p.y) * height, size: p.scale * 1400, rotation: p.rotation * .pi / 180)
        }
        return try ImageEngine.drawCanvas(width: width, height: outputHeight) { c in
            c.scaleBy(x: CGFloat(width) / 1400, y: CGFloat(outputHeight) / height)
            c.draw(background, in: CGRect(x: 0, y: 0, width: 1400, height: height))
            for (index, sprite) in sprites.enumerated() {
                let isTitle = sprite.filename == CoverArtwork.titleID
                let start = isTitle ? 1.5 : 0.35 + Double(index) * 0.16
                let p = animated ? min(1, max(0, (time - start) / 1.05)) : 1
                if p <= 0 { continue }
                let ease = 1 - pow(1 - p, 3)
                let dx = animated && !isTitle ? (sprite.x < 700 ? -1.0 : 1.0) * 900 * (1 - ease) : 0
                let dy = animated && !isTitle ? (sprite.y < height / 2 ? -1.0 : 1.0) * 500 * (1 - ease) : 0
                let float = animated && !isTitle && p >= 1 ? sin(time * 1.5 + Double(index)) * 2.5 : 0
                c.saveGState(); c.setAlpha(ease)
                c.translateBy(x: sprite.x + dx, y: sprite.y + dy + float); c.rotate(by: sprite.rotation)
                let size = sprite.size * (0.88 + 0.12 * ease)
                c.setShadow(offset: CGSize(width: 1, height: -2), blur: 4, color: NSColor.black.withAlphaComponent(0.08).cgColor)
                ImageEngine.fit(sprite.image, into: CGRect(x: -size / 2, y: -size / 2, width: size, height: size), c: c)
                c.restoreGState()
            }
            if !settings.shop.isEmpty { ImageEngine.text(settings.shop, rect: CGRect(x: 20, y: 12, width: 1360, height: 24), size: 15, color: ImageEngine.ink.withAlphaComponent(0.6), align: .center) }
        }
    }
    func movie(to url: URL, cancellation: Cancellation, progress: (Double) -> Void) throws {
        let width = 1440, movieHeight = settings.landscape ? 1080 : 1440
        let writer = try StudioMovieWriter(url: url, width: width, height: movieHeight)
        var completed = false
        defer { if !completed { writer.cancel(); try? FileManager.default.removeItem(at: url) } }
        for frame in 0..<240 {
            if cancellation.isCancelled { return }
            try autoreleasepool {
                let image = try render(width: width, height: movieHeight, time: Double(frame) / 24, animated: true)
                try writer.append(image, frame: frame)
            }
            if frame % 12 == 0 { progress(Double(frame) / 240) }
        }
        try writer.finishFrames(240); completed = true; progress(1)
    }
    func renderEditing(width: Int, height: Int, layout: [CoverPlacement]) throws -> CGImage { try render(width: width, height: height, layout: layout) }
}
