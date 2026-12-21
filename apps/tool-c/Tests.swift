import AppKit
import ImageIO

enum StudioTests {
    static func testCoverDesign(source: URL, destination: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: source, to: destination)
        let (report, urls) = try SalesExporter.assets(from: destination)
        let originals = try urls.map { try Data(contentsOf: $0) }
        let archive = try Data(contentsOf: destination.appendingPathComponent("clipart_files.zip"))
        try DesignLibrary.prepare()
        let unique = "verification-" + UUID().uuidString
        let fontFile = DesignLibrary.fonts.appendingPathComponent(unique + ".ttf")
        let titleFile = DesignLibrary.fonts.appendingPathComponent(unique + "-title.png")
        let backgroundFile = DesignLibrary.backgrounds.appendingPathComponent(unique + ".png")
        defer { for file in [fontFile, titleFile, backgroundFile] { try? fm.removeItem(at: file) } }
        try fm.copyItem(at: URL(fileURLWithPath: "/System/Library/Fonts/Supplemental/Georgia.ttf"), to: fontFile)
        try ImageEngine.save(fixture(1), to: titleFile)
        try ImageEngine.save(ImageEngine.drawCanvas(width: 800, height: 600) { _ in
            ImageEngine.fill(NSColor(red: 0.94, green: 0.97, blue: 0.93, alpha: 1), rect: CGRect(x: 0, y: 0, width: 800, height: 600))
            for y in stride(from: 0, to: 600, by: 60) { ImageEngine.fill(.white, rect: CGRect(x: 0, y: y, width: 800, height: 20)) }
        }, to: backgroundFile)
        let fonts = DesignLibrary.fontChoices(), backgrounds = DesignLibrary.backgroundChoices()
        try check(fonts.contains { $0.id.hasPrefix("font:" + fontFile.path) }, "font file discovered from Fonts folder")
        try check(fonts.contains { $0.id == "image:" + titleFile.path }, "title PNG discovered from Fonts folder")
        try check(backgrounds.contains { $0.id == "image:" + backgroundFile.path }, "background PNG discovered from Backgrounds folder")
        var config = report.settings; config.coverDesign = CoverDesign()
        config.coverLayout = CollageScene.resolvedLayout(urls: urls, saved: nil)
        let renders = destination.appendingPathComponent("design-review")
        try fm.createDirectory(at: renders, withIntermediateDirectories: true)
        for (style, _) in CoverArtwork.boxes {
            config.coverDesign.boxStyle = style
            let scene = try CollageScene(urls: urls, settings: config)
            try ImageEngine.save(scene.render(width: 1400, height: 1050), to: renders.appendingPathComponent(style + ".png"))
        }
        config.coverDesign.boxStyle = "oval"
        let serif = try CoverArtwork.title(settings: config, count: urls.count)
        config.coverDesign.fontName = "SnellRoundhand"
        let script = try CoverArtwork.title(settings: config, count: urls.count)
        try check((serif.dataProvider!.data! as Data) != (script.dataProvider!.data! as Data), "font selection changes rendered lettering")
        config.coverDesign.titleImage = titleFile.path
        let art = try CoverArtwork.title(settings: config, count: urls.count)
        try check((script.dataProvider!.data! as Data) != (art.dataProvider!.data! as Data), "title image replaces font lettering")
        config.coverDesign.titleImage = ""; config.coverDesign.fontName = "Georgia"; config.coverDesign.fontFile = fontFile.path
        config.coverDesign.backgroundImage = backgroundFile.path
        let beforeBackground = try CoverArtwork.background(settings: report.settings)
        let afterBackground = try CoverArtwork.background(settings: config)
        try check((beforeBackground.dataProvider!.data! as Data) != (afterBackground.dataProvider!.data! as Data), "selected background image fills the canvas")
        var order = config
        order.coverLayout = [CoverPlacement(filename: urls[0].lastPathComponent, x: 0.5, y: 0.5, scale: 0.6, rotation: 0), CoverPlacement(filename: urls[1].lastPathComponent, x: 0.5, y: 0.5, scale: 0.6, rotation: 0), CoverPlacement(filename: CoverArtwork.titleID, x: 0.5, y: 0.5, scale: 0.38, rotation: 0, visible: false)]
        let front = try CollageScene(urls: urls, settings: order).render(width: 700, height: 525)
        order.coverLayout!.swapAt(0, 1)
        let back = try CollageScene(urls: urls, settings: order).render(width: 700, height: 525)
        try check((front.dataProvider!.data! as Data) != (back.dataProvider!.data! as Data), "changing layer order changes which overlapping PNG is on top")
        let saved = try CoverEditorStore.save(directory: destination, settings: config) { p, message in print("\(Int(p * 100))% \(message)"); fflush(stdout) }
        try check(saved.coverDesign.fontFile.contains("design_assets") && saved.coverDesign.backgroundImage.contains("design_assets"), "chosen font and background snapshotted with the project")
        try check(try urls.map { try Data(contentsOf: $0) } == originals, "artwork unchanged by design save")
        try check(try Data(contentsOf: destination.appendingPathComponent("clipart_files.zip")) == archive, "buyer ZIP unchanged by design save")
        let restored = try SalesExporter.assets(from: destination).0.settings
        try check(restored.coverDesign == saved.coverDesign && restored.coverLayout == saved.coverLayout, "design and layer order restored from manifest")
        let moved = destination.deletingLastPathComponent().appendingPathComponent(destination.lastPathComponent + "-moved")
        try fm.moveItem(at: destination, to: moved)
        let relocated = try SalesExporter.assets(from: moved).0.settings
        try check(relocated.coverDesign.fontFile.hasPrefix(moved.path) && relocated.coverDesign.backgroundImage.hasPrefix(moved.path), "saved assets resolve after the project folder moves")
        print("COVER DESIGN TEST PASSED\nRESULT: \(moved.path)")
    }
    static func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try condition() else { throw StudioError.message("TEST FAILED: " + message) }
        print("PASS: " + message)
    }
    static func fixture(_ index: Int, opaque: Bool = false) throws -> CGImage {
        try ImageEngine.drawCanvas(width: 640, height: 520) { c in
            if opaque { ImageEngine.fill(.white, rect: CGRect(x: 0, y: 0, width: 640, height: 520)) }
            let colors: [NSColor] = [.systemPink, .systemOrange, .systemPurple, .systemTeal, .systemBlue]
            c.setStrokeColor(NSColor(calibratedRed: 0.14, green: 0.36, blue: 0.24, alpha: 1).cgColor)
            c.setLineWidth(16); c.move(to: CGPoint(x: 320, y: 100)); c.addLine(to: CGPoint(x: 320, y: 270)); c.strokePath()
            ImageEngine.fill(NSColor(calibratedRed: 0.24, green: 0.49, blue: 0.28, alpha: 1), rect: CGRect(x: 320, y: 130, width: 85, height: 38), radius: 19)
            for petal in 0..<8 {
                let angle = Double(petal) * .pi / 4
                let x = 320 + cos(angle) * 84, y = 310 + sin(angle) * 84
                colors[index % colors.count].setFill()
                NSBezierPath(ovalIn: CGRect(x: x - 60, y: y - 60, width: 120, height: 120)).fill()
            }
            NSColor.systemYellow.setFill(); NSBezierPath(ovalIn: CGRect(x: 262, y: 252, width: 116, height: 116)).fill()
            NSColor(calibratedRed: 0.40, green: 0.27, blue: 0.10, alpha: 1).setFill()
            NSBezierPath(ovalIn: CGRect(x: 295, y: 292, width: 8, height: 8)).fill()
            NSBezierPath(ovalIn: CGRect(x: 330, y: 292, width: 8, height: 8)).fill()
        }
    }
    static func runCommandLine() throws {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--test-detail-editor"), args.count > i + 1 {
            guard let d = args.firstIndex(of: "--destination"), args.count > d + 1 else { throw StudioError.message("--destination 폴더가 필요합니다.") }
            try testDetails(source: URL(fileURLWithPath: args[i + 1]), destination: URL(fileURLWithPath: args[d + 1])); return
        }
        if let i = args.firstIndex(of: "--test-cover-design"), args.count > i + 1 {
            guard let d = args.firstIndex(of: "--destination"), args.count > d + 1 else { throw StudioError.message("--destination 폴더가 필요합니다.") }
            try testCoverDesign(source: URL(fileURLWithPath: args[i + 1]), destination: URL(fileURLWithPath: args[d + 1]))
            return
        }
        if let i = args.firstIndex(of: "--test-cover-editor"), args.count > i + 1 {
            guard let d = args.firstIndex(of: "--destination"), args.count > d + 1 else { throw StudioError.message("--destination 폴더가 필요합니다.") }
            let source = URL(fileURLWithPath: args[i + 1], isDirectory: true)
            let folder = URL(fileURLWithPath: args[d + 1], isDirectory: true)
            try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: folder)
            let (oldReport, urls) = try SalesExporter.assets(from: folder)
            let originalPNGs = try urls.map { try Data(contentsOf: $0) }
            let zip = try Data(contentsOf: folder.appendingPathComponent("clipart_files.zip"))
            let oldCover = try Data(contentsOf: folder.appendingPathComponent("02_listing_images/01_thumbnail.png"))
            let oldManifest = try Data(contentsOf: folder.appendingPathComponent("manifest.json"))
            let oldMovie = try Data(contentsOf: folder.appendingPathComponent("03_video/01_listing_video.mp4"))
            var config = oldReport.settings
            var layout = CollageScene.resolvedLayout(urls: urls, saved: config.coverLayout)
            layout[0].x = 0.08; layout[0].y = 0.55; layout[0].scale = 0.34; layout[0].rotation = 21
            layout[1].visible = false
            layout.append(layout.removeFirst())
            config.coverLayout = layout
            try CoverEditorStore.save(directory: folder, settings: config) { p, s in print("\(Int(p * 100))% \(s)"); fflush(stdout) }
            let (saved, _) = try SalesExporter.assets(from: folder)
            try check(saved.settings.coverLayout == layout, "edited positions, size, rotation, visibility and layer order survive reopening")
            let scene = try CollageScene(urls: urls, settings: saved.settings)
            try check(scene.placements == layout && scene.images[layout.first(where: { !$0.visible })!.filename] == nil, "renderer reuses saved layout and omits the hidden image")
            try check(try Data(contentsOf: folder.appendingPathComponent("02_listing_images/01_thumbnail.png")) != oldCover, "edited cover PNG replaces the original")
            try check(try Data(contentsOf: folder.appendingPathComponent("03_video/01_listing_video.mp4")) != oldMovie, "movie regenerated with the edited layout")
            try check(try urls.map { try Data(contentsOf: $0) } == originalPNGs, "individual PNG artwork stays unchanged")
            try check(try Data(contentsOf: folder.appendingPathComponent("clipart_files.zip")) == zip, "customer archive stays unchanged")
            let backups = try FileManager.default.contentsOfDirectory(at: folder.appendingPathComponent("cover_history"), includingPropertiesForKeys: nil)
            try check(backups.count == 1, "one recoverable history version created")
            try check(try Data(contentsOf: backups[0].appendingPathComponent("manifest.json")) == oldManifest, "history retains the previous project settings")
            try check(try Data(contentsOf: backups[0].appendingPathComponent("02_listing_images/01_thumbnail.png")) == oldCover, "history retains the previous PNG")
            let layoutFile = try JSONDecoder().decode(StudioSettings.self, from: Data(contentsOf: folder.appendingPathComponent("cover-layout.json")))
            try check(layoutFile.coverLayout == layout, "separate editable layout document saved")
            print("COVER EDITOR TEST PASSED\nRESULT: \(folder.path)")
            return
        }
        if let i = args.firstIndex(of: "--sales-from-run"), args.count > i + 1 {
            let source = URL(fileURLWithPath: args[i + 1], isDirectory: true)
            guard let d = args.firstIndex(of: "--destination"), args.count > d + 1 else { throw StudioError.message("--destination 폴더가 필요합니다.") }
            var settings = try SalesExporter.assets(from: source).0.settings
            func value(_ key: String) -> String? { guard let p = args.firstIndex(of: key), args.count > p + 1 else { return nil }; return args[p + 1] }
            if let title = value("--title") { settings.title = title }
            if let title = value("--cover-title") { settings.coverTitle = title }
            if let style = value("--style") { settings.style = style }
            if let keywords = value("--keywords") { settings.keywords = keywords }
            if let link = value("--download-url") { settings.downloadURL = link }
            if let count = value("--per-page"), let n = Int(count), (4...40).contains(n) { settings.perPage = n }
            if args.contains("--no-video") { settings.createVideo = false }
            if args.contains("--no-mockups") { settings.createMockups = false }
            if args.contains("--square") { settings.landscape = false }
            let result = try SalesExporter.regenerate(from: source, to: URL(fileURLWithPath: args[d + 1], isDirectory: true), settings: settings, cancellation: Cancellation()) { p, s, _ in print("\(Int(p * 100))% \(s)"); fflush(stdout) }
            print("RESULT: \(result.directory.path)")
            if !result.warnings.isEmpty { throw StudioError.message(result.warnings.joined(separator: "\n")) }
            return
        }
        if let index = args.firstIndex(of: "--render-info"), args.count > index + 1 {
            let folder = URL(fileURLWithPath: args[index + 1], isDirectory: true).standardizedFileURL
            guard let target = args.firstIndex(of: "--destination"), args.count > target + 1 else { throw StudioError.message("--destination PNG 경로가 필요합니다.") }
            let report = try JSONDecoder().decode(RunReport.self, from: Data(contentsOf: folder.appendingPathComponent("manifest.json")))
            let urls = report.files.compactMap { record -> URL? in
                guard let name = record.output, record.error == nil else { return nil }
                let url = folder.appendingPathComponent(name).standardizedFileURL
                guard url.path.hasPrefix(folder.path + "/"), FileManager.default.fileExists(atPath: url.path) else { return nil }
                return url
            }
            guard !urls.isEmpty else { throw StudioError.message("저장된 소재 PNG가 없습니다.") }
            var settings = report.settings
            if args.contains("--square") { settings.landscape = false }
            let output = try ImageEngine.info(urls: urls, settings: settings)
            let destination = URL(fileURLWithPath: args[target + 1])
            try ImageEngine.save(output, to: destination)
            print("PRODUCT INFO: \(destination.path)  \(output.width)×\(output.height), \(urls.count) files")
            return
        }
        if let index = args.firstIndex(of: "--process-tree"), args.count > index + 1 {
            let folder = URL(fileURLWithPath: args[index + 1], isDirectory: true)
            var entries = try ImageEngine.scanTree(folder).entries
            if let only = args.firstIndex(of: "--only"), args.count > only + 1 { entries = entries.filter { $0.url.lastPathComponent == args[only + 1] } }
            var model = BackgroundModel.classic
            if let m = args.firstIndex(of: "--model"), args.count > m + 1 {
                guard let selected = BackgroundModel(rawValue: args[m + 1]) else { throw StudioError.message("알 수 없는 모델입니다.") }
                model = selected
            }
            let result = try ImageEngine.runImageTree(folder: folder, entries: entries, model: model, removeBackground: !args.contains("--no-background"), resizeTo3000: !args.contains("--original-size"), preserveDirectoryTree: !args.contains("--files-only"), cancellation: Cancellation()) { _, message, _ in print(message); fflush(stdout) }
            print("RESULT: \(result.directory.path)")
            if result.failed > 0 || result.succeeded == 0 { throw StudioError.message("\(result.failed)개의 이미지 처리 실패") }
            return
        }
        if let index = args.firstIndex(of: "--process"), args.count > index + 1 {
            let folder = URL(fileURLWithPath: args[index + 1], isDirectory: true)
            var settings = StudioSettings(); settings.title = folder.lastPathComponent
            settings.removeBackground = !args.contains("--skip-background")
            if args.contains("--force-vision") { settings.preserveAlpha = false }
            if let p = args.firstIndex(of: "--width"), args.count > p + 1, let w = Int(args[p + 1]) { settings.width = w }
            let result = try ImageEngine.run(folder: folder, entries: ImageEngine.scan(folder), settings: settings, cancellation: Cancellation()) { p, s, _ in print("\(Int(p * 100))% \(s)") }
            print("RESULT: \(result.directory.path)")
            if result.failed > 0 || result.succeeded == 0 { throw StudioError.message("\(result.failed)개의 이미지 처리 실패") }
            return
        }
        let root: URL
        if let p = args.firstIndex(of: "--test-root"), args.count > p + 1 { root = URL(fileURLWithPath: args[p + 1], isDirectory: true) }
        else { root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("work/self-test-\(UUID().uuidString)") }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let input = root.appendingPathComponent("꽃 컬렉션 with spaces", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        for i in 1...5 { try ImageEngine.save(fixture(i), to: input.appendingPathComponent("flower_\(i).png")) }
        try Data("not an image".utf8).write(to: input.appendingPathComponent("broken.png"))
        try FileManager.default.createDirectory(at: input.appendingPathComponent("nested"), withIntermediateDirectories: true)
        try ImageEngine.save(fixture(1), to: input.appendingPathComponent("nested/ignore.png"))
        try Data("not input".utf8).write(to: input.appendingPathComponent("notes.txt"))
        let entries = try ImageEngine.scan(input)
        try check(entries.count == 6, "scan ignores subfolders and unrelated files")
        let originals = try entries.map { try Data(contentsOf: $0.url) }
        var settings = StudioSettings(); settings.title = "꽃과 함께 / Flower collection"; settings.width = 600; settings.perPage = 4
        settings.downloadURL = "https://example.com/clipart-download"
        settings.allowed = "개인 프로젝트에 사용\n카드와 선물 제작에 사용"; settings.prohibited = "원본 재판매 금지\n원본 공유 및 재배포 금지"
        var fractions: [Double] = []
        let result = try ImageEngine.run(folder: input, entries: entries, settings: settings, cancellation: Cancellation()) { p, s, _ in fractions.append(p); print("\(Int(p * 100))% \(s)") }
        try check(result.succeeded == 5 && result.failed == 1, "corrupt file isolated; all five valid images complete")
        try check(result.warnings.isEmpty, "sales media complete without video errors")
        try check(fractions == fractions.sorted(), "progress never moves backward")
        let clipart = try FileManager.default.contentsOfDirectory(at: result.directory.appendingPathComponent("01_clipart"), includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
        for file in clipart {
            let image = try ImageEngine.load(file)
            try check(image.width == 600, "exact output width: \(file.lastPathComponent)")
            try check(try ImageEngine.hasTransparency(image), "alpha preserved: \(file.lastPathComponent)")
            let (_, bytes) = try ImageEngine.rgba(image)
            let center = (image.height / 2 * image.width + image.width / 2) * 4
            try check(bytes[3] == 0 && bytes[center + 3] > 0, "transparent corners and visible subject")
            let source = CGImageSourceCreateWithURL(file as CFURL, nil)!
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)! as NSDictionary
            let dpi = (properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 0
            try check(abs(dpi - 300) < 0.1, "300 DPI metadata")
        }
        let listing = result.directory.appendingPathComponent("02_listing_images")
        for name in ["01_thumbnail.png", "02_contact_sheet_01.png", "02_contact_sheet_02.png", "03_product_info.png", "04_mockup_stationery.png", "05_mockup_garland.png", "06_uses.png", "07_download_guide.png"] {
            let image = try ImageEngine.load(listing.appendingPathComponent(name))
            try check(image.width == 2800 && image.height == 2100, "listing canvas 2800×2100: \(name)")
        }
        let report = try JSONDecoder().decode(RunReport.self, from: Data(contentsOf: result.directory.appendingPathComponent("manifest.json")))
        try check(report.files.count == 6 && report.files.filter { $0.error != nil }.count == 1, "manifest records success and per-file failure")
        try check(FileManager.default.fileExists(atPath: result.directory.appendingPathComponent("clipart_files.zip").path), "delivery ZIP created")
        try check(FileManager.default.fileExists(atPath: result.directory.appendingPathComponent("03_video/01_listing_video.mp4").path), "native MP4 created")
        try check(FileManager.default.fileExists(atPath: result.directory.appendingPathComponent("05_delivery/Download_Your_Files.pdf").path), "linked delivery PDF created")
        let listingTitle = try String(contentsOf: result.directory.appendingPathComponent("04_listing_text/listing_title.txt"), encoding: .utf8)
        try check(listingTitle.contains("5 PNG Files") && listingTitle.count <= 140 && !listingTitle.contains("Commercial Use"), "listing title uses actual file count and license")
        try check(try entries.map { try Data(contentsOf: $0.url) } == originals, "source files unchanged")
        try check(try ImageEngine.scan(input).count == 6, "rerun excludes previous output")
        let token = Cancellation(); token.cancel()
        let cancelled = try ImageEngine.run(folder: input, entries: entries, settings: settings, cancellation: token) { _, _, _ in }
        try check(cancelled.cancelled && cancelled.succeeded == 0 && cancelled.directory != result.directory, "cancel is safe and rerun never overwrites")
        let empty = root.appendingPathComponent("empty", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        do { _ = try ImageEngine.run(folder: empty, entries: [], settings: settings, cancellation: Cancellation()) { _, _, _ in }; throw StudioError.message("empty input accepted") }
        catch { try check(error.localizedDescription.contains("이미지"), "empty folder rejected clearly") }
        var square = settings; square.landscape = false; square.createVideo = false; square.createMockups = false; square.downloadURL = ""
        let squareResult = try SalesExporter.regenerate(from: result.directory, to: root.appendingPathComponent("square-sales"), settings: square, cancellation: Cancellation()) { _, _, _ in }
        let squareImage = try ImageEngine.load(squareResult.directory.appendingPathComponent("02_listing_images/01_thumbnail.png"))
        try check(squareImage.width == 2800 && squareImage.height == 2800, "square sales-only regeneration preserves output geometry")
        try check(!FileManager.default.fileExists(atPath: squareResult.directory.appendingPathComponent("03_video/01_listing_video.mp4").path), "video option disabled")
        try check(!FileManager.default.fileExists(atPath: squareResult.directory.appendingPathComponent("05_delivery/Download_Your_Files.pdf").path), "no broken delivery PDF when link is empty")
        let stop = Cancellation()
        let stopped = try SalesExporter.regenerate(from: result.directory, to: root.appendingPathComponent("cancelled-sales"), settings: settings, cancellation: stop) { p, _, _ in if p > 0.68 { stop.cancel() } }
        let stoppedReport = try JSONDecoder().decode(RunReport.self, from: Data(contentsOf: stopped.directory.appendingPathComponent("manifest.json")))
        try check(stopped.cancelled && stoppedReport.cancelled, "mid-video cancellation updates the project manifest")
        try check(!FileManager.default.fileExists(atPath: stopped.directory.appendingPathComponent("03_video/01_listing_video.mp4").path), "partial movie removed after cancellation")
        let opaqueFolder = root.appendingPathComponent("vision-fixture", isDirectory: true)
        try FileManager.default.createDirectory(at: opaqueFolder, withIntermediateDirectories: true)
        try ImageEngine.save(fixture(0, opaque: true), to: opaqueFolder.appendingPathComponent("flower_on_white.png"))
        print("SELF-TEST PASSED\nRESULT: \(result.directory.path)\nVISION FIXTURE: \(opaqueFolder.path)")
    }
}
