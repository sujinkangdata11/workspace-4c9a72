import AppKit

enum SalesExporter {
    static func validate(_ settings: StudioSettings) throws {
        guard !settings.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw StudioError.message("컬렉션 이름을 입력해 주세요.") }
        let link = settings.downloadURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !link.isEmpty {
            guard let url = URL(string: link), url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty else { throw StudioError.message("다운로드 링크는 https://로 시작하는 전체 주소를 입력해 주세요.") }
        }
    }
    static func export(urls: [URL], directory: URL, settings: StudioSettings, cancellation: Cancellation, progress: (Double, String, URL?) -> Void) throws -> [String] {
        try validate(settings)
        let fm = FileManager.default
        let listing = directory.appendingPathComponent("02_listing_images", isDirectory: true)
        let text = directory.appendingPathComponent("04_listing_text", isDirectory: true)
        for dir in [listing, text] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        var warnings: [String] = [], upload: [String] = ["02_listing_images/01_thumbnail.png"]
        let scene = try CollageScene(urls: urls, settings: settings)
        let height = settings.landscape ? 2100 : 2800
        progress(0.05, "콜라주 표지를 만드는 중…", nil)
        try autoreleasepool { try ImageEngine.save(scene.render(width: 2800, height: height), to: listing.appendingPathComponent("01_thumbnail.png")) }
        progress(0.12, "표지 완료", listing.appendingPathComponent("01_thumbnail.png"))
        upload += try DetailDeck.export(urls: urls, directory: directory, settings: settings, cancellation: cancellation) { p, text in progress(0.12 + p * 0.10, text, nil) }
        progress(0.22, "전체 소재 목록 완료", nil)
        if cancellation.isCancelled { return warnings }
        try autoreleasepool { try ImageEngine.save(ImageEngine.info(urls: urls, settings: settings), to: listing.appendingPathComponent("03_product_info.png")) }
        var stationery: CGImage?
        if settings.createMockups {
            progress(0.30, "카드·태그 활용 목업을 만드는 중…", nil)
            stationery = try SalesArtwork.stationery(urls: urls, settings: settings)
            try ImageEngine.save(stationery!, to: listing.appendingPathComponent("04_mockup_stationery.png"))
            if cancellation.isCancelled { return warnings }
            progress(0.38, "가랜드 활용 목업을 만드는 중…", nil)
            try autoreleasepool { try ImageEngine.save(SalesArtwork.garland(urls: urls, settings: settings), to: listing.appendingPathComponent("05_mockup_garland.png")) }
            upload += ["02_listing_images/04_mockup_stationery.png", "02_listing_images/05_mockup_garland.png"]
        }
        if cancellation.isCancelled { return warnings }
        progress(0.46, "활용처와 다운로드 안내를 만드는 중…", nil)
        try autoreleasepool { try ImageEngine.save(SalesArtwork.uses(urls: urls, settings: settings, mockup: stationery), to: listing.appendingPathComponent("06_uses.png")) }
        stationery = nil
        try autoreleasepool { try ImageEngine.save(SalesArtwork.downloadGuide(settings: settings), to: listing.appendingPathComponent("07_download_guide.png")) }
        upload += ["02_listing_images/06_uses.png", "02_listing_images/03_product_info.png", "02_listing_images/07_download_guide.png"]
        try settings.listingTitle(count: urls.count).write(to: text.appendingPathComponent("listing_title.txt"), atomically: true, encoding: .utf8)
        let description = """
        \(settings.title) - Clipart Bundle

        WHAT'S INCLUDED
        - \(urls.count) PNG files
        - \(settings.width) pixels wide; height varies by artwork proportions
        - 300 DPI
        - \(settings.removeBackground ? "Transparent background" : "Original background retained")

        LICENSE: \(settings.license)
        YOU CAN
        \(settings.allowed)

        YOU CAN'T
        \(settings.prohibited)

        This is a digital product. No physical item will be shipped.
        \(settings.downloadURL.isEmpty ? "Download the supplied digital files and extract the ZIP to use your PNG images." : "Download the included PDF, then follow its link to access your PNG files.")
        Colors may vary between screens and printed results.
        \(settings.createMockups ? "Styled application examples use AI-generated background photographs with the actual clipart composited on top. Cards, decorations and physical props are not included." : "")
        """
        try description.write(to: text.appendingPathComponent("description.txt"), atomically: true, encoding: .utf8)
        if !settings.downloadURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let delivery = directory.appendingPathComponent("05_delivery", isDirectory: true)
            try fm.createDirectory(at: delivery, withIntermediateDirectories: true)
            try DeliveryPDF.create(to: delivery.appendingPathComponent("Download_Your_Files.pdf"), urls: urls, settings: settings)
        } else {
            try "다운로드 링크를 입력하면 구매자용 PDF가 생성됩니다. clipart_files.zip을 원하는 저장소에 올린 뒤 https 공유 링크를 앱에 입력하고 판매자료를 다시 제작하세요.\n".write(to: text.appendingPathComponent("PDF_SETUP.txt"), atomically: true, encoding: .utf8)
        }
        if settings.createVideo && !cancellation.isCancelled {
            let movieDir = directory.appendingPathComponent("03_video", isDirectory: true)
            try fm.createDirectory(at: movieDir, withIntermediateDirectories: true)
            let movie = movieDir.appendingPathComponent("01_listing_video.mp4")
            progress(0.55, "PNG 등장 영상 준비 중…", nil)
            do {
                try scene.movie(to: movie, cancellation: cancellation) { fraction in progress(0.55 + fraction * 0.40, "소개 영상 렌더링 \(Int(fraction * 100))%", nil) }
                if !cancellation.isCancelled { upload.insert("03_video/01_listing_video.mp4", at: 1) }
            } catch { warnings.append("영상 생성 실패: \(error.localizedDescription)") }
        }
        let order = upload.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        try ("Etsy 업로드 순서\n\n" + order + "\n\n구매자 전달 파일: clipart_files.zip\n\(settings.downloadURL.isEmpty ? "납품 PDF: 다운로드 링크 입력 후 생성 가능" : "납품 PDF: 05_delivery/Download_Your_Files.pdf")\n").write(to: text.appendingPathComponent("upload_order.txt"), atomically: true, encoding: .utf8)
        let metadata: [String: Any] = ["version": "1.5.1", "uploadOrder": upload, "videoSeconds": settings.createVideo && warnings.isEmpty && !cancellation.isCancelled ? 10 : 0, "videoFramesPerSecond": 24, "mockupBackgrounds": "AI-generated reusable photographs; actual product PNGs composited locally", "warnings": warnings, "cancelled": cancellation.isCancelled]
        try JSONSerialization.data(withJSONObject: metadata, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("sales-media.json"), options: .atomic)
        if !warnings.isEmpty { try warnings.joined(separator: "\n").write(to: directory.appendingPathComponent("WARNINGS.txt"), atomically: true, encoding: .utf8) }
        progress(1, "판매 자료 생성 완료", listing.appendingPathComponent("01_thumbnail.png"))
        return warnings
    }
    static func writeLicenseAndZip(directory: URL, settings: StudioSettings) throws {
        let license = "\(settings.title)\n\(settings.license)\n\nYOU CAN\n\(settings.allowed)\n\nYOU CAN'T\n\(settings.prohibited)\n\nDigital product only. No physical item will be shipped.\n"
        let file = directory.appendingPathComponent("LICENSE.txt")
        try license.write(to: file, atomically: true, encoding: .utf8)
        let archive = directory.appendingPathComponent("clipart_files.zip")
        let zip = Process(); zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k", "--norsrc", "--noextattr", "--keepParent", directory.appendingPathComponent("01_clipart").path, archive.path]
        let errors = Pipe(); zip.standardError = errors
        try zip.run(); let bytes = errors.fileHandleForReading.readDataToEndOfFile(); zip.waitUntilExit()
        guard zip.terminationStatus == 0 else { throw StudioError.message("ZIP 생성 실패: \(String(data: bytes, encoding: .utf8) ?? "")") }
        let append = Process(); append.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); append.arguments = ["-q", "-j", archive.path, file.path]
        try append.run(); append.waitUntilExit()
        guard append.terminationStatus == 0 else { throw StudioError.message("라이선스를 ZIP에 넣지 못했습니다.") }
    }
    static func assets(from folder: URL) throws -> (RunReport, [URL]) {
        let folder = folder.standardizedFileURL
        let stored = try JSONDecoder().decode(RunReport.self, from: Data(contentsOf: folder.appendingPathComponent("manifest.json")))
        let report = RunReport(version: stored.version, created: stored.created, settings: DesignLibrary.resolve(stored.settings, in: folder), files: stored.files, cancelled: stored.cancelled, note: stored.note)
        let urls = report.files.compactMap { record -> URL? in
            guard let name = record.output, record.error == nil else { return nil }
            let url = folder.appendingPathComponent(name).standardizedFileURL
            guard url.path.hasPrefix(folder.appendingPathComponent("01_clipart").path + "/"), url.pathExtension.lowercased() == "png", FileManager.default.fileExists(atPath: url.path) else { return nil }
            return url
        }
        guard !urls.isEmpty else { throw StudioError.message("manifest.json과 처리된 PNG가 들어 있는 결과 폴더를 선택해 주세요.") }
        return (report, urls)
    }
    static func regenerate(from source: URL, to destination: URL, settings: StudioSettings, cancellation: Cancellation, progress: (Double, String, URL?) -> Void) throws -> RunResult {
        let (report, originals) = try assets(from: source)
        var config = settings
        config.width = report.settings.width; config.padding = report.settings.padding; config.removeBackground = report.settings.removeBackground
        try validate(config)
        let fm = FileManager.default
        guard !fm.fileExists(atPath: destination.path) else { throw StudioError.message("결과 폴더가 이미 있습니다. 다른 저장 위치로 다시 시도해 주세요.") }
        let clipart = destination.appendingPathComponent("01_clipart", isDirectory: true)
        try fm.createDirectory(at: clipart, withIntermediateDirectories: true)
        config = try DesignLibrary.snapshot(config, in: destination)
        var copied: [URL] = [], records: [FileRecord] = []
        for original in originals {
            if cancellation.isCancelled { break }
            let target = clipart.appendingPathComponent(original.lastPathComponent)
            try fm.copyItem(at: original, to: target); copied.append(target)
            let image = try ImageEngine.load(target)
            records.append(FileRecord(source: original.lastPathComponent, output: "01_clipart/" + target.lastPathComponent, width: image.width, height: image.height, background: "previous processed PNG preserved", error: nil))
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        func writeReport() throws {
            let result = RunReport(version: "1.5.1", created: ISO8601DateFormatter().string(from: Date()), settings: config, files: records, cancelled: cancellation.isCancelled, note: "Regenerated sales media from processed PNGs without changing the original artwork.")
            try encoder.encode(result).write(to: destination.appendingPathComponent("manifest.json"), options: .atomic)
        }
        if config.detailPages == nil { config.detailPages = DetailDeck.defaults(urls: copied, settings: config) }
        try writeReport(); defer { try? writeReport() }
        var warnings: [String] = []
        if !copied.isEmpty && !cancellation.isCancelled {
            warnings = try export(urls: copied, directory: destination, settings: config, cancellation: cancellation, progress: { p, s, u in progress(p * 0.96, s, u) })
            if !cancellation.isCancelled { try writeLicenseAndZip(directory: destination, settings: config) }
        }
        progress(1, cancellation.isCancelled ? "중단됨" : "판매 자료 완료 · \(copied.count)개 소재", destination.appendingPathComponent("02_listing_images/01_thumbnail.png"))
        return RunResult(directory: destination, succeeded: copied.count, failed: 0, cancelled: cancellation.isCancelled, warnings: warnings)
    }
}
