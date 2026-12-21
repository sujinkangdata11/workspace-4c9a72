import AppKit

enum DeliveryPDF {
    static func create(to url: URL, urls: [URL], settings: StudioSettings) throws {
        guard let link = URL(string: settings.downloadURL.trimmingCharacters(in: .whitespacesAndNewlines)), link.scheme == "https", link.host != nil else { throw StudioError.message("납품 PDF에 넣을 https 다운로드 링크가 필요합니다.") }
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(url: url as CFURL), let c = CGContext(consumer: consumer, mediaBox: &page, [kCGPDFContextTitle: "Your clipart files are ready", kCGPDFContextAuthor: settings.shop.isEmpty ? "Clipart Studio" : settings.shop] as CFDictionary) else { throw StudioError.message("납품 PDF를 만들 수 없습니다.") }
        c.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        let palette = SalesPalette(settings.palette)
        ImageEngine.fill(palette.pale, rect: page)
        ImageEngine.fill(.white, rect: CGRect(x: 32, y: 32, width: 531, height: 778), radius: 20)
        ImageEngine.text(settings.shop.isEmpty ? "YOUR DIGITAL COLLECTION" : settings.shop.uppercased(), rect: CGRect(x: 60, y: 756, width: 475, height: 24), size: 12, color: palette.accent, bold: true, align: .center)
        ImageEngine.fittedText("Your clipart files\nare ready!", rect: CGRect(x: 65, y: 635, width: 465, height: 110), size: 43, color: palette.accent, bold: true, align: .center)
        // Explicit Korean-capable font avoids fallback glyph IDs being written
        // with the wrong Unicode mapping in the PDF's ToUnicode table.
        let titleStyle = NSMutableParagraphStyle(); titleStyle.alignment = .center
        var titleSize: CGFloat = 24
        func titleAttributes(_ size: CGFloat) -> [NSAttributedString.Key: Any] {
            [.font: NSFont(name: "AppleSDGothicNeo-Regular", size: size) ?? NSFont.systemFont(ofSize: size), .foregroundColor: ImageEngine.ink, .paragraphStyle: titleStyle]
        }
        while titleSize > 12 && (settings.title as NSString).boundingRect(with: NSSize(width: 465, height: 1000), options: [.usesLineFragmentOrigin], attributes: titleAttributes(titleSize)).height > 48 { titleSize -= 1 }
        (settings.title as NSString).draw(with: CGRect(x: 65, y: 578, width: 465, height: 48), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: titleAttributes(titleSize))
        if let first = urls.first, let image = ImageEngine.previewImage(first, maxSize: 800) { ImageEngine.fit(image, into: CGRect(x: 190, y: 365, width: 215, height: 195), c: c) }
        ImageEngine.text("Thank you for your purchase.\nClick below to access your PNG files.", rect: CGRect(x: 65, y: 306, width: 465, height: 55), size: 16, align: .center)
        let button = CGRect(x: 88, y: 222, width: 419, height: 62)
        ImageEngine.fill(palette.accent, rect: button, radius: 12)
        ImageEngine.text("DOWNLOAD YOUR FILES", rect: CGRect(x: 98, y: 237, width: 399, height: 32), size: 20, color: .white, bold: true, align: .center)
        c.setURL(link as CFURL, for: button)
        ImageEngine.text("Download from \(link.host ?? "your file host")", rect: CGRect(x: 65, y: 190, width: 465, height: 23), size: 12, color: palette.accent, align: .center)
        ImageEngine.text("\(urls.count) PNG files · \(settings.width) px wide · 300 DPI", rect: CGRect(x: 65, y: 145, width: 465, height: 25), size: 13, bold: true, align: .center)
        ImageEngine.text("\(settings.license)\nPlease read the included LICENSE.txt before use.\nDigital product only. No physical item will be shipped.", rect: CGRect(x: 65, y: 73, width: 465, height: 62), size: 11, align: .center)
        NSGraphicsContext.restoreGraphicsState(); c.endPDFPage(); c.closePDF()
    }
}
