import AppKit
import CoreText
import CryptoKit

struct DesignChoice: Identifiable {
    let id: String
    let label: String
}

enum DesignLibrary {
    static var root: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Clipart Studio/Design Assets", isDirectory: true) }
    static var fonts: URL { root.appendingPathComponent("Fonts", isDirectory: true) }
    static var backgrounds: URL { root.appendingPathComponent("Backgrounds", isDirectory: true) }
    static func prepare() throws {
        for folder in [fonts, backgrounds] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let readme = root.appendingPathComponent("사용방법.txt")
        if !FileManager.default.fileExists(atPath: readme.path) {
            try "Fonts: .ttf, .otf, .ttc 폰트 또는 완성된 제목 이미지(PNG/JPG)를 넣으세요. 투명 PNG 제목 이미지를 권장합니다.\nBackgrounds: 배경 PNG/JPG/WEBP 이미지를 넣으세요.\n앱으로 돌아오면 목록이 갱신됩니다. 편집창의 새로고침으로도 반영할 수 있습니다.\n저장한 결과에는 선택한 디자인 소재의 복사본도 보관됩니다.\n".write(to: readme, atomically: true, encoding: .utf8)
        }
    }
    static func files(_ folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    static func register(_ file: URL) -> [String] {
        CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor] ?? []
        return descriptors.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
    }
    static let defaultFont: (name: String, file: String) = {
        let candidates = files(fonts).filter { ["ttf", "otf", "ttc"].contains($0.pathExtension.lowercased()) && $0.lastPathComponent.localizedCaseInsensitiveContains("campton") }
        var faces: [(name: String, file: String)] = []
        for file in candidates { faces += register(file).filter { $0.localizedCaseInsensitiveContains("campton") }.map { (name: $0, file: file.path) } }
        func rank(_ name: String) -> Int { name.localizedCaseInsensitiveContains("bold") ? 0 : name.localizedCaseInsensitiveContains("regular") ? 1 : 2 }
        return faces.sorted { rank($0.name) == rank($1.name) ? $0.name < $1.name : rank($0.name) < rank($1.name) }.first ?? (name: "AvenirNext-DemiBold", file: "")
    }()
    static func fontChoices() -> [DesignChoice] {
        var result = [("Baskerville", "클래식 세리프"), ("Didot", "에디토리얼 세리프"), ("SnellRoundhand", "캘리그래피"), ("SavoyeLetPlain", "부드러운 손글씨"), ("Cochin", "빈티지 세리프"), ("AvenirNext-DemiBold", "모던 산세리프")]
            .filter { NSFont(name: $0.0, size: 24) != nil }.map { DesignChoice(id: "system:" + $0.0, label: $0.1 + " · " + $0.0) }
        for file in files(fonts) {
            if ["ttf", "otf", "ttc"].contains(file.pathExtension.lowercased()) {
                for name in register(file) { result.append(DesignChoice(id: "font:" + file.path + "|" + name, label: "폰트 · " + name)) }
            } else if ImageEngine.extensions.contains(file.pathExtension.lowercased()) { result.append(DesignChoice(id: "image:" + file.path, label: "제목 이미지 · " + file.deletingPathExtension().lastPathComponent)) }
        }
        let preferred = defaultFont
        let preferredID = preferred.file.isEmpty ? "system:" + preferred.name : "font:" + preferred.file + "|" + preferred.name
        if let i = result.firstIndex(where: { $0.id == preferredID }) {
            let first = result.remove(at: i)
            result.insert(DesignChoice(id: first.id, label: "기본 · " + preferred.name), at: 0)
        }
        let campton = result.dropFirst().filter { $0.label.localizedCaseInsensitiveContains("campton") }
        let others = result.dropFirst().filter { !$0.label.localizedCaseInsensitiveContains("campton") }
        return Array(result.prefix(1)) + campton + others
    }
    static func backgroundChoices() -> [DesignChoice] {
        var result = [("paper", "아이보리 페이퍼"), ("white", "클린 화이트"), ("stripes", "소프트 스트라이프"), ("gingham", "미니 깅엄"), ("tartan", "헤리티지 타탄")].map { DesignChoice(id: $0.0, label: $0.1) }
        result += files(backgrounds).filter { ImageEngine.extensions.contains($0.pathExtension.lowercased()) }.map { DesignChoice(id: "image:" + $0.path, label: $0.deletingPathExtension().lastPathComponent) }
        return result
    }
    static func resolve(_ settings: StudioSettings, in directory: URL) -> StudioSettings {
        var config = settings
        func path(_ original: String) -> String {
            guard !original.isEmpty else { return "" }
            let local = directory.appendingPathComponent("design_assets/" + URL(fileURLWithPath: original).lastPathComponent)
            if FileManager.default.fileExists(atPath: local.path) { return local.path }
            return original
        }
        config.coverDesign.fontFile = path(config.coverDesign.fontFile)
        config.coverDesign.titleImage = path(config.coverDesign.titleImage)
        config.coverDesign.backgroundImage = path(config.coverDesign.backgroundImage)
        if let pages = config.detailPages { config.detailPages = pages.map { page in
            var p = page; p.design.fontFile = path(p.design.fontFile); p.design.titleImage = path(p.design.titleImage); p.design.backgroundImage = path(p.design.backgroundImage); return p
        } }
        return config
    }
    static func snapshot(_ settings: StudioSettings, in directory: URL) throws -> StudioSettings {
        var config = resolve(settings, in: directory)
        func copy(_ path: String) throws -> String {
            guard !path.isEmpty else { return "" }
            let original = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: path) else { throw StudioError.message("디자인 소재를 찾을 수 없습니다: \(original.lastPathComponent). 디자인 탭에서 다시 선택하세요.") }
            let data = try Data(contentsOf: original, options: .mappedIfSafe)
            let digest = SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
            let file = directory.appendingPathComponent("design_assets/\(digest).\(original.pathExtension.lowercased())")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: file.path) { try data.write(to: file, options: .atomic) }
            return file.path
        }
        config.coverDesign.fontFile = try copy(config.coverDesign.fontFile)
        config.coverDesign.titleImage = try copy(config.coverDesign.titleImage)
        config.coverDesign.backgroundImage = try copy(config.coverDesign.backgroundImage)
        if let pages = config.detailPages { config.detailPages = try pages.map { page in
            var p = page; p.design.fontFile = try copy(p.design.fontFile); p.design.titleImage = try copy(p.design.titleImage); p.design.backgroundImage = try copy(p.design.backgroundImage); return p
        } }
        return config
    }
}
