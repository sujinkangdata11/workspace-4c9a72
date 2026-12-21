import AppKit

extension ImageEngine {
    static func info(urls: [URL], settings: StudioSettings) throws -> CGImage {
        let width = 2800, height = settings.landscape ? 2100 : 2800
        return try drawCanvas(width: width, height: height) { context in
            let scale = CGFloat(width) / 1760
            context.saveGState()
            context.scaleBy(x: scale, y: scale)
            ProductInfoPainter(context: context, height: CGFloat(height) / scale).draw(urls: urls, settings: settings)
            context.restoreGState()
        }
    }
}

/// Vector template in the reference's 1760-point layout, scaled at export time.
/// Coordinates use top-left origins; Core Graphics conversions stay here.
private struct ProductInfoPainter {
    let context: CGContext
    let height: CGFloat
    let red = NSColor(calibratedRed: 1, green: 0, blue: 0.19, alpha: 1)
    let outline = NSColor(calibratedRed: 1, green: 0.32, blue: 0.46, alpha: 1)
    let pink = NSColor(calibratedRed: 1, green: 0.89, blue: 0.91, alpha: 1)
    let textColor = NSColor(calibratedRed: 0.19, green: 0.15, blue: 0.16, alpha: 1)
    let gray = NSColor(calibratedRed: 0.70, green: 0.68, blue: 0.69, alpha: 1)

    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x, y: height - y - h, width: w, height: h)
    }
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: height - y) }
    func font(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let rounded = base.fontDescriptor.withDesign(.rounded), let font = NSFont(descriptor: rounded, size: size) else { return base }
        return font
    }
    func attributes(size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular, alignment: NSTextAlignment = .left) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment; paragraph.lineBreakMode = .byWordWrapping; paragraph.lineSpacing = 2
        return [.font: font(size, weight: weight), .foregroundColor: color, .paragraphStyle: paragraph]
    }
    func label(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, size: CGFloat, color: NSColor? = nil, weight: NSFont.Weight = .regular, alignment: NSTextAlignment = .left) {
        (value as NSString).draw(with: rect(x, y, width, height), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes(size: size, color: color ?? textColor, weight: weight, alignment: alignment))
    }
    func line(_ coordinates: [(CGFloat, CGFloat)], color: NSColor? = nil, width: CGFloat = 2.5, close: Bool = false) {
        guard let first = coordinates.first else { return }
        context.saveGState(); context.setStrokeColor((color ?? red).cgColor)
        context.setLineWidth(width); context.setLineCap(.round); context.setLineJoin(.round)
        context.beginPath(); context.move(to: point(first.0, first.1))
        for p in coordinates.dropFirst() { context.addLine(to: point(p.0, p.1)) }
        if close { context.closePath() }; context.strokePath(); context.restoreGState()
    }
    func dashed(x: CGFloat, y: CGFloat, width: CGFloat) {
        context.saveGState(); context.setStrokeColor(gray.cgColor); context.setLineWidth(2)
        context.setLineDash(phase: 0, lengths: [5, 8]); context.move(to: point(x, y)); context.addLine(to: point(x + width, y)); context.strokePath(); context.restoreGState()
    }
    func circle(x: CGFloat, y: CGFloat, radius: CGFloat, filled: Bool) {
        context.saveGState(); context.setStrokeColor(red.cgColor); context.setFillColor(red.cgColor); context.setLineWidth(2)
        context.addEllipse(in: rect(x - radius, y - radius, radius * 2, radius * 2))
        context.drawPath(using: filled ? .fill : .stroke); context.restoreGState()
    }
    func statusIcon(x: CGFloat, y: CGFloat, allowed: Bool, filled: Bool, radius: CGFloat) {
        circle(x: x, y: y, radius: radius, filled: filled)
        let color: NSColor = filled ? .white : red
        let r = radius * 0.48
        if allowed { line([(x - r, y), (x - r * 0.2, y + r * 0.7), (x + r, y - r * 0.8)], color: color, width: filled ? 6 : 2.5) }
        else {
            line([(x - r * 0.75, y - r * 0.75), (x + r * 0.75, y + r * 0.75)], color: color, width: filled ? 6 : 2.5)
            line([(x + r * 0.75, y - r * 0.75), (x - r * 0.75, y + r * 0.75)], color: color, width: filled ? 6 : 2.5)
        }
    }
    func icon(_ kind: Int, x: CGFloat, y: CGFloat) {
        switch kind {
        case 0: // folder
            line([(x - 34, y + 24), (x - 34, y - 20), (x - 31, y - 26), (x - 11, y - 26), (x - 6, y - 18), (x + 23, y - 18), (x + 27, y - 12)])
            line([(x - 32, y + 25), (x - 20, y - 9), (x + 34, y - 9), (x + 36, y - 5), (x + 26, y + 25), (x - 32, y + 25)], close: true)
        case 1: // transparency sparkles
            func star(_ sx: CGFloat, _ sy: CGFloat, _ r: CGFloat) {
                line([(sx, sy - r), (sx + r * 0.28, sy - r * 0.28), (sx + r, sy), (sx + r * 0.28, sy + r * 0.28), (sx, sy + r), (sx - r * 0.28, sy + r * 0.28), (sx - r, sy), (sx - r * 0.28, sy - r * 0.28)], width: 1.5, close: true)
            }
            star(x - 12, y + 1, 20); star(x + 17, y - 18, 14); star(x + 10, y + 20, 8)
        case 2: // size arrows
            for sx: CGFloat in [-1, 1] { for sy: CGFloat in [-1, 1] {
                line([(x + sx * 8, y + sy * 8), (x + sx * 29, y + sy * 29)])
                line([(x + sx * 9, y + sy * 29), (x + sx * 29, y + sy * 29), (x + sx * 29, y + sy * 9)])
            } }
        case 3: // DPI dots
            context.saveGState(); context.setFillColor(red.cgColor)
            for row in -1...1 { for col in -1...1 { context.fillEllipse(in: rect(x + CGFloat(col) * 25 - 5, y + CGFloat(row) * 24 - 5, 10, 10)) } }
            context.restoreGState()
        case 4: // crown / usage rights
            line([(x - 32, y - 8), (x - 22, y + 22), (x + 22, y + 22), (x + 32, y - 8), (x + 12, y + 7), (x, y - 21), (x - 12, y + 7), (x - 32, y - 8)], close: true)
            line([(x - 22, y + 27), (x + 22, y + 27)])
            for p: (CGFloat, CGFloat) in [(x - 32, y - 8), (x, y - 21), (x + 32, y - 8)] { circle(x: p.0, y: p.1, radius: 5, filled: false) }
        default: // cloud download
            let path = NSBezierPath()
            path.move(to: point(x - 13, y + 25))
            path.curve(to: point(x - 20, y - 4), controlPoint1: point(x - 42, y + 29), controlPoint2: point(x - 39, y - 6))
            path.curve(to: point(x + 20, y - 5), controlPoint1: point(x - 20, y - 32), controlPoint2: point(x + 18, y - 34))
            path.curve(to: point(x + 13, y + 25), controlPoint1: point(x + 42, y - 5), controlPoint2: point(x + 41, y + 28))
            red.setStroke(); path.lineWidth = 2.5; path.stroke()
            line([(x, y + 2), (x, y + 31)])
            line([(x - 10, y + 21), (x, y + 31), (x + 10, y + 21)])
        }
    }
    func specCard(x: CGFloat, y: CGFloat, kind: Int, value: String) {
        let path = NSBezierPath(roundedRect: rect(x, y, 440, 164), xRadius: 24, yRadius: 24)
        outline.setStroke(); path.lineWidth = 2.5; path.stroke()
        icon(kind, x: x + 220, y: y + 48)
        label(value, x: x + 15, y: y + 91, width: 410, height: 67, size: 26, weight: .medium, alignment: .center)
    }
    func licenseBox(x: CGFloat, y: CGFloat, width: CGFloat, height boxHeight: CGFloat, allowed: Bool, content: String) {
        let box = NSBezierPath(roundedRect: rect(x, y, width, boxHeight), xRadius: 50, yRadius: 50)
        context.saveGState(); box.addClip()
        ImageEngine.fill(pink, rect: rect(x, y, width, 100))
        line([(x, y + 100), (x + width, y + 100)], color: outline)
        let heading = allowed ? "YOU CAN" : "YOU CAN'T"
        let headingWidth = (heading as NSString).size(withAttributes: attributes(size: 44, color: textColor, weight: .medium)).width
        let groupWidth = headingWidth + 69, start = x + (width - groupWidth) / 2
        statusIcon(x: start + 25, y: y + 54, allowed: allowed, filled: true, radius: 25)
        label(heading, x: start + 69, y: y + 28, width: headingWidth + 5, height: 60, size: 44, weight: .medium)
        let lines = content.split(separator: "\n").map(String.init)
        let textWidth = width - 125, availableHeight = boxHeight - 124
        func measured(_ value: String, _ size: CGFloat) -> CGFloat {
            ceil((value as NSString).boundingRect(with: NSSize(width: textWidth, height: 10000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes(size: size, color: textColor)).height)
        }
        var size: CGFloat = 28
        while size > 16 && lines.reduce(CGFloat(0), { $0 + max(62, measured($1, size) + 20) }) > availableHeight { size -= 1 }
        var rowY = y + 109
        for (i, value) in lines.enumerated() {
            let textHeight = measured(value, size), rowHeight = max(62, textHeight + 20)
            statusIcon(x: x + 57, y: rowY + 25, allowed: allowed, filled: false, radius: 16)
            label(value, x: x + 90, y: rowY + 8, width: textWidth, height: textHeight + 5, size: size)
            rowY += rowHeight
            if i < lines.count - 1 { dashed(x: x + 40, y: rowY - 6, width: width - 80) }
        }
        context.restoreGState()
        outline.setStroke(); box.lineWidth = 2.5; box.stroke()
    }
    func draw(urls: [URL], settings: StudioSettings) {
        ImageEngine.fill(.white, rect: rect(0, 0, 1760, height))
        label("Product Info & License", x: 90, y: 40, width: 1580, height: 145, size: 116, color: red, weight: .semibold, alignment: .center)
        // Match the reference's column/row order while using actual export data.
        let rights = settings.license == "Commercial use allowed" ? "COMMERCIAL\nUSE" : "PERSONAL\nUSE"
        let values = ["\(urls.count)\nPNG FILES", settings.removeBackground ? "TRANSPARENT\nPNG" : "PNG\nFORMAT", "\(settings.width)\nPX WIDE", "300\nDPI", rights, "INSTANT\nDIGITAL DOWNLOAD"]
        for i in 0..<6 { specCard(x: i % 2 == 0 ? 124 : 610, y: 232 + CGFloat(i / 2) * 178, kind: i, value: values[i]) }
        let demo = rect(1114, 232, 520, 520)
        context.saveGState(); context.clip(to: demo)
        let checker = NSColor(calibratedRed: 0.89, green: 0.90, blue: 0.92, alpha: 1)
        for row in 0..<23 { for column in 0..<23 {
            ImageEngine.fill((row + column) % 2 == 0 ? .white : checker, rect: rect(1114 + CGFloat(column) * 24, 232 + CGFloat(row) * 24, 24, 24))
        } }
        // Top-left black triangle goes behind the transparent asset, over checker.
        context.setFillColor(NSColor(calibratedRed: 0.08, green: 0.04, blue: 0.05, alpha: 1).cgColor)
        context.move(to: point(1114, 232)); context.addLine(to: point(1634, 232)); context.addLine(to: point(1114, 752)); context.closePath(); context.fillPath()
        if let first = urls.first, let image = ImageEngine.previewImage(first, maxSize: 1600) { ImageEngine.fit(image, into: demo.insetBy(dx: 12, dy: 12), c: context) }
        context.restoreGState()
        dashed(x: 50, y: 797, width: 1660)
        licenseBox(x: 50, y: 826, width: 810, height: height - 864, allowed: true, content: settings.allowed)
        licenseBox(x: 896, y: 826, width: 810, height: height - 864, allowed: false, content: settings.prohibited)
    }
}
