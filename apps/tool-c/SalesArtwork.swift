import AppKit
import CoreImage

enum SalesArtwork {
    static func canvas(settings: StudioSettings, draw: (CGContext, CGFloat, SalesPalette) -> Void) throws -> CGImage {
        let h = settings.landscape ? 2100 : 2800
        return try ImageEngine.drawCanvas(width: 2800, height: h) { c in
            c.scaleBy(x: 2, y: 2); draw(c, CGFloat(h) / 2, SalesPalette(settings.palette))
        }
    }
    static func background(_ name: String) throws -> CGImage {
        let url = Bundle.main.resourceURL!.appendingPathComponent("Assets/" + name + ".png")
        guard let image = ImageEngine.previewImage(url, maxSize: 2000) else { throw StudioError.message("목업 배경을 찾을 수 없습니다: \(name)") }
        return image
    }
    static func fillImage(_ image: CGImage, rect: CGRect, context c: CGContext) {
        let scale = max(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        c.saveGState(); c.clip(to: rect); c.draw(image, in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)); c.restoreGState()
    }
    static func subject(_ urls: [URL], _ i: Int) -> CGImage? {
        guard !urls.isEmpty else { return nil }; return ImageEngine.previewImage(urls[i % urls.count], maxSize: 1000)
    }
    static func stationery(urls: [URL], settings: StudioSettings) throws -> CGImage {
        let photo = try background("table-background")
        return try canvas(settings: settings) { c, H, palette in
            fillImage(photo, rect: CGRect(x: 0, y: 0, width: 1400, height: H), context: c)
            let center = H / 2
            func card(_ rect: CGRect, angle: CGFloat, draw: (CGRect) -> Void) {
                c.saveGState(); c.translateBy(x: rect.midX, y: rect.midY); c.rotate(by: angle * .pi / 180)
                let local = CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height)
                c.setShadow(offset: CGSize(width: 7, height: -12), blur: 18, color: NSColor.black.withAlphaComponent(0.19).cgColor)
                ImageEngine.fill(NSColor(red: 1, green: 0.995, blue: 0.975, alpha: 1), rect: local, radius: 3)
                c.setShadow(offset: .zero, blur: 0, color: nil)
                palette.secondary.setStroke(); let border = NSBezierPath(rect: local.insetBy(dx: 18, dy: 18)); border.lineWidth = 2.5; border.stroke()
                draw(local); c.restoreGState()
            }
            card(CGRect(x: 190, y: center - 380, width: 520, height: 760), angle: -5) { r in
                ImageEngine.text("YOU'RE INVITED", rect: CGRect(x: r.minX + 35, y: r.maxY - 100, width: r.width - 70, height: 40), size: 26, color: palette.accent, align: .center)
                ImageEngine.fittedText(settings.title, rect: CGRect(x: r.minX + 35, y: r.maxY - 220, width: r.width - 70, height: 110), size: 48, color: palette.accent, align: .center)
                if let image = subject(urls, 0) { ImageEngine.fit(image, into: CGRect(x: r.minX + 55, y: r.minY + 120, width: r.width - 110, height: 390), c: c) }
                ImageEngine.text("Celebrate the little moments", rect: CGRect(x: r.minX + 35, y: r.minY + 65, width: r.width - 70, height: 35), size: 23, color: palette.accent, align: .center)
            }
            card(CGRect(x: 795, y: center + 70, width: 440, height: 280), angle: 5) { r in
                if let image = subject(urls, 1) { ImageEngine.fit(image, into: CGRect(x: r.minX + 25, y: r.minY + 35, width: 160, height: 210), c: c) }
                ImageEngine.text("Welcome", rect: CGRect(x: r.minX + 190, y: r.minY + 135, width: 210, height: 55), size: 39, color: palette.accent, align: .center)
                ImageEngine.text("Make it yours", rect: CGRect(x: r.minX + 190, y: r.minY + 100, width: 210, height: 30), size: 21, align: .center)
            }
            card(CGRect(x: 835, y: center - 320, width: 340, height: 310), angle: -7) { r in
                if let image = subject(urls, 2) { ImageEngine.fit(image, into: CGRect(x: r.minX + 40, y: r.minY + 90, width: 260, height: 190), c: c) }
                ImageEngine.text("Made with love", rect: CGRect(x: r.minX + 25, y: r.minY + 40, width: 290, height: 38), size: 28, color: palette.accent, align: .center)
            }
            footer(H: H, settings: settings)
        }
    }
    static func garland(urls: [URL], settings: StudioSettings) throws -> CGImage {
        let photo = try background("wall-background")
        return try canvas(settings: settings) { c, H, _ in
            fillImage(photo, rect: CGRect(x: 0, y: 0, width: 1400, height: H), context: c)
            let count = min(urls.count, 10)
            for row in 0..<2 {
                let base = H * (row == 0 ? 0.83 : 0.46)
                let path = NSBezierPath(); path.move(to: CGPoint(x: -30, y: base + 30))
                path.curve(to: CGPoint(x: 1430, y: base + 5), controlPoint1: CGPoint(x: 400, y: base - 120), controlPoint2: CGPoint(x: 970, y: base - 100))
                c.saveGState(); c.setShadow(offset: CGSize(width: 1, height: -4), blur: 3, color: NSColor.black.withAlphaComponent(0.15).cgColor)
                NSColor(red: 0.61, green: 0.45, blue: 0.28, alpha: 1).setStroke(); path.lineWidth = 4; path.stroke(); c.restoreGState()
                let rowCount = min(5, max(0, count - row * 5))
                for column in 0..<rowCount {
                    let t = (CGFloat(column) + 0.5) / CGFloat(rowCount)
                    let x = 100 + t * 1200
                    let ropeY = pow(1 - t, 3) * (base + 30) + 3 * pow(1 - t, 2) * t * (base - 120) + 3 * (1 - t) * t * t * (base - 100) + t * t * t * (base + 5)
                    guard let image = subject(urls, row * 5 + column) else { continue }
                    let factor = min(224 / CGFloat(image.width), 244 / CGFloat(image.height))
                    let imageWidth = CGFloat(image.width) * factor, imageHeight = CGFloat(image.height) * factor
                    c.saveGState(); c.translateBy(x: x, y: ropeY - imageHeight / 2 - 5); c.rotate(by: CGFloat((column * 5 + row * 3) % 11 - 5) * .pi / 180)
                    let area = CGRect(x: -imageWidth / 2, y: -imageHeight / 2, width: imageWidth, height: imageHeight)
                    c.setShadow(offset: CGSize(width: 4, height: -9), blur: 9, color: NSColor.black.withAlphaComponent(0.20).cgColor)
                    // Expand the actual alpha silhouette into a white sticker edge.
                    if let silhouette = ImageEngine.context.createCGImage(CIImage(cgImage: image).applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0, y: 0, z: 0, w: 1), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 1), "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 1)]), from: CGRect(x: 0, y: 0, width: image.width, height: image.height)) {
                        for step in 0..<12 {
                            c.saveGState(); c.translateBy(x: cos(Double(step) * .pi / 6) * 5, y: sin(Double(step) * .pi / 6) * 5); ImageEngine.fit(silhouette, into: area, c: c); c.restoreGState()
                            if step == 0 { c.setShadow(offset: .zero, blur: 0, color: nil) }
                        }
                    }
                    c.setShadow(offset: .zero, blur: 0, color: nil); ImageEngine.fit(image, into: area, c: c); c.restoreGState()
                    c.saveGState(); c.translateBy(x: x, y: ropeY + 5); c.rotate(by: -0.08)
                    c.setShadow(offset: CGSize(width: 1, height: -3), blur: 3, color: NSColor.black.withAlphaComponent(0.15).cgColor)
                    ImageEngine.fill(NSColor(red: 0.76, green: 0.60, blue: 0.40, alpha: 1), rect: CGRect(x: -8, y: -22, width: 16, height: 48), radius: 3)
                    ImageEngine.fill(NSColor(red: 0.53, green: 0.39, blue: 0.25, alpha: 1), rect: CGRect(x: -7, y: -2, width: 14, height: 3)); c.restoreGState()
                }
            }
            footer(H: H, settings: settings)
        }
    }
    static func footer(H: CGFloat, settings: StudioSettings) {
        ImageEngine.fill(.white.withAlphaComponent(0.85), rect: CGRect(x: 275, y: 26, width: 850, height: 40), radius: 20)
        ImageEngine.text("APPLICATION EXAMPLE  ·  DIGITAL CLIPART ONLY", rect: CGRect(x: 290, y: 32, width: 820, height: 27), size: 16, align: .center)
    }
    static func uses(urls: [URL], settings: StudioSettings, mockup: CGImage?) throws -> CGImage {
        try canvas(settings: settings) { c, H, palette in
            ImageEngine.fill(.white, rect: CGRect(x: 0, y: 0, width: 1400, height: H))
            if let mockup { fillImage(mockup, rect: CGRect(x: 0, y: 0, width: 690, height: H), context: c) }
            else {
                ImageEngine.fill(palette.pale, rect: CGRect(x: 0, y: 0, width: 690, height: H))
                for i in 0..<min(6, urls.count) { if let image = subject(urls, i) { ImageEngine.fit(image, into: CGRect(x: 35 + CGFloat(i % 2) * 320, y: H - 340 - CGFloat(i / 2) * 290, width: 290, height: 260), c: c) } }
            }
            ImageEngine.fill(palette.pale, rect: CGRect(x: 730, y: H - 225, width: 630, height: 150), radius: 18)
            ImageEngine.fittedText("What can you create?", rect: CGRect(x: 765, y: H - 200, width: 560, height: 100), size: 48, color: palette.accent)
            let examples = ["Invitations & greeting cards", "Gift tags & packaging", "Journals & scrapbooks", "Stickers & planners", "Party banners & decorations", "Wall art & prints", "Social media designs"]
            for (i, value) in examples.enumerated() {
                ImageEngine.text("\(String(format: "%02d", i + 1))", rect: CGRect(x: 755, y: H - 325 - CGFloat(i) * 88, width: 48, height: 36), size: 21, color: palette.accent)
                ImageEngine.fittedText(value, rect: CGRect(x: 815, y: H - 328 - CGFloat(i) * 88, width: 510, height: 65), size: 29)
            }
            ImageEngine.text("Create within the license included with your purchase.", rect: CGRect(x: 755, y: 56, width: 580, height: 55), size: 18, color: palette.accent)
        }
    }
    static func downloadGuide(settings: StudioSettings) throws -> CGImage {
        try canvas(settings: settings) { _, H, palette in
            ImageEngine.fill(palette.pale, rect: CGRect(x: 0, y: 0, width: 1400, height: H))
            ImageEngine.text("How it works", rect: CGRect(x: 90, y: H - 150, width: 580, height: 90), size: 58, color: palette.accent)
            ImageEngine.text("Your license", rect: CGRect(x: 770, y: H - 150, width: 540, height: 90), size: 58, color: palette.accent)
            let viaPDF = !settings.downloadURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let steps = ["Complete your purchase.", "Open Etsy Purchases and download the supplied digital files.", viaPDF ? "Open the included PDF and click the download button." : "Save the supplied ZIP file and extract the PNG images.", "Start creating with the PNG files. Keep a backup of your download."]
            for (i, value) in steps.enumerated() {
                let y = H - 295 - CGFloat(i) * 155
                ImageEngine.fill(palette.accent, rect: CGRect(x: 90, y: y + 8, width: 58, height: 58), radius: 29)
                ImageEngine.text("\(i + 1)", rect: CGRect(x: 90, y: y + 18, width: 58, height: 39), size: 27, color: .white, bold: true, align: .center)
                ImageEngine.fittedText(value, rect: CGRect(x: 180, y: y - 15, width: 450, height: 100), size: 29)
            }
            ImageEngine.fill(.white, rect: CGRect(x: 730, y: 150, width: 590, height: H - 350), radius: 24)
            ImageEngine.text(settings.license, rect: CGRect(x: 770, y: H - 290, width: 510, height: 80), size: 31, color: palette.accent, bold: true)
            let combined = "YOU CAN\n" + settings.allowed.split(separator: "\n").map { "• \($0)" }.joined(separator: "\n") + "\n\nYOU CAN'T\n" + settings.prohibited.split(separator: "\n").map { "• \($0)" }.joined(separator: "\n")
            ImageEngine.fittedText(combined, rect: CGRect(x: 770, y: 200, width: 510, height: H - 540), size: 25)
            ImageEngine.text("DIGITAL DOWNLOAD ONLY · NO PHYSICAL ITEM SHIPPED", rect: CGRect(x: 90, y: 64, width: 1230, height: 44), size: 24, color: palette.accent, bold: true, align: .center)
        }
    }
}
