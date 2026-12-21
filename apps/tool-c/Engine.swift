import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

struct ImageEntry: Identifiable, Sendable {
    let id = UUID()
    let url: URL
}
struct FileRecord: Codable {
    let source: String
    let output: String?
    let width: Int?
    let height: Int?
    let background: String?
    let error: String?
}
struct RunReport: Codable {
    let version: String
    let created: String
    let settings: StudioSettings
    let files: [FileRecord]
    let cancelled: Bool
    let note: String
}
struct RunResult: Sendable {
    let directory: URL
    let succeeded: Int
    let failed: Int
    let cancelled: Bool
    var warnings: [String] = []
}
enum StudioError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let s) = self { return s }; return nil }
}
final class Cancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func cancel() { lock.lock(); value = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

enum ImageEngine {
    static let extensions: Set<String> = ["png", "jpg", "jpeg", "webp", "tif", "tiff", "heic", "bmp"]
    static let context = CIContext(options: [.cacheIntermediates: false])
    static let ink = NSColor(calibratedRed: 0.12, green: 0.16, blue: 0.16, alpha: 1)
    static let accent = NSColor(calibratedRed: 0.16, green: 0.40, blue: 0.33, alpha: 1)
    static let paper = NSColor(calibratedRed: 0.97, green: 0.96, blue: 0.93, alpha: 1)

    static func scan(_ folder: URL) throws -> [ImageEntry] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
            .filter { extensions.contains($0.pathExtension.lowercased()) && ((try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { ImageEntry(url: $0) }
    }
    // Keep the input tree intact. The top-level output folder is never input.
    static func scanTree(_ folder: URL) throws -> (entries: [ImageEntry], directories: [URL]) {
        let base = folder.standardizedFileURL
        var scanError: Error?
        guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey], options: [], errorHandler: { _, error in scanError = error; return false }) else {
            throw StudioError.message("폴더를 읽을 수 없습니다.")
        }
        var entries: [ImageEntry] = [], directories: [URL] = []
        let outputPath = base.appendingPathComponent("output", isDirectory: true).standardizedFileURL.path
        while let url = enumerator.nextObject() as? URL {
            if url.standardizedFileURL.path == outputPath { enumerator.skipDescendants(); continue }
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
            if values.isSymbolicLink == true { enumerator.skipDescendants(); continue }
            if values.isDirectory == true { directories.append(url) }
            else if values.isRegularFile == true && extensions.contains(url.pathExtension.lowercased()) { entries.append(ImageEntry(url: url)) }
        }
        if let scanError { throw scanError }
        entries.sort { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
        directories.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return (entries, directories)
    }
    static func runImageTree(folder: URL, entries: [ImageEntry], model: BackgroundModel = .classic, removeBackground: Bool = true, resizeTo3000: Bool = true, preserveDirectoryTree: Bool = true, cancellation: Cancellation, progress: @escaping (Double, String, URL?) -> Void) throws -> RunResult {
        guard !entries.isEmpty else { throw StudioError.message("선택한 폴더와 하위 폴더에 이미지가 없습니다.") }
        let fm = FileManager.default, base = folder.standardizedFileURL
        let basePrefix = base.path.hasSuffix("/") ? base.path : base.path + "/"
        func relativePath(_ url: URL) throws -> String {
            let path = url.standardizedFileURL.path
            guard path.hasPrefix(basePrefix) else { throw StudioError.message("선택한 폴더 밖의 파일을 처리할 수 없습니다.") }
            return String(path.dropFirst(basePrefix.count))
        }
        // Snapshot directories before creating output, and never follow symlinks.
        let dirs = try preserveDirectoryTree ? scanTree(base).directories : []
        let output = base.appendingPathComponent("output", isDirectory: true)
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let date = DateFormatter(); date.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let stamp = date.string(from: Date())
        var destination = output.appendingPathComponent(stamp, isDirectory: true), suffix = 2
        while fm.fileExists(atPath: destination.path) {
            destination = output.appendingPathComponent("\(stamp)_\(suffix)", isDirectory: true); suffix += 1
        }
        try fm.createDirectory(at: destination, withIntermediateDirectories: false)
        for dir in dirs { try fm.createDirectory(at: destination.appendingPathComponent(try relativePath(dir), isDirectory: true), withIntermediateDirectories: true) }
        func pathKey(_ relative: String) -> String {
            let parent = (relative as NSString).deletingLastPathComponent
            let leaf = (relative as NSString).lastPathComponent
            return ((parent == "." ? "" : parent) + "/" + leaf).precomposedStringWithCanonicalMapping.lowercased()
        }
        // Reserve folder names and original PNG names before assigning names to
        // other formats, so a JPG never steals an existing PNG's name.
        var used = Set(try dirs.map { pathKey(try relativePath($0)) })
        let reservedPNGs = Set(try entries.filter { $0.url.pathExtension.lowercased() == "png" }.map { pathKey(try relativePath($0.url)) })
        var succeeded = 0, failed = 0
        var worker: AIWorker?
        if removeBackground && model != .classic {
            progress(0, "\(model.label) 모델 준비 중…", nil)
            worker = try AIWorker(model: model)
        }
        defer { worker?.stop() }
        var config = StudioSettings(); config.width = 3000; config.padding = 0
        for (index, entry) in entries.enumerated() {
            if cancellation.isCancelled { break }
            let relative = try relativePath(entry.url)
            progress(Double(index) / Double(entries.count), "\(index + 1)/\(entries.count) · \(relative)", nil)
            autoreleasepool {
                do {
                    let relURL = URL(fileURLWithPath: relative)
                    let parent = (relative as NSString).deletingLastPathComponent
                    let outputDir = parent.isEmpty || parent == "." ? destination : destination.appendingPathComponent(parent, isDirectory: true)
                    try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
                    let stem = relURL.deletingPathExtension().lastPathComponent
                    var filename = stem + ".png"
                    func key(_ name: String) -> String { pathKey(parent.isEmpty || parent == "." ? name : parent + "/" + name) }
                    let originalPNG = entry.url.pathExtension.lowercased() == "png"
                    if used.contains(key(filename)) || (!originalPNG && reservedPNGs.contains(key(filename))) {
                        let ext = entry.url.pathExtension.lowercased()
                        filename = stem + "_" + ext + ".png"
                        var n = 2
                        while used.contains(key(filename)) || reservedPNGs.contains(key(filename)) { filename = stem + "_" + ext + "_\(n).png"; n += 1 }
                        progress(Double(index) / Double(entries.count), "이름 중복 · \(relative) → \(filename)", nil)
                    }
                    used.insert(key(filename))
                    let image = try loadFull(entry.url)
                    let target = outputDir.appendingPathComponent(filename)
                    if !removeBackground && !resizeTo3000 && originalPNG {
                        // Preserve the PNG byte-for-byte if no image operation is selected.
                        try fm.copyItem(at: entry.url, to: target)
                    } else {
                        let foreground: CGImage
                        if !removeBackground { foreground = image }
                        else if try hasTransparency(image) { foreground = image }
                        else if let worker { foreground = try worker.cutout(source: entry.url) }
                        else { foreground = try cutout(image) }
                        let resultImage = try resizeTo3000 ? resizeFullCanvas(foreground, width: config.width) : foreground
                        let dpi: (Double, Double)? = resizeTo3000 ? (300, 300) : originalDPI(entry.url)
                        try save(resultImage, to: target, dpi: dpi)
                    }
                    succeeded += 1
                    progress(Double(index + 1) / Double(entries.count), "완료 · \(relative)", target)
                } catch {
                    failed += 1
                    progress(Double(index + 1) / Double(entries.count), "실패 · \(relative): \(error.localizedDescription)", nil)
                }
            }
        }
        let stopped = cancellation.isCancelled
        progress(Double(succeeded + failed) / Double(entries.count), stopped ? "중단됨 · \(succeeded)개 완료, \(failed)개 실패" : "완료 · \(succeeded)개 성공, \(failed)개 실패", nil)
        return RunResult(directory: destination, succeeded: succeeded, failed: failed, cancelled: stopped)
    }
    static func load(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw StudioError.message("이미지를 읽을 수 없습니다: \(url.lastPathComponent)") }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 12000, kCGImageSourceCreateThumbnailWithTransform: true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw StudioError.message("지원하지 않거나 손상된 이미지입니다.") }
        return image
    }
    // Preserve full original pixel dimensions when resizing is turned off.
    static func loadFull(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else { throw StudioError.message("이미지를 읽을 수 없습니다: \(url.lastPathComponent)") }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: max(width, height), kCGImageSourceCreateThumbnailWithTransform: true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw StudioError.message("지원하지 않거나 손상된 이미지입니다.") }
        return image
    }
    static func originalDPI(_ url: URL) -> (Double, Double)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let x = (properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue,
              let y = (properties[kCGImagePropertyDPIHeight] as? NSNumber)?.doubleValue,
              x > 0, y > 0 else { return nil }
        return (x, y)
    }
    static func rgba(_ image: CGImage) throws -> (CGContext, [UInt8]) {
        let w = image.width, h = image.height
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { throw StudioError.message("이미지 메모리를 확보할 수 없습니다.") }
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = c.data else { throw StudioError.message("픽셀을 읽을 수 없습니다.") }
        return (c, Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: w * h * 4)))
    }
    static func hasTransparency(_ image: CGImage) throws -> Bool {
        // Test meaningful alpha rather than trusting an RGBA file's metadata.
        let (_, bytes) = try rgba(image)
        var transparent = 0
        for index in stride(from: 3, to: bytes.count, by: 4) {
            if bytes[index] < 245 { transparent += 1 }
        }
        return transparent >= max(4, image.width * image.height / 1000)
    }
    static func trim(_ image: CGImage) throws -> CGImage {
        let (c, bytes) = try rgba(image)
        var minX = image.width, minY = image.height, maxX = -1, maxY = -1
        for y in 0..<image.height {
            for x in 0..<image.width where bytes[(y * image.width + x) * 4 + 3] > 8 {
                minX = min(minX, x); minY = min(minY, y)
                maxX = max(maxX, x); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { throw StudioError.message("남아 있는 피사체가 없습니다. 배경 제거 옵션을 확인해 주세요.") }
        guard let normalized = c.makeImage(), let cropped = normalized.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)) else { throw StudioError.message("투명 여백을 정리하지 못했습니다.") }
        return cropped
    }
    // White clipart backgrounds are best removed by connectivity, not by asking
    // Vision to guess which disconnected marks belong to the main subject.
    static func removeWhiteBackground(_ image: CGImage) throws -> CGImage? {
        let width = image.width, height = image.height
        guard width > 1, height > 1 else { return nil }
        let (canvas, pixels) = try rgba(image)
        // Estimate the light background from the image border rather than
        // assuming pure RGB white; scans often have an off-white paper tone.
        let stepX = max(1, width / 512), stepY = max(1, height / 512)
        var border: [Int] = []
        for x in stride(from: 0, to: width, by: stepX) { border.append(x); border.append((height - 1) * width + x) }
        for y in stride(from: 0, to: height, by: stepY) { border.append(y * width); border.append(y * width + width - 1) }
        func median(_ channel: Int) -> Int {
            let values = border.map { Int(pixels[$0 * 4 + channel]) }.sorted()
            return values[values.count / 2]
        }
        let red = median(0), green = median(1), blue = median(2)
        guard min(red, green, blue) >= 235, max(red, green, blue) - min(red, green, blue) <= 16 else { return nil }
        func isWhite(_ index: Int) -> Bool {
            let p = index * 4
            return abs(Int(pixels[p]) - red) <= 7 && abs(Int(pixels[p + 1]) - green) <= 7 && abs(Int(pixels[p + 2]) - blue) <= 7 && pixels[p + 3] >= 248
        }
        guard border.filter(isWhite).count * 100 >= border.count * 90 else { return nil }
        // Keep opaque white pixels that Vision identifies as part of a subject,
        // including white shapes that touch the outer white background.
        var visionError: NSError?
        let visionImage = StudioCutout(image, &visionError)
        let visionPixels: [UInt8]?
        if let visionImage, visionImage.width == width, visionImage.height == height,
           let (_, bytes) = try? rgba(visionImage) {
            visionPixels = bytes
        } else {
            visionPixels = nil
        }
        func isBackground(_ index: Int) -> Bool {
            guard isWhite(index) else { return false }
            return (visionPixels?[index * 4 + 3] ?? 0) < 248
        }
        var visited = [UInt8](repeating: 0, count: width * height)
        guard let buffer = canvas.data?.assumingMemoryBound(to: UInt8.self) else {
            throw StudioError.message("이미지 픽셀을 읽을 수 없습니다.")
        }
        func removeComponent(_ seed: Int) {
            var stack = [seed]
            var spans: [(Int, Int)] = []
            var count = 0, touchesBorder = false
            var minX = width, maxX = 0, minY = height, maxY = 0
            while let current = stack.popLast() {
                if visited[current] != 0 || !isBackground(current) { continue }
                let y = current / width
                var left = current % width, right = left
                while left > 0 && visited[y * width + left - 1] == 0 && isBackground(y * width + left - 1) { left -= 1 }
                while right + 1 < width && visited[y * width + right + 1] == 0 && isBackground(y * width + right + 1) { right += 1 }
                let start = y * width + left, end = y * width + right
                for index in start...end { visited[index] = 1 }
                spans.append((start, end)); count += right - left + 1
                minX = min(minX, left); maxX = max(maxX, right); minY = min(minY, y); maxY = max(maxY, y)
                if left == 0 || right == width - 1 || y == 0 || y == height - 1 { touchesBorder = true }
                for nextY in [y - 1, y + 1] where nextY >= 0 && nextY < height {
                    var inRun = false
                    for x in left...right {
                        let index = nextY * width + x
                        let available = visited[index] == 0 && isBackground(index)
                        if available && !inRun { stack.append(index) }
                        inRun = available
                    }
                }
            }
            // A very large, central, enclosed background is a frame opening.
            // Small white areas within artwork stay opaque.
            let frameOpening = count > width * height / 10 && (maxX - minX) > width / 4 && (maxY - minY) > height / 4
            if touchesBorder || frameOpening {
                for (start, end) in spans {
                    for index in start...end {
                        let p = index * 4
                        buffer[p] = 0; buffer[p + 1] = 0; buffer[p + 2] = 0; buffer[p + 3] = 0
                    }
                }
            }
        }
        for index in 0..<(width * height) where visited[index] == 0 && isBackground(index) {
            removeComponent(index)
        }
        guard let output = canvas.makeImage() else { throw StudioError.message("투명 배경 이미지를 만들지 못했습니다.") }
        return output
    }
    static func cutout(_ image: CGImage) throws -> CGImage {
        if let whiteRemoved = try removeWhiteBackground(image) { return whiteRemoved }
        var error: NSError?
        guard let output = StudioCutout(image, &error) else { throw error ?? NSError(domain: "ClipartStudio", code: 2, userInfo: [NSLocalizedDescriptionKey: "배경을 제거하지 못했습니다."]) }
        return output
    }
    // Clamp at the original canvas boundary so an opaque edge stays opaque
    // when Lanczos sampling reaches just beyond the source image.
    static func resizeFullCanvas(_ image: CGImage, width: Int) throws -> CGImage {
        let height = max(1, Int((Double(width) * Double(image.height) / Double(image.width)).rounded()))
        guard height <= 24000, width * height <= 72_000_000 else { throw StudioError.message("이미지가 너무 길어 안전하게 확대할 수 없습니다.") }
        let scale = Double(width) / Double(image.width)
        let scaled = CIImage(cgImage: image).clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1.0])
        guard let result = context.createCGImage(scaled, from: CGRect(x: 0, y: 0, width: width, height: height)) else { throw StudioError.message("크기를 변경하지 못했습니다.") }
        return result
    }
    static func resize(_ image: CGImage, settings: StudioSettings) throws -> CGImage {
        let width = settings.width
        let height = max(1, Int((Double(width) * Double(image.height) / Double(image.width)).rounded()))
        guard height <= 24000, width * height <= 72_000_000 else { throw StudioError.message("이미지가 너무 길어 안전하게 확대할 수 없습니다. 가로 크기를 줄여 주세요.") }
        let scale = Double(width) * (1 - 2 * settings.padding) / Double(image.width)
        let ci = CIImage(cgImage: image).applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1.0])
        let transformed = ci.transformed(by: CGAffineTransform(translationX: (Double(width) - ci.extent.width) / 2 - ci.extent.minX, y: (Double(height) - ci.extent.height) / 2 - ci.extent.minY))
        guard let out = context.createCGImage(transformed, from: CGRect(x: 0, y: 0, width: width, height: height)) else { throw StudioError.message("크기를 변경하지 못했습니다.") }
        return out
    }
    static func save(_ image: CGImage, to url: URL, dpi: (Double, Double)? = (300, 300)) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw StudioError.message("파일을 만들 수 없습니다: \(url.path)") }
        let options: CFDictionary? = dpi.map { [kCGImagePropertyDPIWidth: $0.0, kCGImagePropertyDPIHeight: $0.1] as CFDictionary }
        CGImageDestinationAddImage(dest, image, options)
        guard CGImageDestinationFinalize(dest) else { throw StudioError.message("저장에 실패했습니다: \(url.lastPathComponent)") }
    }
    static func drawCanvas(width: Int, height: Int, _ draw: (CGContext) -> Void) throws -> CGImage {
        guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw StudioError.message("캔버스를 만들 수 없습니다.") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        c.interpolationQuality = .high
        draw(c)
        NSGraphicsContext.restoreGraphicsState()
        guard let output = c.makeImage() else { throw StudioError.message("캔버스를 렌더링하지 못했습니다.") }
        return output
    }
    static func text(_ string: String, rect: CGRect, size: CGFloat, color: NSColor = ink, bold: Bool = false, align: NSTextAlignment = .left) {
        let style = NSMutableParagraphStyle(); style.alignment = align; style.lineBreakMode = .byWordWrapping
        (string as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular), .foregroundColor: color, .paragraphStyle: style])
    }
    static func fittedText(_ string: String, rect: CGRect, size: CGFloat, color: NSColor = ink, bold: Bool = false, align: NSTextAlignment = .left) {
        var s = size
        while s > 18 {
            let bounds = (string as NSString).boundingRect(with: NSSize(width: rect.width, height: 10000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: NSFont.systemFont(ofSize: s, weight: bold ? .semibold : .regular)])
            if bounds.height <= rect.height { break }; s -= 2
        }
        text(string, rect: rect, size: s, color: color, bold: bold, align: align)
    }
    static func fill(_ color: NSColor, rect: CGRect, radius: CGFloat = 0) {
        color.setFill(); NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }
    static func fit(_ image: CGImage, into rect: CGRect, c: CGContext) {
        let factor = min(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * factor, height: CGFloat(image.height) * factor)
        c.draw(image, in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
    }
    static func previewImage(_ url: URL, maxSize: Int = 600) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxSize, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
    }
    static func sheet(urls: [URL], settings: StudioSettings, page: Int, thumbnail: Bool, total: Int? = nil) throws -> CGImage {
        let w = 2800, h = settings.landscape ? 2100 : 2800
        return try drawCanvas(width: w, height: h) { c in
            let W = CGFloat(w), H = CGFloat(h)
            let color = SalesPalette(settings.palette).accent
            fill(.white, rect: CGRect(x: 0, y: 0, width: W, height: H))
            fill(color, rect: CGRect(x: 78, y: H - 120, width: 70, height: 8), radius: 4)
            text(thumbnail ? "THE CLIPART COLLECTION" : "WHAT'S INCLUDED  /  \(String(format: "%02d", page))", rect: CGRect(x: 78, y: H - 180, width: W - 156, height: 44), size: 29, color: color, bold: true)
            fittedText(settings.title, rect: CGRect(x: 78, y: H - 390, width: W - 156, height: 180), size: thumbnail ? 105 : 85, bold: true)
            let grid = CGRect(x: 78, y: 230, width: W - 156, height: H - 670)
            let n = max(1, urls.count)
            let columns = max(1, Int(ceil(sqrt(Double(n) * Double(grid.width / grid.height)))))
            let rows = Int(ceil(Double(n) / Double(columns)))
            let cw = grid.width / CGFloat(columns), ch = grid.height / CGFloat(rows)
            for (i, url) in urls.enumerated() {
                let col = i % columns, row = i / columns
                let cell = CGRect(x: grid.minX + CGFloat(col) * cw, y: grid.maxY - CGFloat(row + 1) * ch, width: cw, height: ch)
                fill(.white, rect: cell.insetBy(dx: 10, dy: 10), radius: 24)
                if let image = previewImage(url, maxSize: 1000) { fit(image, into: cell.insetBy(dx: 34, dy: thumbnail ? 32 : 48), c: c) }
                if !thumbnail { text(String(format: "%02d", (page - 1) * settings.perPage + i + 1), rect: CGRect(x: cell.minX + 20, y: cell.minY + 14, width: cw - 40, height: 32), size: 19, color: .secondaryLabelColor, align: .center) }
                if !settings.shop.isEmpty { text(settings.shop, rect: cell.insetBy(dx: 20, dy: 30), size: 22, color: ink.withAlphaComponent(0.14), align: .center) }
            }
            fill(ink, rect: CGRect(x: 78, y: 185, width: W - 156, height: 2))
            text("\(total ?? urls.count) PNG FILES   ·   300 DPI   ·   \(settings.width) PX WIDE", rect: CGRect(x: 78, y: 112, width: W - 156, height: 44), size: 31, bold: true)
            text("\(settings.removeBackground ? "TRANSPARENT BACKGROUND   ·   " : "")\(settings.license.uppercased())", rect: CGRect(x: 78, y: 65, width: W - 156, height: 36), size: 24, color: color)
        }
    }
    static func slug(_ string: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:\0\n\r")
        let value = string.components(separatedBy: forbidden).joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        return String(value.isEmpty ? "Collection" : value.prefix(70))
    }
    static func run(folder: URL, entries: [ImageEntry], settings: StudioSettings, cancellation: Cancellation, progress: @escaping (Double, String, URL?) -> Void) throws -> RunResult {
        try SalesExporter.validate(settings)
        guard !entries.isEmpty else { throw StudioError.message("선택한 폴더에 지원하는 이미지가 없습니다.") }
        guard (300...6000).contains(settings.width), (0...0.2).contains(settings.padding), (4...40).contains(settings.perPage) else { throw StudioError.message("크기·여백·페이지 설정을 확인해 주세요.") }
        let fm = FileManager.default
        let date = DateFormatter(); date.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let root = folder.appendingPathComponent("output", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let base = date.string(from: Date())
        var directory = root.appendingPathComponent(base, isDirectory: true), suffix = 2
        while fm.fileExists(atPath: directory.path) { directory = root.appendingPathComponent("\(base)_\(suffix)", isDirectory: true); suffix += 1 }
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        var settings = try DesignLibrary.snapshot(settings, in: directory)
        let clipart = directory.appendingPathComponent("01_clipart", isDirectory: true)
        let listing = directory.appendingPathComponent("02_listing_images", isDirectory: true)
        try fm.createDirectory(at: clipart, withIntermediateDirectories: true)
        try fm.createDirectory(at: listing, withIntermediateDirectories: true)
        var records: [FileRecord] = [], processed: [URL] = []
        for (i, entry) in entries.enumerated() {
            if cancellation.isCancelled { break }
            progress(Double(i) / Double(entries.count) * 0.60, "\(i + 1)/\(entries.count)  \(entry.url.lastPathComponent)", nil)
            let record: FileRecord = autoreleasepool {
                do {
                    let image = try load(entry.url)
                    let keep = try settings.removeBackground && settings.preserveAlpha && hasTransparency(image)
                    let foreground = try settings.removeBackground && !keep ? cutout(image) : image
                    let trimmed = try trim(foreground)
                    let output = try resize(trimmed, settings: settings)
                    let name = String(format: "%03d", i + 1) + "_" + slug(entry.url.deletingPathExtension().lastPathComponent) + ".png"
                    let url = clipart.appendingPathComponent(name)
                    try save(output, to: url); processed.append(url)
                    progress(Double(i + 1) / Double(entries.count) * 0.60, "완료 · \(name)", url)
                    return FileRecord(source: entry.url.lastPathComponent, output: "01_clipart/" + name, width: output.width, height: output.height, background: keep ? "existing alpha preserved" : settings.removeBackground ? "white background or Apple Vision" : "not removed", error: nil)
                } catch {
                    progress(Double(i + 1) / Double(entries.count) * 0.60, "실패 · \(entry.url.lastPathComponent): \(error.localizedDescription)", nil)
                    return FileRecord(source: entry.url.lastPathComponent, output: nil, width: nil, height: nil, background: nil, error: error.localizedDescription)
                }
            }
            records.append(record)
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        func writeReport() throws {
            let report = RunReport(version: "1.5.1", created: ISO8601DateFormatter().string(from: Date()), settings: settings, files: records, cancelled: cancellation.isCancelled, note: "Resized with Lanczos interpolation; no generative detail reconstruction. Review automatic background removal before sale.")
            try encoder.encode(report).write(to: directory.appendingPathComponent("manifest.json"), options: .atomic)
        }
        if settings.detailPages == nil { settings.detailPages = DetailDeck.defaults(urls: processed, settings: settings) }
        try writeReport()
        defer { try? writeReport() }
        var warnings: [String] = []
        if !processed.isEmpty && !cancellation.isCancelled {
            warnings = try SalesExporter.export(urls: processed, directory: directory, settings: settings, cancellation: cancellation) { p, s, u in progress(0.62 + p * 0.34, s, u) }
        }
        if !processed.isEmpty && !cancellation.isCancelled {
            progress(0.98, "납품용 ZIP을 만드는 중…", nil)
            try SalesExporter.writeLicenseAndZip(directory: directory, settings: settings)
        }
        progress(1, cancellation.isCancelled ? "중단됨 · 저장된 결과는 유지됩니다." : "완료 · \(processed.count)개 성공, \(records.filter { $0.error != nil }.count)개 실패", listing.appendingPathComponent("01_thumbnail.png"))
        return RunResult(directory: directory, succeeded: processed.count, failed: records.filter { $0.error != nil }.count, cancelled: cancellation.isCancelled, warnings: warnings)
    }
}
