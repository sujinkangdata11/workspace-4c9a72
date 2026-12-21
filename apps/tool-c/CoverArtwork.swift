import AppKit

enum CoverArtwork {
    static let titleID = "__title_group__"
    static let boxes = [("scallop", "물결 프레임"), ("oval", "오벌 메달리온"), ("arch", "아치 라벨"), ("ticket", "빈티지 티켓"), ("classic", "더블 라인"), ("none", "박스 없음")]

    static func background(settings: StudioSettings) throws -> CGImage {
        let height = settings.landscape ? 1050 : 1400, p = SalesPalette(settings.palette)
        return try ImageEngine.drawCanvas(width: 1400, height: height) { c in
            let bounds = CGRect(x: 0, y: 0, width: 1400, height: height)
            ImageEngine.fill(NSColor(red: 1, green: 0.99, blue: 0.97, alpha: 1), rect: bounds)
            if !settings.coverDesign.backgroundImage.isEmpty, let image = ImageEngine.previewImage(URL(fileURLWithPath: settings.coverDesign.backgroundImage), maxSize: 3200) {
                let scale = max(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
                let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
                c.draw(image, in: CGRect(x: (1400 - w) / 2, y: (CGFloat(height) - h) / 2, width: w, height: h))
                return
            }
            switch settings.coverDesign.backgroundStyle {
            case "white": ImageEngine.fill(.white, rect: bounds)
            case "stripes":
                ImageEngine.fill(.white, rect: bounds)
                for x in stride(from: 0, to: 1400, by: 94) { ImageEngine.fill(p.pale, rect: CGRect(x: x, y: 0, width: 47, height: height)) }
            case "gingham":
                ImageEngine.fill(.white, rect: bounds)
                for x in stride(from: 0, to: 1400, by: 80) { ImageEngine.fill(p.secondary.withAlphaComponent(0.25), rect: CGRect(x: x, y: 0, width: 40, height: height)) }
                for y in stride(from: 0, to: height, by: 80) { ImageEngine.fill(p.secondary.withAlphaComponent(0.25), rect: CGRect(x: 0, y: y, width: 1400, height: 40)) }
            case "tartan":
                ImageEngine.fill(p.accent.blended(withFraction: 0.45, of: NSColor(red: 0.05, green: 0.18, blue: 0.16, alpha: 1)) ?? p.accent, rect: bounds)
                for x in stride(from: 0, to: 1400, by: 180) {
                    ImageEngine.fill(NSColor.black.withAlphaComponent(0.16), rect: CGRect(x: x, y: 0, width: 65, height: height))
                    ImageEngine.fill(NSColor(red: 0.70, green: 0.30, blue: 0.29, alpha: 0.45), rect: CGRect(x: x + 78, y: 0, width: 26, height: height))
                    ImageEngine.fill(NSColor(red: 0.93, green: 0.83, blue: 0.57, alpha: 0.55), rect: CGRect(x: x + 127, y: 0, width: 2, height: height))
                }
                for y in stride(from: 0, to: height, by: 180) {
                    ImageEngine.fill(NSColor.black.withAlphaComponent(0.16), rect: CGRect(x: 0, y: y, width: 1400, height: 65))
                    ImageEngine.fill(NSColor(red: 0.70, green: 0.30, blue: 0.29, alpha: 0.45), rect: CGRect(x: 0, y: y + 78, width: 1400, height: 26))
                    ImageEngine.fill(NSColor(red: 0.93, green: 0.83, blue: 0.57, alpha: 0.55), rect: CGRect(x: 0, y: y + 127, width: 1400, height: 2))
                }
            default:
                for i in 0..<6500 {
                    let x = CGFloat((i * 733 + 41) % 1400), y = CGFloat((i * 397 + 17) % height)
                    ImageEngine.fill(p.accent.withAlphaComponent(i % 3 == 0 ? 0.025 : 0.012), rect: CGRect(x: x, y: y, width: 1.2, height: 1.2))
                }
                ImageEngine.fill(p.secondary.withAlphaComponent(0.18), rect: CGRect(x: 24, y: 24, width: 1352, height: 1))
                ImageEngine.fill(p.secondary.withAlphaComponent(0.18), rect: CGRect(x: 24, y: height - 25, width: 1352, height: 1))
            }
        }
    }
    static func shape(_ rect: CGRect, style: String) -> NSBezierPath {
        switch style {
        case "oval": return NSBezierPath(ovalIn: rect)
        case "arch":
            let path = NSBezierPath(), r = rect.width / 2
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + 20))
            path.line(to: CGPoint(x: rect.minX, y: rect.maxY - r))
            path.curve(to: CGPoint(x: rect.maxX, y: rect.maxY - r), controlPoint1: CGPoint(x: rect.minX, y: rect.maxY + r * 0.34), controlPoint2: CGPoint(x: rect.maxX, y: rect.maxY + r * 0.34))
            path.line(to: CGPoint(x: rect.maxX, y: rect.minY + 20))
            path.curve(to: CGPoint(x: rect.maxX - 20, y: rect.minY), controlPoint1: CGPoint(x: rect.maxX, y: rect.minY + 5), controlPoint2: CGPoint(x: rect.maxX - 5, y: rect.minY))
            path.line(to: CGPoint(x: rect.minX + 20, y: rect.minY))
            path.curve(to: CGPoint(x: rect.minX, y: rect.minY + 20), controlPoint1: CGPoint(x: rect.minX + 5, y: rect.minY), controlPoint2: CGPoint(x: rect.minX, y: rect.minY + 5))
            path.close(); return path
        case "scallop":
            let path = NSBezierPath(), steps = 160
            for edge in 0..<4 { for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps), wave = sin(t * .pi * 2 * 8) * 5
                let point: CGPoint
                switch edge {
                case 0: point = CGPoint(x: rect.minX + t * rect.width, y: rect.minY - wave)
                case 1: point = CGPoint(x: rect.maxX + wave, y: rect.minY + t * rect.height)
                case 2: point = CGPoint(x: rect.maxX - t * rect.width, y: rect.maxY + wave)
                default: point = CGPoint(x: rect.minX - wave, y: rect.maxY - t * rect.height)
                }
                if edge == 0 && i == 0 { path.move(to: point) } else { path.line(to: point) }
            } }
            path.close(); return path
        case "ticket":
            let path = NSBezierPath()
            path.move(to: CGPoint(x: rect.minX, y: rect.minY)); path.line(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.line(to: CGPoint(x: rect.maxX, y: rect.midY - 15))
            path.curve(to: CGPoint(x: rect.maxX, y: rect.midY + 15), controlPoint1: CGPoint(x: rect.maxX - 20, y: rect.midY - 15), controlPoint2: CGPoint(x: rect.maxX - 20, y: rect.midY + 15))
            path.line(to: CGPoint(x: rect.maxX, y: rect.maxY)); path.line(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.line(to: CGPoint(x: rect.minX, y: rect.midY + 15))
            path.curve(to: CGPoint(x: rect.minX, y: rect.midY - 15), controlPoint1: CGPoint(x: rect.minX + 20, y: rect.midY + 15), controlPoint2: CGPoint(x: rect.minX + 20, y: rect.midY - 15))
            path.close()
            return path
        default: return NSBezierPath(roundedRect: rect, xRadius: 34, yRadius: 34)
        }
    }
    static func title(settings: StudioSettings, count: Int) throws -> CGImage {
        let design = settings.coverDesign, p = SalesPalette(settings.palette)
        if !design.fontFile.isEmpty { _ = DesignLibrary.register(URL(fileURLWithPath: design.fontFile)) }
        let H: CGFloat = design.boxStyle == "oval" ? 640 : design.boxStyle == "arch" ? 600 : design.boxStyle == "scallop" ? 510 : 450
        return try ImageEngine.drawCanvas(width: 1200, height: Int(H * 2)) { c in
            c.scaleBy(x: 2, y: 2)
            let box = CGRect(x: 26, y: 22, width: 548, height: H - 44)
            if design.boxStyle != "none" {
                let outer = shape(box, style: design.boxStyle)
                c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: NSColor.black.withAlphaComponent(0.10).cgColor)
                NSColor(red: 1, green: 0.994, blue: 0.975, alpha: 1).setFill(); outer.fill(); c.restoreGState()
                p.accent.withAlphaComponent(0.78).setStroke(); outer.lineWidth = design.boxStyle == "scallop" ? 4 : 2.5; outer.stroke()
                let inner = shape(box.insetBy(dx: 11, dy: 11), style: design.boxStyle)
                p.secondary.setStroke(); inner.lineWidth = 1.1; inner.stroke()
            }
            let narrow = design.boxStyle == "oval" || design.boxStyle == "arch"
            let textWidth: CGFloat = narrow ? 400 : 456
            let detailRoom: CGFloat = design.showDetails ? 108 : 44
            let topRoom: CGFloat = narrow ? 120 : 62
            let titleRect = CGRect(x: (600 - textWidth) / 2, y: detailRoom + 35, width: textWidth, height: H - topRoom - detailRoom - 35)
            if !design.titleImage.isEmpty, let image = ImageEngine.previewImage(URL(fileURLWithPath: design.titleImage), maxSize: 1800) {
                ImageEngine.fit(image, into: titleRect.insetBy(dx: 8, dy: 6), c: c)
            } else {
                let font = NSFont(name: design.fontName, size: 84) ?? NSFont(name: "Baskerville", size: 84)!
                let style = NSMutableParagraphStyle(); style.alignment = .center; style.lineBreakMode = .byWordWrapping
                var size = CGFloat(84 * min(1.6, max(0.5, design.fontScale)))
                var f = font
                while size >= 22 {
                    f = NSFont(descriptor: font.fontDescriptor, size: size) ?? font
                    let measured = (settings.coverTitle as NSString).boundingRect(with: NSSize(width: titleRect.width, height: 2000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: f, .paragraphStyle: style])
                    if measured.height <= titleRect.height { break }; size -= 2
                }
                let measured = (settings.coverTitle as NSString).boundingRect(with: NSSize(width: titleRect.width, height: 2000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: f, .paragraphStyle: style])
                let rect = CGRect(x: titleRect.minX, y: titleRect.midY - min(measured.height, titleRect.height) / 2, width: titleRect.width, height: min(measured.height, titleRect.height) + 4)
                (settings.coverTitle as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: f, .foregroundColor: p.accent, .paragraphStyle: style])
            }
            if design.showDetails {
                ImageEngine.text("ILLUSTRATION COLLECTION", rect: CGRect(x: 72, y: 117, width: 456, height: 24), size: 15, color: p.accent, align: .center)
                ImageEngine.text("\(count) PNG FILES  ·  300 DPI", rect: CGRect(x: 72, y: 82, width: 456, height: 24), size: 19, bold: true, align: .center)
                ImageEngine.text(settings.removeBackground ? "TRANSPARENT BACKGROUND" : "DIGITAL IMAGE FILES", rect: CGRect(x: 72, y: 57, width: 456, height: 20), size: 13, color: p.accent, align: .center)
            }
            if design.boxStyle == "oval" || design.boxStyle == "arch" {
                let ornament = NSBezierPath()
                ornament.move(to: CGPoint(x: 275, y: H - 82)); ornament.curve(to: CGPoint(x: 300, y: H - 63), controlPoint1: CGPoint(x: 285, y: H - 86), controlPoint2: CGPoint(x: 292, y: H - 71))
                ornament.curve(to: CGPoint(x: 325, y: H - 82), controlPoint1: CGPoint(x: 308, y: H - 71), controlPoint2: CGPoint(x: 315, y: H - 86))
                p.accent.setStroke(); ornament.lineWidth = 1.8; ornament.stroke()
                NSColor(red: 0.72, green: 0.56, blue: 0.29, alpha: 1).setFill(); NSBezierPath(ovalIn: CGRect(x: 297, y: H - 62, width: 6, height: 6)).fill()
            }
        }
    }
}
