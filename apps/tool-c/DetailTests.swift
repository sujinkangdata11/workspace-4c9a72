import AppKit

extension StudioTests {
    static func testDetails(source: URL, destination: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: source, to: destination)
        let (report, urls) = try SalesExporter.assets(from: destination)
        let protected = urls + ["clipart_files.zip", "02_listing_images/01_thumbnail.png", "03_video/01_listing_video.mp4"].map { destination.appendingPathComponent($0) }.filter { fm.fileExists(atPath: $0.path) }
        let original = try protected.map { try Data(contentsOf: $0) }
        let oldManifest = try Data(contentsOf: destination.appendingPathComponent("manifest.json"))
        var config = report.settings
        var pages = DetailDeck.defaults(urls: urls, settings: config)
        try check(Set(pages.map(\.kind)) == Set(["intro", "gallery", "closeup", "alpha"]), "default deck includes intro, grouped artwork, crop detail and background preview")
        pages[1].title = "Selected artwork"; pages[1].subtitle = "Editable group"; pages[1].files = Array(urls.prefix(2)).map(\.lastPathComponent)
        let gallery = try DetailScene(urls: urls, settings: config, page: pages[1])
        pages[1].layers = gallery.placements
        pages[1].layers![0].x = 0.31; pages[1].layers![0].rotation = 15
        pages[1].layers!.append(pages[1].layers!.removeFirst())
        let close = pages.firstIndex { $0.kind == "closeup" }!
        let before = try DetailScene(urls: urls, settings: config, page: pages[close]).images[DetailScene.zoomImage]!
        pages[close].focusX = 0.25; pages[close].focusY = 0.7; pages[close].zoom = 3.2
        let after = try DetailScene(urls: urls, settings: config, page: pages[close]).images[DetailScene.zoomImage]!
        try check((before.dataProvider!.data! as Data) != (after.dataProvider!.data! as Data), "focus point and zoom change the crop of the original artwork")
        var extra = pages[1]; extra.id = UUID().uuidString; extra.title = "Duplicated group"; extra.enabled = false; pages.append(extra)
        pages.swapAt(0, 1)
        let font = URL(fileURLWithPath: "/System/Library/Fonts/Supplemental/Georgia.ttf")
        let bg = destination.appendingPathComponent("custom-detail-background.png")
        try ImageEngine.save(ImageEngine.drawCanvas(width: 200, height: 150) { _ in ImageEngine.fill(NSColor(white: 0.98, alpha: 1), rect: CGRect(x: 0, y: 0, width: 200, height: 150)) }, to: bg)
        pages[0].design.fontName = "Georgia"; pages[0].design.fontFile = font.path; pages[0].design.backgroundImage = bg.path
        config = try DetailEditorStore.save(directory: destination, pages: pages) { p, s in print("\(Int(p * 100))% \(s)"); fflush(stdout) }
        let restored = try SalesExporter.assets(from: destination).0.settings
        try check(restored.detailPages == config.detailPages, "page text, selected artwork, order, visibility, font, background and layer transforms survive reopening")
        let paths = DetailDeck.filenames(restored.detailPages!)
        try check(paths.count == pages.count - 1, "disabled duplicate is omitted from PNG export")
        for path in paths { let image = try ImageEngine.load(destination.appendingPathComponent(path)); try check(image.width == 2800 && image.height == (config.landscape ? 2100 : 2800), "full-resolution detail PNG: " + URL(fileURLWithPath: path).lastPathComponent) }
        let metadata = try JSONSerialization.jsonObject(with: Data(contentsOf: destination.appendingPathComponent("sales-media.json"))) as! [String: Any]
        let upload = metadata["uploadOrder"] as! [String]
        try check(upload.filter { DetailEditorStore.managed(URL(fileURLWithPath: $0).lastPathComponent) } == paths, "upload order follows the editable page order")
        let history = try fm.contentsOfDirectory(at: destination.appendingPathComponent("detail_history"), includingPropertiesForKeys: nil)
        try check(try Data(contentsOf: history[0].appendingPathComponent("manifest.json")) == oldManifest, "previous project settings retained in recoverable history")
        try check(try protected.map { try Data(contentsOf: $0) } == original, "original PNGs, customer ZIP, cover and movie unchanged")
        var fewer = restored.detailPages!; fewer.removeAll { $0.kind == "closeup" }; fewer.firstIndex { $0.kind == "alpha" }.map { fewer[$0].enabled = false }
        let saved2 = try DetailEditorStore.save(directory: destination, pages: fewer) { _, _ in }
        let nextPaths = DetailDeck.filenames(saved2.detailPages!)
        try check(paths.filter { !nextPaths.contains($0) }.allSatisfy { !fm.fileExists(atPath: destination.appendingPathComponent($0).path) }, "deleted and disabled detail PNGs leave the active listing folder")
        let stable = try Data(contentsOf: destination.appendingPathComponent("manifest.json"))
        var rejected = false
        do { _ = try DetailEditorStore.save(directory: destination, pages: fewer.map { var p = $0; p.enabled = false; return p }) { _, _ in } }
        catch { rejected = true }
        try check(rejected && (try Data(contentsOf: destination.appendingPathComponent("manifest.json"))) == stable, "empty deck rejected without changing saved output")
        let json = try JSONDecoder().decode(StudioSettings.self, from: Data(contentsOf: destination.appendingPathComponent("detail-pages.json")))
        try check(json.detailPages == saved2.detailPages, "standalone editable page document saved")
        let moved = destination.deletingLastPathComponent().appendingPathComponent(destination.lastPathComponent + "-moved")
        try fm.moveItem(at: destination, to: moved)
        let relocated = try SalesExporter.assets(from: moved).0.settings.detailPages![0]
        try check(relocated.design.fontFile.hasPrefix(moved.path) && relocated.design.backgroundImage.hasPrefix(moved.path), "detail font and background resolve after project folder moves")
        print("DETAIL EDITOR TEST PASSED\nRESULT: \(moved.path)")
    }
}
