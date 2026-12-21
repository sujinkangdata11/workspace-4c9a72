import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor final class StudioModel: ObservableObject {
    @Published var folder: URL?
    @Published var entries: [ImageEntry] = []
    @Published var settings = StudioSettings()
    @Published var backgroundModel: BackgroundModel = .classic
    @Published var removeBackground = true
    @Published var resizeTo3000 = true
    @Published var selectionIsFiles = false
    @Published var running = false
    @Published var progress = 0.0
    @Published var status = "폴더를 선택하고 제작을 시작하세요."
    @Published var logs: [String] = []
    @Published var selected: UUID?
    @Published var result: RunResult?
    @Published var preview: URL?
    @Published var error: String?
    @Published var tab = 0
    @Published var sourceRun: URL?
    var cancellation = Cancellation()

    func chooseFolder() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.allowsMultipleSelection = false; panel.prompt = "이 폴더 선택"; panel.message = "이미지가 들어 있는 폴더를 선택하세요. 결과는 폴더 안의 output에 저장됩니다."
        if panel.runModal() == .OK, let url = panel.url { loadFolder(url) }
    }
    func loadFolder(_ url: URL) {
        guard !running else { return }
        do {
            let list = try ImageEngine.scanTree(url).entries
            folder = url; entries = list; selected = list.first?.id; selectionIsFiles = false
            sourceRun = nil
            settings.coverLayout = nil
            settings.detailPages = nil
            settings.title = url.lastPathComponent.replacingOccurrences(of: "_", with: " ")
            result = nil; preview = nil; progress = 0; logs = []
            status = list.isEmpty ? "지원하는 이미지가 없습니다. PNG, JPG, WEBP, TIFF, HEIC, BMP를 넣어 주세요." : "\(list.count)개 이미지 준비 완료"
        } catch { self.error = error.localizedDescription }
    }
    func chooseImages() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false; panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = ImageEngine.extensions.sorted().compactMap { UTType(filenameExtension: $0) }
        panel.prompt = "이미지 선택"
        panel.message = "변환할 이미지를 한 장 또는 여러 장 선택하세요. 결과는 이미지가 있는 폴더의 output에 저장됩니다."
        if panel.runModal() == .OK { loadImages(panel.urls) }
    }
    func loadImages(_ urls: [URL]) {
        guard !running else { return }
        let files = Array(Set(urls.map(\.standardizedFileURL))).filter { ImageEngine.extensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard let first = files.first else { error = "지원하는 이미지 파일을 선택해 주세요."; return }
        let parent = first.deletingLastPathComponent().standardizedFileURL
        guard files.allSatisfy({ $0.deletingLastPathComponent().standardizedFileURL == parent }) else {
            error = "같은 폴더에 있는 이미지 파일을 선택해 주세요."; return
        }
        folder = parent; entries = files.map { ImageEntry(url: $0) }; selected = entries.first?.id
        selectionIsFiles = true; sourceRun = nil
        settings.coverLayout = nil; settings.detailPages = nil
        result = nil; preview = nil; progress = 0; logs = []
        status = "선택한 이미지 \(entries.count)개 준비 완료"
    }
    func chooseExisting() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.message = "기존 output 안에서 manifest.json과 01_clipart가 들어 있는 실행 결과 폴더를 선택하세요."
        panel.prompt = "이 결과 불러오기"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let (report, urls) = try SalesExporter.assets(from: url)
            sourceRun = url; folder = url.deletingLastPathComponent().deletingLastPathComponent()
            settings = report.settings; entries = urls.map { ImageEntry(url: $0) }; selected = entries.first?.id
            result = nil; preview = nil; progress = 0; logs = []
            status = "처리된 PNG \(urls.count)개 · 판매 자료만 다시 제작합니다."
        } catch { self.error = error.localizedDescription }
    }
    func move(_ delta: Int) {
        guard let selected, let index = entries.firstIndex(where: { $0.id == selected }) else { return }
        let target = index + delta
        guard entries.indices.contains(target) else { return }
        entries.swapAt(index, target)
    }
    func start() {
        guard let folder, !entries.isEmpty, !running else { return }
        running = true; result = nil; preview = nil; progress = 0; logs = []; tab = 1
        cancellation = Cancellation()
        let items = entries, token = cancellation, chosenModel = backgroundModel
        let removeBackground = self.removeBackground, resizeTo3000 = self.resizeTo3000
        let preserveDirectoryTree = !selectionIsFiles
        Task {
            do {
                let output = try await Task.detached(priority: .userInitiated) {
                    let handler: (Double, String, URL?) -> Void = { fraction, message, image in
                        Task { @MainActor in
                            self.progress = fraction; self.status = message
                            if self.logs.count > 400 { self.logs.removeFirst(100) }
                            self.logs.append(message)
                            if let image, FileManager.default.fileExists(atPath: image.path) { self.preview = image }
                        }
                    }
                    return try ImageEngine.runImageTree(folder: folder, entries: items, model: chosenModel, removeBackground: removeBackground, resizeTo3000: resizeTo3000, preserveDirectoryTree: preserveDirectoryTree, cancellation: token, progress: handler)
                }.value
                result = output
                if !output.warnings.isEmpty { error = output.warnings.joined(separator: "\n") }
                if output.succeeded == 0 && !output.cancelled { error = "처리된 이미지가 없습니다. 진행 기록에서 원인을 확인해 주세요. 진행 기록에서 파일별 오류를 확인해 주세요." }
            } catch { self.error = error.localizedDescription; status = "처리 중 오류가 발생했습니다. 저장된 파일은 output에서 확인할 수 있습니다." }
            running = false
        }
    }
    func reveal() {
        if let url = result?.directory ?? folder?.appendingPathComponent("output"), FileManager.default.fileExists(atPath: url.path) { NSWorkspace.shared.open(url) }
    }
}

private let studioGreen = Color(red: 0.17, green: 0.39, blue: 0.33)
private let studioInk = Color(red: 0.15, green: 0.19, blue: 0.18)
private let studioPaper = Color(red: 0.96, green: 0.96, blue: 0.94)

struct StudioView: View {
    @StateObject private var model = StudioModel()
    @State private var isTargeted = false
    @State private var showLogs = false
    @State private var detailEditor: DetailEditorSession?
    @State private var coverEditor: CoverEditorSession?
    @State private var previewRevision = UUID()
    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 252)
            VStack(spacing: 0) {
                header
                Divider()
                HStack(alignment: .top, spacing: 0) {
                    workspace.frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    settingsPanel.frame(width: 320)
                }
                Divider()
                footer
            }
        }
        .background(studioPaper)
        .foregroundStyle(studioInk)
        .tint(studioGreen)
        .frame(minWidth: 1100, minHeight: 740)
        .preferredColorScheme(.light)
        .alert("확인이 필요합니다", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) { Button("확인") { model.error = nil } } message: { Text(model.error ?? "") }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isTargeted) { providers in
            guard !model.running, let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { model.loadFolder(url) }
                    else { model.loadImages([url]) }
                }
            }
            return true
        }
        .overlay { if isTargeted { RoundedRectangle(cornerRadius: 16).stroke(studioGreen, lineWidth: 4).padding(5).allowsHitTesting(false) } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in model.cancellation.cancel() }
        .sheet(item: $coverEditor) { session in
            CoverEditorView(session: session) { config in
                model.settings = config
                model.preview = session.directory.appendingPathComponent("02_listing_images/01_thumbnail.png")
                previewRevision = UUID()
                model.status = "표지 배치 저장 완료"
            }
        }
        .sheet(item: $detailEditor) { session in
            DetailEditorView(session: session) { config in
                model.settings = config
                if let first = DetailDeck.filenames(config.detailPages ?? []).first { model.preview = session.directory.appendingPathComponent(first) }
                previewRevision = UUID(); model.status = "상세 페이지 저장 완료"
            }
        }
    }
    var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                Image(systemName: "square.stack.3d.up.fill").font(.system(size: 26)).foregroundStyle(studioGreen)
                VStack(alignment: .leading, spacing: 2) {
                    Text("CLIPART").font(.system(size: 17, weight: .bold, design: .rounded)).tracking(2)
                    Text("S T U D I O").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                }
            }.padding(.top, 32).padding(.bottom, 36)
            Text("YOUR WORKFLOW").font(.system(size: 10, weight: .semibold)).tracking(2).foregroundStyle(.secondary).padding(.bottom, 17)
            workflowRow("01", "폴더 & 이미지", "하위 폴더 포함 · 원본 유지", active: model.tab == 0) { model.tab = 0 }
            workflowRow("02", "제작 & 결과", "자동 처리 · 결과 확인", active: model.tab == 1) { model.tab = 1 }
            Spacer()
            VStack(alignment: .leading, spacing: 13) {
                Label("내 맥에서 처리", systemImage: "desktopcomputer").font(.system(size: 12, weight: .semibold))
                Text("이미지를 외부 서버로 업로드하지 않습니다.").font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(4)
                Divider()
                Text("OUTPUT").font(.system(size: 10, weight: .semibold)).tracking(1.5)
                Text("PNG 저장 · 원본 폴더 구조 유지\n선택한 이미지 옵션 적용").font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(6)
            }.padding(17).background(.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 15))
            Text("VERSION 2.1  /  MAC EDITION").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary).padding(.top, 22)
        }.padding(23).background(Color(red: 0.91, green: 0.93, blue: 0.89))
    }
    func workflowRow(_ number: String, _ title: String, _ subtitle: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Text(number).font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(active ? studioGreen : .secondary).padding(.top, 2)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(subtitle).font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding(14).background(active ? Color.white.opacity(0.9) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain).padding(.bottom, 8)
    }
    var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(model.tab == 0 ? "폴더 그대로, 투명 이미지로." : "이미지 변환 진행 상황").font(.system(size: 23, weight: .semibold))
                Text(model.tab == 0 ? "하위 폴더 이미지에 선택한 옵션을 적용합니다." : "폴더 구조를 유지하며 투명 PNG를 저장합니다.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Label(model.running ? "처리 중" : "로컬 작업", systemImage: model.running ? "circle.dotted.circle" : "checkmark.shield")
                .font(.system(size: 11, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 8).background(studioGreen.opacity(0.08), in: Capsule())
        }.padding(.horizontal, 28).padding(.vertical, 25)
    }
    var workspace: some View {
        VStack(alignment: .leading, spacing: 20) {
            if model.tab == 0 {
                folderCard
                Button("이미지 파일 선택", systemImage: "photo.badge.plus") { model.chooseImages() }
                    .disabled(model.running)
                if !model.entries.isEmpty { imageGrid }
                else { emptyState }
            } else { resultWorkspace }
        }.padding(26)
    }
    var folderCard: some View {
        Button { model.chooseFolder() } label: {
            HStack(spacing: 14) {
                Image(systemName: "folder.badge.plus").font(.system(size: 28)).foregroundStyle(studioGreen)
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.selectionIsFiles ? "이미지 \(model.entries.count)개 선택됨" : (model.folder?.lastPathComponent ?? "이미지 폴더를 선택하세요")).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(model.folder?.path ?? "클릭해서 선택하거나 여기에 폴더 또는 이미지 파일을 놓으세요").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 14))
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(.white, in: RoundedRectangle(cornerRadius: 17))
                .overlay(RoundedRectangle(cornerRadius: 17).stroke(studioGreen.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        }.buttonStyle(.plain).disabled(model.running)
    }
    var emptyState: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 65, weight: .ultraLight)).foregroundStyle(studioGreen.opacity(0.6))
            Text("폴더 또는 이미지 파일을 선택하세요").font(.system(size: 19, weight: .medium))
            Text("하위 폴더 포함 · 배경 제거와 크기 변환 선택\n폴더 구조와 파일 이름을 유지해 PNG로 저장합니다.")
                .font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(7).multilineTextAlignment(.center)
            HStack(spacing: 7) { ForEach(["PNG", "JPG", "WEBP", "HEIC"], id: \.self) { Text($0).font(.system(size: 9, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 5).background(.white, in: Capsule()) } }
            Spacer()
            Text("원본은 그대로 보존 · 결과는 선택한 폴더의 output에 저장").font(.system(size: 10)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
    var imageGrid: some View {
        VStack(spacing: 12) {
            HStack {
                Text("SOURCE IMAGES").font(.system(size: 10, weight: .semibold)).tracking(1.5)
                Text("\(model.entries.count)").font(.system(size: 10, weight: .bold)).padding(5).background(studioGreen.opacity(0.1), in: Capsule())
                Spacer()
            }.disabled(model.running)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
                    ForEach(Array(model.entries.enumerated()), id: \.element.id) { index, entry in
                        Button { model.selected = entry.id } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                FilePreview(url: entry.url).frame(height: 115).frame(maxWidth: .infinity).background(.white, in: RoundedRectangle(cornerRadius: 9))
                                HStack(spacing: 5) {
                                    Text(String(format: "%02d", index + 1)).foregroundStyle(studioGreen)
                                    Text(entry.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                }.font(.system(size: 10))
                            }.padding(9).background(.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(model.selected == entry.id ? studioGreen : Color.clear, lineWidth: 2))
                        }.buttonStyle(.plain)
                    }
                }.padding(2)
            }
            Text(model.selectionIsFiles ? "선택한 이미지만 변환합니다." : "모든 하위 폴더의 이미지를 처리합니다. 폴더 구조는 그대로 유지됩니다.").font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }
    var resultWorkspace: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("LIVE PREVIEW").font(.system(size: 10, weight: .semibold)).tracking(1.5)
                Spacer()
                if let result = model.result { Text("\(result.succeeded)개 성공 · \(result.failed)개 실패").font(.system(size: 11)).foregroundStyle(result.failed > 0 ? .orange : studioGreen) }
            }
            ZStack {
                Checkerboard()
                if let url = model.preview { FilePreview(url: url, maxSize: 1500).id(previewRevision).padding(24) }
                else {
                    VStack(spacing: 16) {
                        Image(systemName: model.running ? "sparkles" : "square.stack.3d.up").font(.system(size: 48, weight: .ultraLight)).foregroundStyle(studioGreen)
                        Text(model.running ? "첫 번째 이미지를 처리하고 있어요." : "완성된 이미지를 여기서 확인하세요.").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 16))
            if model.result != nil {
                HStack(spacing: 10) {
                    Spacer()
                    Button("결과 폴더 열기", systemImage: "folder") { model.reveal() }
                }.font(.system(size: 11))
            }
            DisclosureGroup("진행 기록", isExpanded: $showLogs) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) { ForEach(Array(model.logs.enumerated()), id: \.offset) { _, line in Text(line).font(.system(size: 10, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) } }.padding(8)
                }.frame(height: 125).background(.white, in: RoundedRectangle(cornerRadius: 8))
            }.font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
    var settingsPanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionLabel("01", "이미지 처리")
            Toggle("자동 배경 제거", isOn: $model.removeBackground).disabled(model.running)
            Text("기존 투명 배경은 보존합니다.").font(.system(size: 10)).foregroundStyle(.secondary)
            Text("배경 제거 모델").fontWeight(.semibold)
            Picker("배경 제거 모델", selection: $model.backgroundModel) {
                ForEach(BackgroundModel.allCases) { option in Text(option.label).tag(option) }
            }.labelsHidden().disabled(model.running || !model.removeBackground)
            Text("모델마다 결과와 처리 속도가 다릅니다. BRIA는 비상업적 개인 사용만 가능합니다.")
                .font(.system(size: 10)).foregroundStyle(.secondary).lineSpacing(4)
            Toggle("가로 3000px · 300dpi", isOn: $model.resizeTo3000).disabled(model.running)
            Text("크기 변환을 끄면 원본 픽셀 크기와 해상도를 유지합니다.")
                .font(.system(size: 10)).foregroundStyle(.secondary).lineSpacing(4)
            Divider()
            Text("원본 비율과 이미지 범위 유지\nPNG 형식으로 저장")
                .font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(5)
            Divider()
            sectionLabel("02", "저장 방식")
            Text("하위 폴더의 구조와 파일 이름을 유지합니다. 매번 새로운 결과 폴더가 만들어집니다.")
                .font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(5)
            Text("같은 폴더에 확장자만 다른 같은 이름이 있으면 중복되지 않도록 뒤에 원래 확장자를 붙입니다.")
                .font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(5)
            Spacer()
        }.font(.system(size: 12)).padding(23).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(.white.opacity(0.55))
    }
    func sectionLabel(_ index: String, _ text: String) -> some View {
        HStack(spacing: 9) { Text(index).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(studioGreen); Text(text).font(.system(size: 13, weight: .semibold)) }
    }
    private func previewChoices(directory: URL) -> [SalesPreviewChoice] {
        let folder = directory.appendingPathComponent("02_listing_images")
        let urls = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let labels = ["01_thumbnail.png": "대표 표지", "03_product_info.png": "상품 규격·라이선스", "04_mockup_stationery.png": "카드·태그 목업", "05_mockup_garland.png": "가랜드 목업", "06_uses.png": "활용처 안내", "07_download_guide.png": "다운로드 안내"]
        var detailLabels: [String: String] = [:]
        if let data = try? Data(contentsOf: directory.appendingPathComponent("manifest.json")), let report = try? JSONDecoder().decode(RunReport.self, from: data) {
            let pages = (report.settings.detailPages ?? []).filter(\.enabled)
            for (page, path) in zip(pages, DetailDeck.filenames(pages)) { detailLabels[URL(fileURLWithPath: path).lastPathComponent] = page.kindLabel + " · " + page.title }
        }
        return urls.map { url in
            let name = url.lastPathComponent
            let label = labels[name] ?? detailLabels[name] ?? (name.hasPrefix("08_detail_") ? "상세 페이지 · " + String(name.prefix(12)) : "전체 소재 목록 \(Int(url.deletingPathExtension().lastPathComponent.suffix(2)) ?? 1)")
            return SalesPreviewChoice(label: label, url: url)
        }
    }
    func fieldLabel(_ text: String) -> some View { Text(text).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary) }
    private func openDetailEditor() {
        guard let directory = model.result?.directory ?? model.sourceRun else { return }
        do { detailEditor = try DetailEditorSession(directory: directory) }
        catch { model.error = error.localizedDescription }
    }
    private func openCoverEditor() {
        guard let directory = model.result?.directory ?? model.sourceRun else { return }
        do { coverEditor = try CoverEditorSession(directory: directory) }
        catch { model.error = error.localizedDescription }
    }
    var footer: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 7) {
                Text(model.status).font(.system(size: 11)).lineLimit(2)
                if model.running || model.result != nil { ProgressView(value: model.progress).progressViewStyle(.linear).frame(maxWidth: 430) }
                else { Text("저장 위치: 선택한 폴더 / output / 실행 날짜 및 시간").font(.system(size: 10)).foregroundStyle(.secondary) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if model.running {
                Button("중단") { model.cancellation.cancel(); model.status = "현재 이미지 처리 후 중단합니다…" }.buttonStyle(.bordered)
            } else {
                Button { model.start() } label: { HStack(spacing: 12) { Text(model.result == nil ? "이미지 변환 시작" : "다시 변환하기"); Image(systemName: "arrow.right") }.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 18).padding(.vertical, 10) }
                    .buttonStyle(.borderedProminent).disabled(model.entries.isEmpty)
            }
        }.padding(.horizontal, 28).padding(.vertical, 20).background(.white.opacity(0.7))
    }
}

private struct SalesPreviewChoice: Identifiable {
    let label: String
    let url: URL
    var id: String { url.lastPathComponent }
}

struct FilePreview: View {
    let url: URL
    var maxSize: Int = 300
    @State private var image: NSImage?
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFit() }
            else { Image(systemName: "photo").foregroundStyle(.tertiary).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }.task(id: url) {
            let path = url, size = maxSize
            let cg = await Task.detached(priority: .utility) { ImageEngine.previewImage(path, maxSize: size) }.value
            if let cg { image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)) } else { image = nil }
        }
    }
}
struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 18
            for row in 0...Int(size.height / cell) { for col in 0...Int(size.width / cell) {
                let rect = CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                context.fill(Path(rect), with: .color((row + col) % 2 == 0 ? .white : Color(white: 0.94)))
            } }
        }
    }
}
