import AppKit

struct DetailPage: Codable, Equatable, Identifiable, Sendable {
    var id = UUID().uuidString
    var kind: String
    var title: String
    var subtitle = ""
    var body = ""
    var files: [String]
    var columns = 4
    var enabled = true
    var design = CoverDesign()
    var palette = "rose"
    var layers: [CoverPlacement]?
    var zoom = 2.5
    var focusX = 0.5
    var focusY = 0.5
    static let kinds = [("intro", "컬렉션 소개"), ("gallery", "소재 분류 시트"), ("closeup", "대표 소재 확대"), ("alpha", "투명 배경 확인"), ("free", "자유 배치 / 안내")]
    var kindLabel: String { Self.kinds.first(where: { $0.0 == kind })?.1 ?? kind }
}

enum DetailDeck {
    static func defaults(urls: [URL], settings: StudioSettings) -> [DetailPage] {
        let names = urls.map(\.lastPathComponent)
        var design = settings.coverDesign; design.backgroundStyle = "white"; design.backgroundImage = ""; design.titleImage = ""
        func page(_ kind: String, _ title: String, _ files: [String], _ body: String) -> DetailPage {
            var p = DetailPage(kind: kind, title: title, body: body, files: files)
            p.design = design; p.palette = settings.palette; return p
        }
        var pages = [page("intro", settings.title, Array(names.prefix(3)), "\(names.count) INDIVIDUAL PNG FILES\n\(settings.width) PX WIDE · 300 DPI\nDigital download · no physical item included")]
        for start in stride(from: 0, to: names.count, by: settings.perPage) {
            var p = page("gallery", "Included Artwork · \(start / settings.perPage + 1)", Array(names[start..<min(names.count, start + settings.perPage)]), "Individual PNG files · \(settings.width) px wide · 300 DPI")
            p.subtitle = settings.title; pages.append(p)
        }
        pages.append(page("closeup", "A closer look", Array(names.prefix(1)), "Full artwork and an enlarged detail.\nDigital PNG files · 300 DPI."))
        pages.append(page("alpha", "Background preview", Array(names.prefix(1)), "The same PNG shown on white, checkerboard and dark backgrounds.\nDigital artwork only · backgrounds shown here are previews."))
        return pages
    }
    static func filenames(_ pages: [DetailPage]) -> [String] {
        var gallery = 0
        return pages.filter(\.enabled).enumerated().map { index, page in
            if page.kind == "gallery" { gallery += 1; return String(format: "02_listing_images/02_contact_sheet_%02d.png", gallery) }
            return String(format: "02_listing_images/08_detail_%02d_", index + 1) + String(page.id.filter { $0.isLetter || $0.isNumber }.prefix(12)) + ".png"
        }
    }
    static func export(urls: [URL], directory: URL, settings: StudioSettings, cancellation: Cancellation, progress: (Double, String) -> Void) throws -> [String] {
        let pages = (settings.detailPages ?? defaults(urls: urls, settings: settings)).filter(\.enabled)
        let names = filenames(pages)
        guard !pages.isEmpty else { throw StudioError.message("상세 페이지를 한 장 이상 켜 주세요.") }
        for (i, page) in pages.enumerated() {
            if cancellation.isCancelled { break }
            try autoreleasepool {
                let target = directory.appendingPathComponent(names[i])
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                let scene = try DetailScene(urls: urls, settings: settings, page: page)
                try ImageEngine.save(scene.renderEditing(width: 2800, height: settings.landscape ? 2100 : 2800, layout: scene.placements), to: target)
            }
            progress(Double(i + 1) / Double(pages.count), "상세 \(i + 1)/\(pages.count) · \(page.title)")
        }
        return names
    }
}

final class DetailScene: EditableArtScene {
    static let heading = "__detail_heading__"
    static let copy = "__detail_body__"
    static let zoomImage = "__detail_zoom__"
    let height: CGFloat
    let images: [String: CGImage]
    let placements: [CoverPlacement]
    let background: CGImage
    let total: Int
    let page: DetailPage
    let settings: StudioSettings
    init(urls: [URL], settings: StudioSettings, page: DetailPage, cache: [String: CGImage] = [:]) throws {
        self.settings = settings; self.page = page; height = settings.landscape ? 1050 : 1400; total = urls.count
        var config = settings; config.palette = page.palette; config.coverDesign = page.design
        background = try CoverArtwork.background(settings: config)
        if !page.design.fontFile.isEmpty { _ = DesignLibrary.register(URL(fileURLWithPath: page.design.fontFile)) }
        var art: [String: CGImage] = [:]
        for url in urls { if let image = cache[url.lastPathComponent] ?? ImageEngine.previewImage(url, maxSize: 1200) { art[url.lastPathComponent] = image } }
        let selected = page.files.filter { art[$0] != nil }
        let palette = SalesPalette(page.palette)
        art[Self.heading] = try Self.textImage(title: page.title, subtitle: page.subtitle, width: 1200, height: 160, font: page.design.fontName, size: 67 * page.design.fontScale, palette: palette)
        art[Self.copy] = try Self.textImage(title: page.body, subtitle: "", width: 1000, height: page.kind == "intro" || page.kind == "free" ? 390 : 155, font: "AvenirNext-Regular", size: page.kind == "intro" ? 35 : 25, palette: palette)
        var defaults: [CoverPlacement] = []
        func place(_ name: String, _ x: Double, _ y: Double, _ scale: Double) { defaults.append(CoverPlacement(filename: name, x: x, y: y, scale: scale, rotation: 0)) }
        switch page.kind {
        case "intro":
            if let first = selected.first { place(first, 0.28, 0.54, 0.47) }
            for (i, name) in selected.dropFirst().prefix(6).enumerated() { place(name, 0.64 + Double(i % 2) * 0.22, 0.73 + Double(i / 2) * 0.09, 0.19) }
            place(Self.copy, 0.74, 0.43, 0.42)
        case "closeup":
            if let first = selected.first, let url = urls.first(where: { $0.lastPathComponent == first }) {
                place(first, 0.27, 0.55, 0.48)
                let image = try ImageEngine.load(url)
                let edge = CGFloat(min(image.width, image.height)) / max(1.2, min(6, page.zoom))
                let x = min(CGFloat(image.width) - edge, max(0, CGFloat(image.width) * page.focusX - edge / 2))
                let y = min(CGFloat(image.height) - edge, max(0, CGFloat(image.height) * page.focusY - edge / 2))
                if let crop = image.cropping(to: CGRect(x: x, y: y, width: edge, height: edge).integral) { art[Self.zoomImage] = crop; place(Self.zoomImage, 0.75, 0.47, 0.37) }
            }
            place(Self.copy, 0.75, 0.83, 0.40)
        case "alpha":
            if let first = selected.first, let image = art[first] {
                for (i, label) in ["WHITE", "CHECKERBOARD", "DARK"].enumerated() {
                    let key = "__alpha_\(i)__"
                    art[key] = try Self.alphaPreview(image, style: i, label: label)
                    place(key, 0.18 + Double(i) * 0.32, 0.52, 0.285)
                }
            }
            place(Self.copy, 0.5, 0.88, 0.78)
        default:
            let columns = max(2, min(6, page.columns)), rows = max(1, Int(ceil(Double(selected.count) / Double(columns))))
            let cellWidth = 1250 / Double(columns), cellHeight = (Double(height) - 400) / Double(rows)
            for (i, name) in selected.enumerated() {
                guard let image = art[name] else { continue }
                let factor = min((cellWidth - 28) / Double(image.width), (cellHeight - 24) / Double(image.height))
                let size = factor * Double(max(image.width, image.height)) / 1400
                place(name, (75 + (Double(i % columns) + 0.5) * cellWidth) / 1400, (190 + (Double(i / columns) + 0.5) * cellHeight) / Double(height), max(0.04, size))
            }
            place(Self.copy, 0.5, page.kind == "free" ? 0.55 : 0.89, page.kind == "free" ? 0.55 : 0.76)
        }
        place(Self.heading, 0.5, 0.095, 0.87)
        if page.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { defaults.removeAll { $0.filename == Self.copy } }
        let available = Set(defaults.map(\.filename))
        var seen = Set<String>()
        var layout = (page.layers ?? []).filter { available.contains($0.filename) && seen.insert($0.filename).inserted }
        layout = layout.map { p in var p = p; p.x = p.x.isFinite ? min(1, max(0, p.x)) : 0.5; p.y = p.y.isFinite ? min(1, max(0, p.y)) : 0.5; p.scale = p.scale.isFinite ? min(1, max(0.03, p.scale)) : 0.3; p.rotation = p.rotation.isFinite ? min(180, max(-180, p.rotation)) : 0; return p }
        layout += defaults.filter { !seen.contains($0.filename) }
        placements = layout; images = art
    }
    static func textImage(title: String, subtitle: String, width: Int, height: Int, font: String, size: Double, palette: SalesPalette) throws -> CGImage {
        try ImageEngine.drawCanvas(width: width * 2, height: height * 2) { c in
            c.scaleBy(x: 2, y: 2)
            ImageEngine.fill(NSColor.white.withAlphaComponent(0.95), rect: CGRect(x: 0, y: 0, width: width, height: height), radius: 10)
            let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byWordWrapping
            let rect = CGRect(x: 20, y: subtitle.isEmpty ? 15 : 42, width: width - 40, height: height - (subtitle.isEmpty ? 30 : 55))
            var pointSize = CGFloat(size), face = NSFont(name: font, size: CGFloat(size)) ?? NSFont.systemFont(ofSize: CGFloat(size))
            while pointSize > 15 {
                face = NSFont(descriptor: face.fontDescriptor, size: pointSize) ?? face
                let bounds = (title as NSString).boundingRect(with: CGSize(width: rect.width, height: 2000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: face, .paragraphStyle: paragraph])
                if bounds.height <= rect.height { break }; pointSize -= 2
            }
            (title as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: face, .foregroundColor: palette.accent, .paragraphStyle: paragraph])
            if !subtitle.isEmpty { ImageEngine.fittedText(subtitle, rect: CGRect(x: 25, y: 8, width: width - 50, height: 32), size: 23, color: ImageEngine.ink, align: .center) }
        }
    }
    static func alphaPreview(_ image: CGImage, style: Int, label: String) throws -> CGImage {
        try ImageEngine.drawCanvas(width: 900, height: 1080) { c in
            let area = CGRect(x: 0, y: 100, width: 900, height: 980)
            ImageEngine.fill(style == 2 ? NSColor(white: 0.13, alpha: 1) : .white, rect: area)
            if style == 1 { for row in 0..<20 { for col in 0..<18 { if (row + col) % 2 == 0 { ImageEngine.fill(NSColor(white: 0.88, alpha: 1), rect: CGRect(x: col * 50, y: 100 + row * 50, width: 50, height: 50)) } } } }
            ImageEngine.fit(image, into: area.insetBy(dx: 35, dy: 35), c: c)
            ImageEngine.fill(.white, rect: CGRect(x: 0, y: 0, width: 900, height: 100))
            ImageEngine.text(label, rect: CGRect(x: 20, y: 25, width: 860, height: 50), size: 35, bold: true, align: .center)
        }
    }
    func renderEditing(width: Int, height outputHeight: Int, layout: [CoverPlacement]) throws -> CGImage {
        try ImageEngine.drawCanvas(width: width, height: outputHeight) { c in
            c.scaleBy(x: CGFloat(width) / 1400, y: CGFloat(outputHeight) / height)
            c.draw(background, in: CGRect(x: 0, y: 0, width: 1400, height: height))
            for p in layout where p.visible {
                guard let image = images[p.filename] else { continue }
                c.saveGState(); c.translateBy(x: p.x * 1400, y: (1 - p.y) * height); c.rotate(by: p.rotation * .pi / 180)
                let size = p.scale * 1400
                ImageEngine.fit(image, into: CGRect(x: -size / 2, y: -size / 2, width: size, height: size), c: c); c.restoreGState()
            }
            ImageEngine.text("\(total) PNG FILES · \(settings.width) PX WIDE · 300 DPI", rect: CGRect(x: 40, y: 6, width: 1320, height: 22), size: 13, color: ImageEngine.ink, align: .center)
        }
    }
}
