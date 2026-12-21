import SwiftUI
import AppKit

/// Only cover assets and cover settings are changed. Originals and customer ZIP stay intact.
enum CoverEditorStore {
    @discardableResult static func save(directory: URL, settings: StudioSettings, progress: (Double, String) -> Void) throws -> StudioSettings {
        let (report, urls) = try SalesExporter.assets(from: directory)
        var config = report.settings
        config.coverTitle = settings.coverTitle
        config.coverDesign = settings.coverDesign
        config.palette = settings.palette
        config.coverLayout = CollageScene.resolvedLayout(urls: urls, saved: settings.coverLayout)
        config = try DesignLibrary.snapshot(config, in: directory)
        let fm = FileManager.default
        let stage = directory.appendingPathComponent(".cover-edit-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        let scene = try CollageScene(urls: urls, settings: config)
        var paths = ["02_listing_images/01_thumbnail.png", "cover-layout.json", "manifest.json"]
        let thumbnail = stage.appendingPathComponent(paths[0])
        try fm.createDirectory(at: thumbnail.deletingLastPathComponent(), withIntermediateDirectories: true)
        progress(0.05, "편집한 표지 저장 준비 중…")
        try ImageEngine.save(scene.render(width: 2800, height: config.landscape ? 2100 : 2800), to: thumbnail)
        let moviePath = "03_video/01_listing_video.mp4"
        if config.createVideo || fm.fileExists(atPath: directory.appendingPathComponent(moviePath).path) {
            let movie = stage.appendingPathComponent(moviePath)
            try fm.createDirectory(at: movie.deletingLastPathComponent(), withIntermediateDirectories: true)
            try scene.movie(to: movie, cancellation: Cancellation()) { p in progress(0.10 + p * 0.80, "같은 배치로 영상 저장 중… \(Int(p * 100))%") }
            paths.append(moviePath)
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(config).write(to: stage.appendingPathComponent("cover-layout.json"), options: .atomic)
        let updated = RunReport(version: "1.5.1", created: report.created, settings: config, files: report.files, cancelled: report.cancelled, note: report.note)
        try encoder.encode(updated).write(to: stage.appendingPathComponent("manifest.json"), options: .atomic)
        let date = DateFormatter(); date.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let backup = directory.appendingPathComponent("cover_history/\(date.string(from: Date()))_\(UUID().uuidString.prefix(6))", isDirectory: true)
        var existed = Set<String>()
        for path in paths {
            let original = directory.appendingPathComponent(path)
            if fm.fileExists(atPath: original.path) {
                let copy = backup.appendingPathComponent(path)
                try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: original, to: copy); existed.insert(path)
            }
        }
        var committed: [String] = []
        do {
            for path in paths {
                let target = directory.appendingPathComponent(path)
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(contentsOf: stage.appendingPathComponent(path), options: .mappedIfSafe).write(to: target, options: .atomic)
                committed.append(path)
            }
        } catch {
            for path in committed.reversed() {
                if existed.contains(path) { try? Data(contentsOf: backup.appendingPathComponent(path)).write(to: directory.appendingPathComponent(path), options: .atomic) }
                else { try? fm.removeItem(at: directory.appendingPathComponent(path)) }
            }
            throw error
        }
        progress(1, "저장 완료 · 이전 버전은 cover_history에 보관했습니다.")
        return config
    }
}

@MainActor final class CoverEditorSession: ObservableObject, Identifiable {
    let id = UUID()
    let directory: URL
    let urls: [URL]
    @Published var scene: CollageScene
    @Published var settings: StudioSettings
    @Published var placements: [CoverPlacement]
    @Published var selected: String?
    @Published var saving = false
    @Published var progress = 0.0
    @Published var status = "이미지를 클릭하고 드래그하세요. 방향키로 미세 이동 · Shift로 크게 이동"
    @Published var error: String?
    @Published var dirty = false
    @Published var fonts: [DesignChoice] = []
    @Published var backgrounds: [DesignChoice] = []
    private var savedDesign: CoverDesign
    private var savedCoverTitle: String
    private var savedPalette: String
    init(directory: URL) throws {
        self.directory = directory
        let (report, urls) = try SalesExporter.assets(from: directory)
        self.urls = urls; settings = report.settings
        savedDesign = report.settings.coverDesign; savedCoverTitle = report.settings.coverTitle; savedPalette = report.settings.palette
        let initialScene = try CollageScene(urls: urls, settings: report.settings, loadAllAssets: true)
        scene = initialScene; placements = initialScene.placements
        selected = CoverArtwork.titleID
        refreshLibrary()
    }
    func update(_ p: CoverPlacement) {
        guard let i = placements.firstIndex(where: { $0.id == p.id }) else { return }
        placements[i] = p; dirty = true
    }
    func reorder(front: Bool) {
        guard let i = placements.firstIndex(where: { $0.id == selected }) else { return }
        let p = placements.remove(at: i)
        if front { placements.append(p) } else { placements.insert(p, at: 0) }
        dirty = true
    }
    func moveLayer(_ offset: Int) {
        guard let i = placements.firstIndex(where: { $0.id == selected }), placements.indices.contains(i + offset) else { return }
        placements.swapAt(i, i + offset); dirty = true
    }
    func reorderRows(from: IndexSet, to: Int) {
        var list = Array(placements.reversed()); list.move(fromOffsets: from, toOffset: to)
        placements = Array(list.reversed()); dirty = true
    }
    func refreshLibrary() {
        Task {
            do {
                let choices = try await Task.detached(priority: .userInitiated) {
                    try DesignLibrary.prepare()
                    return (DesignLibrary.fontChoices(), DesignLibrary.backgroundChoices())
                }.value
                fonts = choices.0; backgrounds = choices.1
            } catch { self.error = error.localizedDescription }
        }
    }
    func refreshDesign() {
        do {
            var config = settings; config.coverLayout = placements
            scene = try CollageScene(urls: urls, settings: config, loadAllAssets: true, cachedImages: scene.images)
            if settings.coverDesign != savedDesign || settings.coverTitle != savedCoverTitle || settings.palette != savedPalette { dirty = true }
        } catch { self.error = error.localizedDescription }
    }
    func reset() { placements = CollageScene.resolvedLayout(urls: urls, saved: nil); dirty = true }
    func save(onSaved: @escaping (StudioSettings) -> Void) {
        guard !saving else { return }
        settings.coverLayout = placements
        let config = settings, folder = directory
        saving = true; progress = 0; error = nil
        Task {
            do {
                let saved = try await Task.detached(priority: .userInitiated) {
                    return try CoverEditorStore.save(directory: folder, settings: config) { p, message in
                        Task { @MainActor in self.progress = p; self.status = message }
                    }
                }.value
                savedDesign = saved.coverDesign; savedCoverTitle = saved.coverTitle; savedPalette = saved.palette; settings = saved
                dirty = false; progress = 1; status = "저장 완료 · 배치도 함께 저장했습니다."
                onSaved(saved)
            } catch { self.error = error.localizedDescription; status = "저장하지 못했습니다. 다시 시도해 주세요." }
            saving = false
        }
    }
}

struct CoverEditorView: View {
    @ObservedObject var session: CoverEditorSession
    var onSaved: (StudioSettings) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClose = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("표지 배치 편집").font(.title2.bold())
                    Text("이미지 선택 → 드래그로 이동 → 크기·회전 조절 → 저장").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("자동 배치로 초기화") { session.reset() }
                Button("닫기") { if session.dirty { confirmClose = true } else { dismiss() } }
            }.padding(20).disabled(session.saving)
            Divider()
            HStack(spacing: 0) {
                GeometryReader { proxy in
                    let ratio: CGFloat = session.settings.landscape ? 4.0 / 3 : 1
                    let width = min(proxy.size.width - 32, (proxy.size.height - 32) * ratio)
                    CoverCanvas(scene: session.scene, placements: $session.placements, selected: $session.selected, onEdit: { session.dirty = true })
                        .frame(width: max(1, width), height: max(1, width / ratio))
                        .shadow(color: .black.opacity(0.12), radius: 8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }.background(Color(white: 0.93)).disabled(session.saving)
                Divider()
                CoverInspector(session: session).frame(width: 300).disabled(session.saving)
            }
            Divider()
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(session.status).font(.system(size: 11))
                    if session.saving { ProgressView(value: session.progress) }
                    else { Text("표지 PNG·배치 저장 · 영상이 있으면 같은 배치로 갱신 · 이전 파일 자동 보관").font(.system(size: 10)).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button(session.saving ? "저장 중…" : "배치 저장") { session.save(onSaved: onSaved) }.buttonStyle(.borderedProminent).disabled(session.saving)
            }.padding(18)
        }.frame(width: 1040, height: 740)
        .interactiveDismissDisabled(session.dirty || session.saving)
        .alert("저장하지 않은 배치를 닫을까요?", isPresented: $confirmClose) {
            Button("계속 편집", role: .cancel) {}
            Button("변경 취소 후 닫기", role: .destructive) { dismiss() }
        }
        .alert("저장 오류", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) { Button("확인") { session.error = nil } } message: { Text(session.error ?? "") }
    }
    private func value<T>(_ placement: CoverPlacement, _ path: WritableKeyPath<CoverPlacement, T>) -> Binding<T> {
        Binding(get: { (session.placements.first { $0.id == placement.id } ?? placement)[keyPath: path] }, set: { v in
            guard var p = session.placements.first(where: { $0.id == placement.id }) else { return }
            p[keyPath: path] = v; session.update(p)
        })
    }
}

struct CoverCanvas: NSViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    let scene: any EditableArtScene
    @Binding var placements: [CoverPlacement]
    @Binding var selected: String?
    var onEdit: () -> Void
    func makeNSView(context: Context) -> CoverCanvasView { CoverCanvasView() }
    func updateNSView(_ view: CoverCanvasView, context: Context) {
        view.scene = scene; view.placements = placements; view.selected = selected
        view.enabled = isEnabled
        view.onSelect = { selected = $0 }
        view.onChange = { placements = $0; onEdit() }
        view.needsDisplay = true
    }
}

final class CoverCanvasView: NSView {
    var enabled = true
    var scene: (any EditableArtScene)?
    var placements: [CoverPlacement] = []
    var selected: String?
    var onSelect: (String?) -> Void = { _ in }
    var onChange: ([CoverPlacement]) -> Void = { _ in }
    private var dragOrigin: CGPoint?
    private var initial: CoverPlacement?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { enabled }
    override func draw(_ dirtyRect: NSRect) {
        guard let scene, bounds.width > 0, bounds.height > 0 else { return }
        if let image = try? scene.renderEditing(width: Int(bounds.width * 2), height: Int(bounds.height * 2), layout: placements) {
            NSImage(cgImage: image, size: bounds.size).draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        }
        if let p = placements.first(where: { $0.id == selected && $0.visible }), let image = scene.images[p.filename] {
            let rect = fittedRect(p, image: image)
            let transform = AffineTransform(translationByX: rect.midX, byY: rect.midY)
            var rotation = transform; rotation.rotate(byDegrees: -p.rotation)
            let outline = NSBezierPath(rect: CGRect(x: -rect.width / 2 - 3, y: -rect.height / 2 - 3, width: rect.width + 6, height: rect.height + 6))
            outline.transform(using: rotation); NSColor.controlAccentColor.setStroke(); outline.lineWidth = 2; outline.stroke()
        }
    }
    func fittedRect(_ p: CoverPlacement, image: CGImage) -> CGRect {
        let size = bounds.width * p.scale, factor = size / CGFloat(max(image.width, image.height))
        let w = CGFloat(image.width) * factor, h = CGFloat(image.height) * factor
        return CGRect(x: p.x * bounds.width - w / 2, y: p.y * bounds.height - h / 2, width: w, height: h)
    }
    override func mouseDown(with event: NSEvent) {
        guard enabled else { return }
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        let hit = placements.reversed().first { p in
            guard p.visible, let image = scene?.images[p.filename] else { return false }
            let rect = fittedRect(p, image: image), a = p.rotation * .pi / 180
            let dx = point.x - rect.midX, dy = point.y - rect.midY
            let local = CGPoint(x: dx * cos(a) - dy * sin(a), y: dx * sin(a) + dy * cos(a))
            return abs(local.x) <= rect.width / 2 && abs(local.y) <= rect.height / 2
        }
        selected = hit?.id; onSelect(selected); initial = hit; dragOrigin = point; needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard enabled else { return }
        guard var p = initial, let origin = dragOrigin, bounds.width > 0, bounds.height > 0 else { return }
        let point = convert(event.locationInWindow, from: nil)
        p.x = min(1, max(0, p.x + (point.x - origin.x) / bounds.width))
        p.y = min(1, max(0, p.y + (point.y - origin.y) / bounds.height))
        if let i = placements.firstIndex(where: { $0.id == p.id }) { placements[i] = p; onChange(placements); needsDisplay = true }
    }
    override func mouseUp(with event: NSEvent) { initial = nil; dragOrigin = nil }
    override func keyDown(with event: NSEvent) {
        guard enabled else { return }
        guard let i = placements.firstIndex(where: { $0.id == selected }) else { return }
        let amount: Double = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 123: placements[i].x = max(0, placements[i].x - amount / 1400)
        case 124: placements[i].x = min(1, placements[i].x + amount / 1400)
        case 125: placements[i].y = min(1, placements[i].y + amount / (scene?.height ?? 1050))
        case 126: placements[i].y = max(0, placements[i].y - amount / (scene?.height ?? 1050))
        case 51, 117: placements[i].visible = false
        default: super.keyDown(with: event); return
        }
        onChange(placements); needsDisplay = true
    }
}
