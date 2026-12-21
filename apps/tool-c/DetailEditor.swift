import SwiftUI
import AppKit

enum DetailEditorStore {
    @discardableResult static func save(directory: URL, pages: [DetailPage], progress: (Double, String) -> Void) throws -> StudioSettings {
        guard pages.contains(where: \.enabled) else { throw StudioError.message("상세 페이지를 한 장 이상 켜 주세요.") }
        let (report, urls) = try SalesExporter.assets(from: directory)
        var config = report.settings; config.detailPages = pages
        config = try DesignLibrary.snapshot(config, in: directory)
        let fm = FileManager.default, stage = directory.appendingPathComponent(".detail-edit-" + UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        let newPaths = try DetailDeck.export(urls: urls, directory: stage, settings: config, cancellation: Cancellation(), progress: progress)
        let listing = directory.appendingPathComponent("02_listing_images")
        let oldPaths = (try fm.contentsOfDirectory(at: listing, includingPropertiesForKeys: nil)).filter { managed($0.lastPathComponent) }.map { "02_listing_images/" + $0.lastPathComponent }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(config).write(to: stage.appendingPathComponent("detail-pages.json"), options: .atomic)
        let report2 = RunReport(version: "1.5.1", created: report.created, settings: config, files: report.files, cancelled: report.cancelled, note: report.note)
        try encoder.encode(report2).write(to: stage.appendingPathComponent("manifest.json"), options: .atomic)
        let mediaURL = directory.appendingPathComponent("sales-media.json")
        var media = (try? JSONSerialization.jsonObject(with: Data(contentsOf: mediaURL))) as? [String: Any] ?? [:]
        var order = (media["uploadOrder"] as? [String] ?? ["02_listing_images/01_thumbnail.png"]).filter { !managed(URL(fileURLWithPath: $0).lastPathComponent) }
        let position = order.firstIndex(where: { $0 != "02_listing_images/01_thumbnail.png" && !$0.hasPrefix("03_video/") }) ?? order.count
        order.insert(contentsOf: newPaths, at: position)
        media["version"] = "1.5.1"; media["uploadOrder"] = order
        try JSONSerialization.data(withJSONObject: media, options: [.prettyPrinted, .sortedKeys]).write(to: stage.appendingPathComponent("sales-media.json"), options: .atomic)
        try fm.createDirectory(at: stage.appendingPathComponent("04_listing_text"), withIntermediateDirectories: true)
        let orderText = "Etsy 업로드 순서\n\n" + order.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n") + "\n\n구매자 전달 파일: clipart_files.zip\n상세 편집 설정: detail-pages.json\n"
        try orderText.write(to: stage.appendingPathComponent("04_listing_text/upload_order.txt"), atomically: true, encoding: .utf8)
        let paths = newPaths + ["detail-pages.json", "manifest.json", "sales-media.json", "04_listing_text/upload_order.txt"]
        let removed = oldPaths.filter { !newPaths.contains($0) }
        let date = DateFormatter(); date.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let backup = directory.appendingPathComponent("detail_history/\(date.string(from: Date()))_\(UUID().uuidString.prefix(6))")
        var existed = Set<String>()
        for path in paths + removed where fm.fileExists(atPath: directory.appendingPathComponent(path).path) {
            let target = backup.appendingPathComponent(path)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: directory.appendingPathComponent(path), to: target); existed.insert(path)
        }
        var committed: [String] = []
        do {
            for path in paths {
                let target = directory.appendingPathComponent(path)
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(contentsOf: stage.appendingPathComponent(path)).write(to: target, options: .atomic); committed.append(path)
            }
            for path in removed { try fm.removeItem(at: directory.appendingPathComponent(path)); committed.append(path) }
        } catch {
            for path in committed.reversed() {
                if existed.contains(path) { try? Data(contentsOf: backup.appendingPathComponent(path)).write(to: directory.appendingPathComponent(path), options: .atomic) }
                else { try? fm.removeItem(at: directory.appendingPathComponent(path)) }
            }
            throw error
        }
        progress(1, "상세 페이지 저장 완료 · 이전 파일은 detail_history에 보관했습니다.")
        return config
    }
    static func managed(_ name: String) -> Bool {
        name.hasSuffix(".png") && (name.hasPrefix("02_contact_sheet_") || name.hasPrefix("08_detail_"))
    }
}

@MainActor final class DetailEditorSession: ObservableObject, Identifiable {
    let id = UUID(), directory: URL, urls: [URL]
    var settings: StudioSettings
    @Published var pages: [DetailPage]
    @Published var pageID: String
    @Published var scene: DetailScene
    @Published var placements: [CoverPlacement]
    @Published var selected: String?
    @Published var fonts: [DesignChoice] = []
    @Published var backgrounds: [DesignChoice] = []
    @Published var dirty = false
    @Published var saving = false
    @Published var progress = 0.0
    @Published var status = "페이지를 선택하고 문구·소재·배치를 편집하세요."
    @Published var error: String?
    var page: DetailPage { pages.first { $0.id == pageID }! }
    init(directory: URL) throws {
        self.directory = directory
        let (report, urls) = try SalesExporter.assets(from: directory)
        self.urls = urls; settings = report.settings
        let deck = report.settings.detailPages.flatMap { $0.isEmpty ? nil : $0 } ?? DetailDeck.defaults(urls: urls, settings: report.settings)
        pages = deck; pageID = deck[0].id
        let scene = try DetailScene(urls: urls, settings: report.settings, page: deck[0])
        self.scene = scene; placements = scene.placements; selected = DetailScene.heading
        refreshLibrary()
    }
    func refreshLibrary() {
        Task { do {
            let result = try await Task.detached { try DesignLibrary.prepare(); return (DesignLibrary.fontChoices().filter { !$0.id.hasPrefix("image:") }, DesignLibrary.backgroundChoices()) }.value
            fonts = result.0; backgrounds = result.1
        } catch { self.error = error.localizedDescription } }
    }
    func selectPage(_ id: String) { pageID = id; selected = nil; rebuild() }
    func edit(_ update: (inout DetailPage) -> Void, reset: Bool = false) {
        guard let i = pages.firstIndex(where: { $0.id == pageID }) else { return }
        update(&pages[i]); if reset { pages[i].layers = nil }; dirty = true; rebuild()
    }
    func rebuild() {
        do { let next = try DetailScene(urls: urls, settings: settings, page: page, cache: scene.images); scene = next; placements = next.placements }
        catch { self.error = error.localizedDescription }
    }
    func layoutChanged() {
        guard let i = pages.firstIndex(where: { $0.id == pageID }) else { return }
        pages[i].layers = placements; dirty = true
    }
    func updateLayer(_ action: (inout CoverPlacement) -> Void) {
        guard let i = placements.firstIndex(where: { $0.id == selected }) else { return }
        action(&placements[i]); layoutChanged()
    }
    func moveLayer(_ delta: Int) {
        guard let i = placements.firstIndex(where: { $0.id == selected }), placements.indices.contains(i + delta) else { return }
        placements.swapAt(i, i + delta); layoutChanged()
    }
    func add(_ kind: String) {
        var p = DetailPage(kind: kind, title: DetailPage.kinds.first { $0.0 == kind }!.1, files: Array(urls.prefix(kind == "gallery" || kind == "free" ? settings.perPage : 1)).map(\.lastPathComponent))
        p.title = ["intro": "About the collection", "gallery": "Included Artwork", "closeup": "A closer look", "alpha": "Background preview", "free": "Collection notes"][kind] ?? p.title
        if kind == "free" { p.files = [] }
        p.design = page.design; p.palette = page.palette
        pages.append(p); dirty = true; selectPage(p.id)
    }
    func duplicate() { var p = page; p.id = UUID().uuidString; p.title += " · Copy"; let i = pages.firstIndex { $0.id == pageID }!; pages.insert(p, at: i + 1); dirty = true; selectPage(p.id) }
    func movePage(_ delta: Int) { let i = pages.firstIndex { $0.id == pageID }!; if pages.indices.contains(i + delta) { pages.swapAt(i, i + delta); dirty = true } }
    func remove() { guard pages.count > 1 else { return }; pages.removeAll { $0.id == pageID }; dirty = true; selectPage(pages[0].id) }
    func toggleFile(_ name: String, enabled: Bool) {
        if page.kind == "intro" && enabled && !page.files.contains(name) && page.files.count >= 3 { status = "소개 페이지는 대표 소재 3개까지 선택합니다. 분류 시트에서 더 많은 소재를 보여 주세요."; return }
        edit({ p in
            if p.kind == "alpha" || p.kind == "closeup" { p.files = [name] }
            else if enabled { if !p.files.contains(name) { p.files.append(name) } }
            else { p.files.removeAll { $0 == name } }
        })
    }
    func save(onSaved: @escaping (StudioSettings) -> Void) {
        guard !saving else { return }; saving = true; error = nil; let deck = pages, folder = directory
        Task { do {
            let config = try await Task.detached(priority: .userInitiated) {
                try DetailEditorStore.save(directory: folder, pages: deck) { p, text in Task { @MainActor in self.progress = p; self.status = text } }
            }.value
            settings = config; pages = config.detailPages!; dirty = false; rebuild(); onSaved(config)
        } catch { self.error = error.localizedDescription }; saving = false }
    }
    func layerName(_ id: String) -> String {
        if id == DetailScene.heading { return "제목 / 부제" }; if id == DetailScene.copy { return "설명 문구" }; if id == DetailScene.zoomImage { return "확대 영역" }
        if id.hasPrefix("__alpha_") { return ["__alpha_0__": "흰 배경", "__alpha_1__": "체커 배경", "__alpha_2__": "어두운 배경"][id] ?? id }
        return URL(fileURLWithPath: id).deletingPathExtension().lastPathComponent
    }
}

struct DetailEditorView: View {
    @ObservedObject var session: DetailEditorSession
    var onSaved: (StudioSettings) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClose = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) { Text("상세 페이지 편집").font(.title2.bold()); Text("소개 · 소재 분류 · 확대 · 배경 확인 · 자유 배치").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("닫기") { if session.dirty { confirmClose = true } else { dismiss() } }
            }.padding(18).disabled(session.saving)
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 9) {
                    HStack { Text("페이지 순서").font(.headline); Spacer(); Menu { ForEach(DetailPage.kinds, id: \.0) { kind in Button(kind.1) { session.add(kind.0) } } } label: { Image(systemName: "plus") }.menuStyle(.borderlessButton).frame(width: 25) }
                    ScrollView { VStack(spacing: 8) { ForEach(Array(session.pages.enumerated()), id: \.element.id) { i, page in
                        Button { session.selectPage(page.id) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("\(i + 1). \(page.kindLabel)").font(.system(size: 11, weight: .semibold))
                                Text(page.title).font(.system(size: 10)).lineLimit(2)
                                Text(page.enabled ? "내보내기 켜짐" : "내보내기 꺼짐").font(.system(size: 9)).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(10).background(page.id == session.pageID ? Color.accentColor.opacity(0.15) : .white, in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain)
                    } } }
                    HStack { Button("↑") { session.movePage(-1) }; Button("↓") { session.movePage(1) }; Button("복제") { session.duplicate() } }.font(.caption)
                    Button("페이지 삭제", role: .destructive) { session.remove() }.font(.caption).disabled(session.pages.count <= 1)
                }.padding(12).frame(width: 180).background(Color(white: 0.96))
                Divider()
                GeometryReader { proxy in
                    let ratio: CGFloat = session.settings.landscape ? 4.0 / 3 : 1
                    let w = max(1, min(proxy.size.width - 28, (proxy.size.height - 28) * ratio))
                    CoverCanvas(scene: session.scene, placements: $session.placements, selected: $session.selected, onEdit: { session.layoutChanged() })
                        .frame(width: w, height: w / ratio).shadow(radius: 5).frame(maxWidth: .infinity, maxHeight: .infinity)
                }.background(Color(white: 0.9))
                Divider()
                DetailInspector(session: session).frame(width: 275)
            }.disabled(session.saving)
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 5) { Text(session.status).font(.caption); if session.saving { ProgressView(value: session.progress) } else { Text("PNG·페이지 순서·배치 저장 · 이전 상세 파일 자동 보관").font(.system(size: 10)).foregroundStyle(.secondary) } }.frame(maxWidth: .infinity, alignment: .leading)
                Button(session.saving ? "저장 중…" : "상세 페이지 저장") { session.save(onSaved: onSaved) }.buttonStyle(.borderedProminent).disabled(session.saving)
            }.padding(16)
        }.frame(width: 1080, height: 730)
        .interactiveDismissDisabled(session.dirty || session.saving)
        .alert("변경 내용을 저장하지 않고 닫을까요?", isPresented: $confirmClose) { Button("계속 편집", role: .cancel) {}; Button("변경 취소 후 닫기", role: .destructive) { dismiss() } }
        .alert("상세 편집 오류", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) { Button("확인") { session.error = nil } } message: { Text(session.error ?? "") }
    }
}

struct DetailInspector: View {
    @ObservedObject var session: DetailEditorSession
    @State private var tab = 0
    func value<T>(_ path: WritableKeyPath<DetailPage, T>) -> Binding<T> { Binding(get: { session.page[keyPath: path] }, set: { new in session.edit { $0[keyPath: path] = new } }) }
    private var fontChoices: [DesignChoice] {
        let d = session.page.design
        let id = d.fontFile.isEmpty ? "system:" + d.fontName : "font:" + d.fontFile + "|" + d.fontName
        if session.fonts.contains(where: { $0.id == id }) { return session.fonts }
        if !d.fontFile.isEmpty, let i = session.fonts.firstIndex(where: { $0.id.hasSuffix("|" + d.fontName) }) {
            var choices = session.fonts; choices[i] = DesignChoice(id: id, label: choices[i].label); return choices
        }
        return session.fonts + [DesignChoice(id: id, label: "저장된 폰트 · " + d.fontName)]
    }
    var body: some View {
        VStack(spacing: 10) {
            Picker("편집 항목", selection: $tab) { Text("페이지").tag(0); Text("소재").tag(1); Text("레이어").tag(2) }.pickerStyle(.segmented)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if tab == 0 { pageControls }
                    if tab == 1 { imageControls }
                    if tab == 2 { layerControls }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(12)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in session.refreshLibrary() }
    }
    var pageControls: some View {
        Group {
            Toggle("이 페이지 내보내기", isOn: value(\.enabled))
            Text("제목").font(.caption); TextField("제목", text: value(\.title))
            Text("부제").font(.caption); TextField("부제", text: value(\.subtitle))
            Text("설명 문구").font(.caption); TextEditor(text: value(\.body)).frame(height: 100).border(Color.gray.opacity(0.25))
            if session.page.kind == "gallery" || session.page.kind == "free" { Stepper("가로 \(session.page.columns)개", value: Binding(get: { session.page.columns }, set: { n in session.edit({ $0.columns = n }, reset: true) }), in: 2...6) }
            Picker("폰트", selection: Binding(get: { session.page.design.fontFile.isEmpty ? "system:" + session.page.design.fontName : "font:" + session.page.design.fontFile + "|" + session.page.design.fontName }, set: { choice in
                session.edit { p in if choice.hasPrefix("font:") { let parts = String(choice.dropFirst(5)).components(separatedBy: "|"); p.design.fontFile = parts[0]; p.design.fontName = parts.last! } else { p.design.fontFile = ""; p.design.fontName = String(choice.dropFirst(7)) } }
            })) { ForEach(fontChoices) { Text($0.label).tag($0.id) } }
            Picker("배경", selection: Binding(get: { session.page.design.backgroundImage.isEmpty ? session.page.design.backgroundStyle : "image:" + session.page.design.backgroundImage }, set: { choice in session.edit { p in p.design.backgroundImage = choice.hasPrefix("image:") ? String(choice.dropFirst(6)) : ""; if !choice.hasPrefix("image:") { p.design.backgroundStyle = choice } } })) {
                ForEach(session.backgrounds) { Text($0.label).tag($0.id) }; if !session.page.design.backgroundImage.isEmpty { Text("저장된 배경").tag("image:" + session.page.design.backgroundImage) }
            }
            Picker("색상", selection: value(\.palette)) { Text("로즈").tag("rose"); Text("세이지").tag("sage"); Text("블루").tag("blue") }
            HStack { Button("폰트 폴더") { NSWorkspace.shared.open(DesignLibrary.fonts) }; Button("배경 폴더") { NSWorkspace.shared.open(DesignLibrary.backgrounds) } }.font(.caption)
            Button("목록 새로고침") { session.refreshLibrary() }.font(.caption)
            Button("이 페이지 자동 배치") { session.edit({ _ in }, reset: true) }
        }.textFieldStyle(.roundedBorder)
    }
    var imageControls: some View {
        Group {
            Text(session.page.kind == "alpha" || session.page.kind == "closeup" ? "대표 소재 한 장을 선택하세요." : "이 페이지에 넣을 소재를 선택하세요.").font(.caption)
            if session.page.kind == "closeup" {
                Text(String(format: "확대 %.1f×", session.page.zoom)).font(.caption)
                Slider(value: value(\.zoom), in: 1.2...6).accessibilityLabel("확대 비율")
                Text("확대 중심 가로").font(.caption); Slider(value: value(\.focusX), in: 0...1).accessibilityLabel("확대 중심 가로")
                Text("확대 중심 세로").font(.caption); Slider(value: value(\.focusY), in: 0...1).accessibilityLabel("확대 중심 세로")
            }
            ForEach(session.urls, id: \.lastPathComponent) { url in
                Toggle(isOn: Binding(get: { session.page.files.contains(url.lastPathComponent) }, set: { session.toggleFile(url.lastPathComponent, enabled: $0) })) {
                    HStack { if let image = session.scene.images[url.lastPathComponent] { Image(nsImage: NSImage(cgImage: image, size: .zero)).resizable().scaledToFit().frame(width: 32, height: 32) }; Text(url.deletingPathExtension().lastPathComponent).font(.system(size: 10)).lineLimit(2) }
                }.toggleStyle(.checkbox)
            }
        }
    }
    var layerControls: some View {
        Group {
            Text("위에 있는 레이어가 맨 위에 표시됩니다.").font(.caption).foregroundStyle(.secondary)
            ForEach(Array(session.placements.reversed())) { p in
                HStack { Button { session.selected = p.id } label: { Text(session.layerName(p.id)).font(.system(size: 10)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.plain)
                    Button { session.selected = p.id; session.updateLayer { $0.visible.toggle() } } label: { Image(systemName: p.visible ? "eye" : "eye.slash") }.buttonStyle(.plain)
                }.padding(7).background(session.selected == p.id ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
            }
            if let p = session.placements.first(where: { $0.id == session.selected }) {
                Text("선택: " + session.layerName(p.id)).font(.caption)
                HStack { Button("위로 ▲") { session.moveLayer(1) }; Button("아래로 ▼") { session.moveLayer(-1) } }
                Text("크기").font(.caption); Slider(value: Binding(get: { p.scale }, set: { n in session.updateLayer { $0.scale = n } }), in: 0.03...1)
                Text("회전 \(Int(p.rotation))°").font(.caption); Slider(value: Binding(get: { p.rotation }, set: { n in session.updateLayer { $0.rotation = n } }), in: -180...180)
                Button("회전 초기화") { session.updateLayer { $0.rotation = 0 } }
            }
        }
    }
}
