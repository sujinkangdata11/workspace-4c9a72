import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

extension Color {
    static let canvas = Color(red: 0.075, green: 0.083, blue: 0.079)
    static let panel = Color(red: 0.105, green: 0.116, blue: 0.109)
    static let raised = Color(red: 0.15, green: 0.164, blue: 0.151)
    static let ink = Color(red: 0.91, green: 0.92, blue: 0.87)
    static let muted = Color(red: 0.54, green: 0.58, blue: 0.53)
    static let lime = Color(red: 0.79, green: 0.94, blue: 0.51)
}

enum QueueFilter: String, CaseIterable {
    case pending = "검토 대기", skipped = "넘긴 이미지", held = "보류", all = "전체 이미지"
    var symbol: String {
        switch self { case .pending: return "square.stack"; case .skipped: return "arrow.right.circle"; case .held: return "pause.circle"; case .all: return "square.grid.2x2" }
    }
    func includes(_ item: Picture) -> Bool {
        switch self { case .pending: return item.status == .pending; case .skipped: return item.status == .skipped; case .held: return item.status == .held; case .all: return item.status != .elsewhere }
    }
}

final class AppModel: ObservableObject {
    let library = ReviewLibrary(stateDirectory: ProcessInfo.processInfo.environment["CURATE_STATE_DIRECTORY"].map { URL(fileURLWithPath: $0) })
    @Published var session: ReviewSession?
    @Published var filter: QueueFilter = .pending
    @Published var error: String?
    @Published var notice: String?
    @Published var preview: PreviewItem?
    @Published var zoom: CGFloat = 1
    @Published var viewerOffset: CGSize = .zero
    @Published var busy = false
    @Published var activeReferenceSlot = 0
    @Published var listMode = true
    @Published var selectionZoom: CGFloat = 1
    @Published var selectionOffset: CGSize = .zero
    @Published var drag: DragInfo?
    @Published var gridDropTarget: String?
    @Published var gridDropAfter = false
    @Published var multiSelectMode = false
    @Published var checkedIDs = Set<String>()
    @Published var collectionEditor: CollectionDraft?
    @Published var activePanel: WorkspacePanel = .review
    lazy var inputRouter = WorkspaceInputRouter(model: self)
    private var rangeAnchorID: String?
    private let io = DispatchQueue(label: "curate.file-operations", qos: .userInitiated)
    var queue: [Picture] { session?.items.filter(filter.includes) ?? [] }
    var current: Picture? { queue.first { $0.id == session?.currentID } ?? queue.first }
    var currentIndex: Int { current.flatMap { item in queue.firstIndex { $0.id == item.id } } ?? 0 }
    var overviewEnabled: Bool { session?.overviewEnabled ?? true }
    var selectionLargeEnabled: Bool { !multiSelectMode && (session?.selectionLargeViewEnabled ?? true) }
    var selectedCurrent: Picture? { session?.selected.first { $0.id == session?.selectionCurrentID } ?? session?.selected.first }
    var selectedIndex: Int { selectedCurrent.flatMap { item in session?.selected.firstIndex { $0.id == item.id } } ?? 0 }
    init() {
        run { try self.library.restoreLast() }
    }
    func sync() {
        let previousSelected = selectedCurrent?.id
        let changed = session?.activeCollectionID != library.session?.activeCollectionID || session?.source != library.session?.source
        session = library.session
        filter = session?.queueFilter.flatMap(QueueFilter.init(rawValue:)) ?? .pending
        listMode = session?.listViewEnabled ?? true
        checkedIDs.formIntersection(Set(session?.selected.map(\.id) ?? []))
        if changed { exitMultiSelect(); activeReferenceSlot = 0; zoom = 1; viewerOffset = .zero; endDrag(); activePanel = .review }
        if changed || previousSelected != selectedCurrent?.id { selectionZoom = 1; selectionOffset = .zero }
    }
    func run(message: String? = nil, completion: (() -> Void)? = nil, _ operation: @escaping () throws -> Void) {
        guard !busy else { return }
        busy = true
        io.async {
            do {
                try operation()
                DispatchQueue.main.async { self.sync(); self.busy = false; completion?(); if let message { self.flash(message) } }
            } catch {
                let description = error.localizedDescription
                DispatchQueue.main.async { self.sync(); self.busy = false; self.error = description }
            }
        }
    }
    func flash(_ text: String) {
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { if self.notice == text { self.notice = nil } }
    }
    func chooseSource() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "검토할 이미지 폴더 열기"; panel.prompt = "폴더 열기"
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url {
            filter = .pending; zoom = 1; viewerOffset = .zero
            run(message: "폴더를 열었어요. 이전 작업이 있으면 자동으로 이어집니다.") { try self.library.open(url.path) }
        }
    }
    func closeWorkspace() {
        guard session != nil, !busy else { return }
        run(message: "작업을 저장하고 닫았어요. 같은 폴더를 열면 이어서 할 수 있어요.") {
            try self.library.closeWorkspace()
        }
    }
    func chooseDestination() {
        guard session != nil, !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "선택한 이미지를 이동할 폴더"; panel.prompt = "선택 폴더 지정"
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.message = "1을 누른 이미지는 이 폴더로 이동합니다. ‘새로운 폴더’로 폴더를 만들 수도 있어요."
        if panel.runModal() == .OK, let url = panel.url {
            run(message: "선택 폴더를 지정했어요.") { try self.library.setDestination(url.path) }
        }
    }
    func addReferences() {
        guard session != nil, !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "고정할 기준 이미지 추가"; panel.prompt = "기준 이미지 추가"
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK {
            let urls = panel.urls
            run(message: "기준 이미지를 고정했어요.") { try self.library.addReferences(urls) }
        }
    }
    func chooseReference(slot: Int) {
        guard session != nil, !busy else { return }
        activeReferenceSlot = slot
        activatePanel(.references)
        let panel = NSOpenPanel()
        panel.title = "기준 이미지 \(slot + 1)"; panel.prompt = "고정하기"
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            run(message: "기준 이미지 \(slot + 1)을 고정했어요.") { try self.library.setReference(path: url.path, slot: slot) }
        }
    }
    func dropReference(_ url: URL, slot: Int) {
        activeReferenceSlot = slot
        run(message: "기준 이미지 \(slot + 1)을 바꿨어요.") { try self.library.setReference(path: url.path, slot: slot) }
    }
    func setFilter(_ value: QueueFilter) {
        guard !busy else { return }
        filter = value; zoom = 1; viewerOffset = .zero
        activatePanel(.review)
        let id = queue.first?.id
        let list = listMode
        run { try self.library.setView(filter: value.rawValue, list: list); try self.library.setCursor(id) }
    }
    func setListMode(_ list: Bool) {
        guard !busy else { return }
        listMode = list
        activatePanel(.review)
        let filter = self.filter.rawValue
        run { try self.library.setView(filter: filter, list: list) }
    }
    func toggleMultiSelect() {
        guard !busy else { return }
        activatePanel(.selection)
        if multiSelectMode { exitMultiSelect() }
        else { endDrag(); multiSelectMode = true; checkedIDs = []; rangeAnchorID = nil }
    }
    func exitMultiSelect() { multiSelectMode = false; checkedIDs = []; rangeAnchorID = nil }
    func toggleCheck(_ id: String, extend: Bool = false) {
        guard multiSelectMode, !busy else { return }
        let ids = session?.selected.map(\.id) ?? []
        if extend, let anchor = rangeAnchorID, let a = ids.firstIndex(of: anchor), let b = ids.firstIndex(of: id) {
            checkedIDs.formUnion(ids[min(a,b)...max(a,b)])
        } else {
            if checkedIDs.contains(id) { checkedIDs.remove(id) } else { checkedIDs.insert(id) }
            rangeAnchorID = id
        }
    }
    func selectAll() { if !busy { checkedIDs = Set(session?.selected.map(\.id) ?? []) } }
    func removeChecked() {
        guard !checkedIDs.isEmpty, !busy else { return }
        let ids = checkedIDs
        run(message: "\(ids.count)장을 원래 폴더로 돌려놓았어요. ⌘Z 한 번으로 복구할 수 있어요.", completion: { self.exitMultiSelect() }) {
            try self.library.removeSelected(ids: ids)
        }
    }
    func switchCollection(_ id: String) {
        guard !busy else { return }
        run(message: "컬렉션을 전환했어요.") { try self.library.switchCollection(id) }
    }
    func editCollection(new: Bool) {
        guard !busy, session != nil else { return }
        collectionEditor = CollectionDraft(isNew: new, name: new ? "" : (session?.activeCollection?.name ?? ""))
    }
    func submitCollection(_ draft: CollectionDraft) {
        guard !busy else { return }
        collectionEditor = nil
        run(message: draft.isNew ? "새 컬렉션을 만들었어요." : "컬렉션 이름을 변경했어요.") {
            if draft.isNew { try self.library.createCollection(name: draft.name, destination: draft.destination) }
            else { try self.library.renameCollection(draft.name) }
        }
    }
    func navigate(_ step: Int) {
        guard !busy, !queue.isEmpty else { return }
        let index = min(queue.count - 1, max(0, currentIndex + step))
        go(queue[index].id)
    }
    func go(_ id: String) {
        activatePanel(.review)
        zoom = 1; viewerOffset = .zero
        run { try self.library.setCursor(id) }
    }
    func review(_ status: ReviewStatus) {
        guard let current, !busy else { return }
        if status == .selected && session?.destination == nil { chooseDestination(); return }
        if current.status == status { navigate(1); return }
        let q = queue
        let next = currentIndex + 1 < q.count ? q[currentIndex + 1].id : (q.first { $0.id != current.id }?.id)
        zoom = 1; viewerOffset = .zero
        let message = status == .selected ? "선택 폴더로 이동했어요." : status == .held ? "‘Curate 보류’ 폴더로 이동했어요." : "넘긴 이미지에 모아뒀어요."
        run(message: message) { try self.library.review(id: current.id, status: status, nextID: next) }
    }
    func remove(_ item: Picture) {
        run(message: "선택을 해제하고 원래 위치로 돌려놓았어요.") {
            try self.library.review(id: item.id, status: .pending, nextID: self.library.session?.currentID)
        }
    }
    func undo() {
        guard !(session?.history.isEmpty ?? true), !busy else { return }
        zoom = 1; viewerOffset = .zero
        run(message: "마지막 작업을 취소했어요.") { try self.library.undo() }
    }
    func pin(_ item: Picture) {
        if session?.references.contains(where: { $0.itemID == item.id }) == true {
            flash("이미 고정된 기준 이미지예요."); return
        }
        let used = Set(session?.references.compactMap(\.slot) ?? [])
        let slot = (0..<3).first { !used.contains($0) } ?? activeReferenceSlot
        run(message: "기준 이미지 \(slot + 1)에 고정했어요.") { try self.library.pin(item: item, slot: slot) }
    }
    func grid(columns: Int, rows: Int) {
        run { try self.library.setGrid(columns: columns, rows: rows) }
    }
    func refresh() {
        run(message: "새 이미지를 확인했어요.") { _ = try self.library.rescan() }
    }
    func dragProvider(item: Picture, origin: DragInfo.Origin) -> NSItemProvider {
        if multiSelectMode && origin == .grid { return NSItemProvider() }
        beginDrag(path: item.path, itemID: item.id, origin: origin)
        return NSItemProvider(object: URL(fileURLWithPath: item.path) as NSURL)
    }
    func beginDrag(path: String, itemID: String?, origin: DragInfo.Origin) {
        drag = DragInfo(path: path, itemID: itemID, origin: origin)
    }
    func endDrag() { drag = nil; gridDropTarget = nil }
    func reorder(_ id: String, target: String, after: Bool) {
        endDrag()
        run(message: "그리드 순서를 바꿨어요. ⌘Z로 되돌릴 수 있어요.") { try self.library.reorder(id: id, before: target, afterTarget: after) }
    }
    func setOverview(_ enabled: Bool) {
        run { try self.library.setOverview(enabled) }
    }
    func setSelectionLarge(_ enabled: Bool) {
        guard !multiSelectMode else { return }
        activatePanel(.selection)
        run { try self.library.setSelectionView(large: enabled) }
    }
    func goSelected(_ id: String) { activatePanel(.selection); run { try self.library.setSelectionCursor(id) } }
    func showSelected(_ id: String) { activatePanel(.selection); run { try self.library.setSelectionView(large: true, currentID: id) } }
    func navigateSelected(_ step: Int) {
        guard !busy, let pictures = session?.selected, !pictures.isEmpty else { return }
        let index = min(pictures.count - 1, max(0, selectedIndex + step))
        goSelected(pictures[index].id)
    }
    func activatePanel(_ panel: WorkspacePanel) { if activePanel != panel { activePanel = panel } }
    func key(_ event: NSEvent) -> Bool {
        guard NSApp.modalWindow == nil, NSApp.keyWindow?.attachedSheet == nil, preview == nil else { return false }
        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isEditable { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            if event.keyCode == 6 || event.charactersIgnoringModifiers?.lowercased() == "z" { undo(); return true }
            if activePanel == .selection && (event.keyCode == 0 || event.charactersIgnoringModifiers?.lowercased() == "a") {
                if !multiSelectMode { toggleMultiSelect() }; selectAll(); return true
            }
            return false
        }
        if multiSelectMode && activePanel == .selection {
            if event.keyCode == 53 { exitMultiSelect() }
            if event.keyCode == 51 || event.keyCode == 117 { removeChecked() }
            return true
        }
        guard !flags.contains(.control), !flags.contains(.option) else { return false }
        switch event.keyCode {
        case 24, 69: inputRouter.zoomActive(by: 1.2); return true
        case 27, 78: inputRouter.zoomActive(by: 1 / 1.2); return true
        case 29, 82: inputRouter.resetActiveZoom(); return true
        case 124, 125:
            switch activePanel {
            case .references: activeReferenceSlot = min(2, activeReferenceSlot + 1)
            case .review: navigate(1)
            case .selection: navigateSelected(1)
            }
            return true
        case 123, 126:
            switch activePanel {
            case .references: activeReferenceSlot = max(0, activeReferenceSlot - 1)
            case .review: navigate(-1)
            case .selection: navigateSelected(-1)
            }
            return true
        case 49:
            if activePanel == .references {
                if let reference = session?.references.first(where: { $0.slot == activeReferenceSlot }), let path = session?.referencePath(reference) {
                    preview = PreviewItem(path: path, title: "기준 이미지")
                }
            } else if let item = activePanel == .selection ? selectedCurrent : current { preview = PreviewItem(path: item.path, title: item.name) }
            return true
        case 35:
            if !event.isARepeat, activePanel != .references, let item = activePanel == .selection ? selectedCurrent : current { pin(item) }
            return true
        case 18, 83, 19, 84, 20, 85:
            let number = event.keyCode == 18 || event.keyCode == 83 ? 0 : event.keyCode == 19 || event.keyCode == 84 ? 1 : 2
            if activePanel == .references { activeReferenceSlot = number }
            else if activePanel == .review && !event.isARepeat { review(number == 0 ? .selected : number == 1 ? .held : .skipped) }
            return true
        case 51, 117:
            if activePanel == .selection, let item = selectedCurrent { remove(item); return true }
            return false
        default: return false
        }
    }

}

struct PreviewItem: Identifiable { var id = UUID(); var path: String; var title: String }
struct CollectionDraft: Identifiable { var id = UUID(); var isNew: Bool; var name: String; var destination: String? }
struct DragInfo {
    enum Origin { case list, grid, reference }
    var path: String
    var itemID: String?
    var origin: Origin
}

final class Thumbnails: @unchecked Sendable {
    static let shared = Thumbnails()
    private let cache = NSCache<NSString, CGImage>()
    private let operations: OperationQueue = {
        let q = OperationQueue(); q.maxConcurrentOperationCount = 4; q.qualityOfService = .userInitiated; return q
    }()
    init() { cache.totalCostLimit = 220 * 1024 * 1024 }
    func cached(path: String) -> CGImage? {
        for size in [440, 360, 320, 160, 2400] {
            if let image = cache.object(forKey: "\(path)|\(size)" as NSString) { return image }
        }
        return nil
    }
    func image(path: String, size: Int) async -> CGImage? {
        let key = "\(path)|\(size)"
        if let image = cache.object(forKey: key as NSString) { return image }
        return await withCheckedContinuation { continuation in
            operations.addOperation {
                let url = URL(fileURLWithPath: path)
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: size,
                        kCGImageSourceShouldCacheImmediately: true
                      ] as CFDictionary) else { continuation.resume(returning: nil); return }
                self.cache.setObject(cg, forKey: key as NSString, cost: cg.width * cg.height * 4)
                continuation.resume(returning: cg)
            }
        }
    }
}

struct Photo: View {
    let path: String
    var size = 360
    @State private var image: NSImage?
    @State private var failed = false
    var body: some View {
        ZStack {
            if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFit() }
            else if failed {
                VStack(spacing: 7) { Image(systemName: "photo.badge.exclamationmark"); if size > 500 { Text("이미지를 읽을 수 없어요").font(.caption) } }.foregroundStyle(Color.muted)
            } else if let cached = Thumbnails.shared.cached(path: path) {
                Image(decorative: cached, scale: 1).resizable().scaledToFit()
            } else { ProgressView().controlSize(.small).tint(Color.muted) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(path)|\(size)") {
            image = nil; failed = false
            let loaded = await Thumbnails.shared.image(path: path, size: size)
            guard !Task.isCancelled else { return }
            image = loaded.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }; failed = loaded == nil
        }
        .accessibilityLabel(URL(fileURLWithPath: path).lastPathComponent)
    }
}

struct ActionButton: View {
    let title: String
    let symbol: String
    var key: String? = nil
    var accent = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 12, weight: .semibold))
                if let key { Text(key).font(.system(size: 10, weight: .medium, design: .monospaced)).padding(.horizontal, 5).padding(.vertical, 3).background((accent ? Color.black : Color.white).opacity(0.09)).clipShape(RoundedRectangle(cornerRadius: 4)) }
            }
            .foregroundStyle(accent ? Color.canvas : Color.ink)
            .padding(.horizontal, 13).frame(height: 37)
            .background(accent ? Color.lime : Color.raised)
            .clipShape(RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain)
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    var action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(Color.muted).help(help).accessibilityLabel(help)
    }
}

struct MainView: View {
    @StateObject var model = AppModel()
    @State private var monitor: Any?
    @State private var dragMonitor: Any?
    @State private var externalDragMonitor: Any?
    @State private var focusMonitor: Any?
    var body: some View {
        VStack(spacing: 0) {
            header
            if model.session == nil { welcome }
            else {
                HSplitView {
                    referenceRail.frame(minWidth: 190, idealWidth: 230, maxWidth: 300)
                        .modifier(WorkspaceFocusFrame(panel: .references, model: model))
                    VStack(spacing: 0) {
                        queueToolbar
                        if model.listMode { imageList }
                        else { viewer; filmstrip }
                        reviewActions
                    }.frame(minWidth: 410, idealWidth: 610, maxWidth: .infinity)
                        .modifier(WorkspaceFocusFrame(panel: .review, model: model))
                    selectionGrid.frame(minWidth: 380, idealWidth: 530, maxWidth: .infinity)
                        .modifier(WorkspaceFocusFrame(panel: .selection, model: model))
                }
                footer
            }
        }
        .background(Color.canvas).foregroundStyle(Color.ink)
        .focusedSceneObject(model)
        .frame(minWidth: 1100, minHeight: 740)
        .preferredColorScheme(.dark)
        .overlay(alignment: .bottom) {
            if let notice = model.notice {
                HStack(spacing: 8) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.lime); Text(notice).font(.system(size: 12)) }
                    .padding(.horizontal, 18).padding(.vertical, 12).background(Color.raised).clipShape(Capsule()).shadow(radius: 15).padding(.bottom, 42).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) { if model.busy { ProgressView().controlSize(.small).padding(20) } }
        .alert("작업을 완료하지 못했어요", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("확인", role: .cancel) { model.error = nil }
        } message: { Text(model.error ?? "") }
        .sheet(item: $model.preview) { item in
            VStack(spacing: 0) {
                HStack { Text(item.title).font(.system(size: 12)).lineLimit(1); Spacer(); Button("닫기  Esc") { model.preview = nil }.keyboardShortcut(.cancelAction) }.padding(16)
                Photo(path: item.path, size: 2800).padding(16)
            }.frame(minWidth: 820, minHeight: 640).background(Color.canvas).preferredColorScheme(.dark)
        }
        .sheet(item: $model.collectionEditor) { draft in CollectionEditorView(model: model, draft: draft) }
        .onAppear {
            focusMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .scrollWheel, .magnify]) { event in
                if event.type == .leftMouseDown { model.inputRouter.activate(at: event); return event }
                return model.inputRouter.routeWheel(event) ? nil : event
            }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in model.key(event) ? nil : event }
            dragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp, .keyDown]) { event in
                if event.type == .leftMouseUp || event.keyCode == 53 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { if model.drag != nil { model.endDrag() } }
                }
                return event
            }
            externalDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { if model.drag != nil { model.endDrag() } }
            }
        }
        .onDisappear {
            for value in [monitor, dragMonitor, externalDragMonitor, focusMonitor] { if let value { NSEvent.removeMonitor(value) } }
        }
    }
    private var header: some View {
        HStack(spacing: 14) {
            HStack(spacing: 7) {
                Image(systemName: "square.grid.2x2.fill").font(.system(size: 19)).foregroundStyle(Color.lime)
                Text("curate").font(.system(size: 23, weight: .semibold, design: .rounded)).tracking(-1)
            }.padding(.trailing, 19)
            VStack(alignment: .leading, spacing: 4) {
                if let session = model.session {
                    Menu {
                        ForEach(session.collections ?? []) { collection in
                            Button {
                                model.switchCollection(collection.id)
                            } label: {
                                if collection.id == session.activeCollectionID { Label("\(collection.name) · \(collection.selectedCount)장", systemImage: "checkmark") }
                                else { Text("\(collection.name) · \(collection.selectedCount)장") }
                            }
                        }
                        Divider()
                        Button("새 컬렉션…") { model.editCollection(new: true) }
                        Button("현재 컬렉션 이름 변경…") { model.editCollection(new: false) }
                    } label: {
                        HStack(spacing: 7) { Text(session.activeCollection?.name ?? "기본 컬렉션").lineLimit(1); Image(systemName: "chevron.down").font(.system(size: 10)) }.font(.system(size: 15, weight: .semibold))
                    }.menuStyle(.borderlessButton).fixedSize().disabled(model.busy).help("컬렉션 전환 · 새 컬렉션 만들기")
                    Text(model.drag != nil ? "드래그 중 · 기준 칸에 놓기 / 그리드에서 순서 바꾸기" : "원본: \(URL(fileURLWithPath: session.source).lastPathComponent) · 선택: \(session.destination.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "미지정")")
                        .font(.system(size: 10)).foregroundStyle(model.drag == nil ? Color.muted : Color.lime).lineLimit(1).help(session.source + "\n" + (session.destination ?? ""))
                } else {
                    Text("나만의 일러스트 컬렉션").font(.system(size: 15, weight: .semibold))
                    Text("흩어진 이미지에서 하나의 스타일을 찾아보세요.").font(.system(size: 10)).foregroundStyle(Color.muted)
                }
            }
            Spacer()
            if model.session != nil {
                ActionButton(title: "처음 시작하기", symbol: "house") { model.closeWorkspace() }
                    .disabled(model.busy).help("현재 작업을 저장하고 닫은 뒤 시작 화면으로 돌아갑니다")
                IconButton(symbol: "arrow.clockwise", help: "새 이미지 불러오기 · 하위 폴더 포함") { model.refresh() }
                ActionButton(title: model.session?.destination == nil ? "선택 폴더 지정" : "선택 폴더 변경", symbol: "folder", accent: model.session?.destination == nil) { model.chooseDestination() }
            }
            ActionButton(title: "폴더 열기", symbol: "folder.badge.plus") { model.chooseSource() }
        }.padding(.horizontal, 23).frame(height: 80).background(Color.canvas)
    }
    private var referenceRail: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "pin.fill").foregroundStyle(Color.lime).font(.system(size: 10))
                Text("기준 이미지").font(.system(size: 12, weight: .semibold))
                ActivePanelBadge(panel: .references, model: model)
                Spacer()
                Text("3 SLOTS").font(.system(size: 8, weight: .medium, design: .monospaced)).foregroundStyle(Color.muted)
            }.frame(height: 28)
            ForEach(0..<3) { slot in ReferenceSlot(slot: slot, model: model).frame(maxHeight: .infinity) }
            Text("이미지를 끌어 놓아 교체 · 손잡이로 자리 이동\n확대 후 이미지 드래그로 위치 조절").font(.system(size: 9)).foregroundStyle(Color.muted).lineSpacing(4).padding(.top, 3)
        }.padding(.horizontal, 13).padding(.top, 12).padding(.bottom, 13).background(Color.panel)
    }
    private var queueToolbar: some View {
        VStack(spacing: 11) {
            HStack {
                Text("이미지 선택 리스트").font(.system(size: 12, weight: .semibold))
                ActivePanelBadge(panel: .review, model: model)
                Text("\(model.queue.count)").font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.muted)
                Spacer()
                Button { model.setListMode(false) } label: { Image(systemName: "rectangle").frame(width: 25, height: 24).foregroundStyle(model.listMode ? Color.muted : Color.lime) }.buttonStyle(.plain).help("크게 보며 검토")
                Button { model.setListMode(true) } label: { Image(systemName: "square.grid.2x2").frame(width: 25, height: 24).foregroundStyle(model.listMode ? Color.lime : Color.muted) }.buttonStyle(.plain).help("이미지 목록 보기")
            }
            HStack(spacing: 5) {
                ForEach(QueueFilter.allCases, id: \.self) { filter in
                    Button { model.setFilter(filter) } label: {
                        Text(filter == .all ? "전체" : filter == .skipped ? "넘김" : filter.rawValue)
                            .font(.system(size: 10, weight: .medium)).padding(.horizontal, 11).padding(.vertical, 6)
                            .foregroundStyle(model.filter == filter ? Color.lime : Color.muted)
                            .background(model.filter == filter ? Color.raised : Color.clear).clipShape(Capsule())
                    }.buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }.padding(.horizontal, 19).padding(.top, 16).padding(.bottom, 8)
    }
    private var imageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 9)], spacing: 9) {
                    ForEach(model.queue) { item in
                        VStack(spacing: 5) {
                            Photo(path: item.path, size: 440).frame(height: 140).background(Color.panel).clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(model.current?.id == item.id ? Color.lime : Color.clear, lineWidth: 2))
                            Text(item.name).font(.system(size: 9)).lineLimit(1).truncationMode(.middle).foregroundStyle(model.current?.id == item.id ? Color.lime : Color.muted)
                        }.padding(3).contentShape(Rectangle()).onTapGesture { model.go(item.id) }
                            .onTapGesture(count: 2) { model.preview = PreviewItem(path: item.path, title: item.name) }
                            .opacity(model.drag?.itemID == item.id ? 0.4 : 1)
                            .onDrag { model.dragProvider(item: item, origin: .list) } preview: { ImageDragPreview(path: item.path, title: "기준 칸에 놓아 고정") }
                            .contextMenu {
                                Button("기준 이미지로 고정") { model.pin(item) }
                                Button("크게 보기") { model.preview = PreviewItem(path: item.path, title: item.name) }
                            }.id(item.id)
                    }
                }.padding(17)
            }.onChange(of: model.session?.currentID) { id in if let id { proxy.scrollTo(id, anchor: .center) } }
                .onAppear { if let id = model.current?.id { DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) } } }
        }
    }
    private var welcome: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 25).fill(Color.raised.opacity(0.5)).frame(width: 190, height: 152).rotationEffect(.degrees(-8))
                VStack(spacing: 7) {
                    ForEach(0..<3) { row in HStack(spacing: 7) {
                        ForEach(0..<3) { col in RoundedRectangle(cornerRadius: 6).fill(row == 1 && col == 1 ? Color.lime : Color.muted.opacity(0.25)).frame(width: 41, height: 31) }
                    } }
                }.padding(18).background(Color.panel).clipShape(RoundedRectangle(cornerRadius: 15)).rotationEffect(.degrees(5))
            }.padding(.bottom, 42)
            Text("좋은 그림들을,\n하나의 스타일로.").font(.system(size: 32, weight: .semibold)).tracking(-1).multilineTextAlignment(.center).lineSpacing(5)
            Text("폴더를 열고 기준 이미지를 고정하세요.\n1을 누르면 선택 폴더로 이동하고, 그리드에 모입니다.").font(.system(size: 12)).foregroundStyle(Color.muted).multilineTextAlignment(.center).lineSpacing(7).padding(.top, 20).padding(.bottom, 27)
            ActionButton(title: "이미지 폴더 열기", symbol: "folder.badge.plus", accent: true) { model.chooseSource() }
            Text("JPG · PNG · WebP · HEIC · TIFF 외 / 하위 폴더 포함").font(.system(size: 9)).foregroundStyle(Color.muted).padding(.top, 17)
            Spacer()
            HStack(spacing: 28) { Label("기준 이미지 고정", systemImage: "pin"); Label("원하는 크기의 그리드", systemImage: "square.grid.3x3"); Label("자동 저장 · 이어하기", systemImage: "checkmark.circle") }.font(.system(size: 10)).foregroundStyle(Color.muted).padding(.bottom, 32)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var viewer: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.filter.rawValue).font(.system(size: 10)).foregroundStyle(Color.muted)
                Spacer()
                if model.current != nil { Text("\(model.currentIndex + 1) / \(model.queue.count)").font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.muted) }
                IconButton(symbol: "minus.magnifyingglass", help: "축소") { model.zoom = max(1, model.zoom - 0.5) }
                Button { model.zoom = 1; model.viewerOffset = .zero } label: { Text(model.zoom == 1 ? "FIT" : "\(Int(model.zoom * 100))%").font(.system(size: 9, design: .monospaced)).frame(width: 30) }.buttonStyle(.plain).foregroundStyle(Color.muted)
                IconButton(symbol: "plus.magnifyingglass", help: "확대 · 이미지 위에서 휠로도 확대할 수 있어요") { model.zoom = min(16, model.zoom + 0.5) }
            }.padding(.horizontal, 20).frame(height: 38)
            GeometryReader { geometry in
                if let current = model.current {
                    InteractivePhoto(path: current.path, zoom: $model.zoom, offset: $model.viewerOffset,
                        onActivate: { model.activatePanel(.review) }, onOpen: { model.preview = PreviewItem(path: current.path, title: current.name) },
                        accessibilityPrefix: "검토 이미지", draggingURL: URL(fileURLWithPath: current.path),
                        onDragStart: { model.beginDrag(path: current.path, itemID: current.id, origin: .list) }, onDragEnd: { model.endDrag() },
                        inputRouter: model.inputRouter, inputPanel: .review)
                        .overlay(alignment: .bottomTrailing) {
                            Button { model.zoom = 1; model.viewerOffset = .zero } label: {
                                Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.ink)
                                    .frame(width: 30, height: 30).background(Color.canvas.opacity(0.88)).clipShape(Circle())
                                    .overlay(Circle().stroke(Color.white.opacity(0.15), lineWidth: 1))
                            }.buttonStyle(.plain).help("검토 이미지를 원래 크기와 위치로 되돌리기").padding(8)
                        }.padding(.horizontal, 20).padding(.bottom, 12)
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: model.session?.items.isEmpty == true ? "photo.on.rectangle.angled" : "checkmark.circle").font(.system(size: 32, weight: .ultraLight)).foregroundStyle(Color.lime)
                        Text(model.session?.items.isEmpty == true ? "이 폴더에는 이미지가 없어요" : "이 목록의 검토를 마쳤어요").font(.system(size: 15, weight: .medium))
                        Text("다른 목록을 열거나, 새 이미지를 불러오세요.").font(.system(size: 10)).foregroundStyle(Color.muted)
                        Button("새 이미지 불러오기") { model.refresh() }.buttonStyle(.bordered)
                    }.frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            HStack(spacing: 8) {
                Text(model.current?.name ?? "").font(.system(size: 10)).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted).help(model.current?.path ?? "")
                Spacer()
                if let current = model.current {
                    Image(systemName: "hand.draw").font(.system(size: 12)).foregroundStyle(Color.muted)
                        .help("왼쪽 기준 칸으로 드래그해서 고정")
                        .onDrag { model.dragProvider(item: current, origin: .list) } preview: { ImageDragPreview(path: current.path, title: "기준 칸에 놓아 고정") }
                    IconButton(symbol: "pin", help: "현재 이미지를 기준으로 고정 · P") { model.pin(current) }
                    IconButton(symbol: "arrow.up.left.and.arrow.down.right", help: "크게 보기 · Space") { model.preview = PreviewItem(path: current.path, title: current.name) }
                }
            }.padding(.horizontal, 20).frame(height: 29)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.canvas)
    }
    private var filmstrip: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                IconButton(symbol: "chevron.left", help: "이전 이미지 · ←") { model.navigate(-1) }
                ScrollingFilmstrip(items: model.queue, currentID: model.current?.id, model: model).frame(height: 56)
                    .help("휠·트랙패드로 썸네일 좌우 탐색 · 클릭해서 큰 이미지 선택")
                IconButton(symbol: "chevron.right", help: "다음 이미지 · →") { model.navigate(1) }
            }
            Text("썸네일 위에서 스크롤해 탐색 · 이미지 클릭으로 선택").font(.system(size: 9)).foregroundStyle(Color.muted)
        }.padding(.horizontal, 12).padding(.vertical, 9)
    }
    private var reviewActions: some View {
        HStack(spacing: 9) {
            ActionButton(title: "선택", symbol: "checkmark", key: "1", accent: true) { model.review(.selected) }
            ActionButton(title: "보류", symbol: "pause", key: "2") { model.review(.held) }
            ActionButton(title: "넘기기", symbol: "arrow.right", key: "3") { model.review(.skipped) }
        }.frame(maxWidth: .infinity).padding(.top, 8).padding(.bottom, 20).disabled(model.current == nil || model.busy)
    }
    private var selectionGrid: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Text("선택한 이미지").font(.system(size: 12, weight: .semibold))
                    ActivePanelBadge(panel: .selection, model: model)
                    Text("\(model.session?.selected.count ?? 0)").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Color.lime)
                    Spacer(minLength: 0)
                    Button { model.toggleMultiSelect() } label: {
                        Label(model.multiSelectMode ? "선택 모드 닫기" : "여러 장 선택", systemImage: model.multiSelectMode ? "xmark" : "checkmark.circle")
                            .font(.system(size: 10, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 6)
                            .foregroundStyle(model.multiSelectMode ? Color.canvas : Color.ink).background(model.multiSelectMode ? Color.lime : Color.raised).clipShape(Capsule())
                    }.buttonStyle(.plain).disabled(model.busy || (!model.multiSelectMode && (model.session?.selected.isEmpty ?? true)))
                }
                HStack {
                    Text("보기 옵션").font(.system(size: 10)).foregroundStyle(Color.muted)
                    Spacer()
                    Picker("선택 이미지 보기", selection: Binding(get: { model.selectionLargeEnabled }, set: { model.setSelectionLarge($0) })) {
                        Text("그리드").tag(false)
                        Text("크게 보기").tag(true)
                    }.pickerStyle(.segmented).frame(width: 180).labelsHidden().disabled(model.multiSelectMode || model.busy)
                        .help("그리드 또는 큰 이미지와 썸네일 보기 · 여러 장 선택 중에는 그리드로 표시")
                }
                if !model.selectionLargeEnabled {
                    HStack(spacing: 8) {
                        Toggle("모아보기", isOn: Binding(get: { model.overviewEnabled }, set: { model.setOverview($0) }))
                            .toggleStyle(.switch).controlSize(.mini).font(.system(size: 9)).tint(Color.lime).fixedSize()
                            .help("켜기: 전체 한 화면 · 끄기: 세로 스크롤")
                        Spacer()
                        gridPicker(isColumns: true)
                        Text("×").font(.system(size: 11)).foregroundStyle(Color.muted)
                        gridPicker(isColumns: false)
                    }
                }
            }.padding(.horizontal, 16).padding(.vertical, 15)
            if model.selectionLargeEnabled { selectedLargeViewer }
            else {
                selectedGridContent
                HStack(spacing: 7) {
                    if model.multiSelectMode { Text("클릭으로 체크 · Shift 범위 · ⌘A 전체 선택").foregroundStyle(Color.muted) }
                    else if model.drag?.origin == .grid { Text("밝은 선 위치에 놓아 순서 변경").foregroundStyle(Color.lime) }
                    else {
                        Text(model.overviewEnabled ? "모아보기 ON · 전체 맞춤" : "모아보기 OFF · 세로 스크롤").foregroundStyle(Color.muted)
                        Spacer()
                        Text("클릭: 크게 보기 · 드래그: 이동").foregroundStyle(Color.muted)
                    }
                }.font(.system(size: 9)).padding(.horizontal, 17).frame(height: 38)
            }
            if model.multiSelectMode { bulkActionBar }
        }.background(Color.panel)
    }
    private var selectedGridContent: some View {
            GeometryReader { geometry in
                let selected = model.session?.selected ?? []
                let baseColumns = model.session?.columns ?? 5
                let baseRows = model.session?.rows ?? 5
                let gap: CGFloat = 7
                let fittedColumns = max(baseColumns, Int(ceil(sqrt(Double(selected.count) * Double(baseColumns) / Double(baseRows)))))
                let fittedRows = max(baseRows, Int(ceil(Double(selected.count) / Double(fittedColumns))))
                let columns = model.overviewEnabled ? fittedColumns : baseColumns
                let rows = model.overviewEnabled ? fittedRows : baseRows
                let width = max(3, (geometry.size.width - CGFloat(columns - 1) * gap) / CGFloat(columns))
                let height = model.overviewEnabled ? max(3, (geometry.size.height - CGFloat(rows - 1) * gap) / CGFloat(rows)) : max(85, (geometry.size.height - CGFloat(rows - 1) * gap) / CGFloat(rows))
                let thumbSize = min(440, max(64, Int(max(width, height) * 2)))
                ZStack {
                    if model.overviewEnabled {
                        VStack(spacing: gap) {
                            ForEach(0..<rows, id: \.self) { row in
                                HStack(spacing: gap) {
                                    ForEach(0..<columns, id: \.self) { col in
                                        let index = row * columns + col
                                        if index < selected.count {
                                            GridTile(item: selected[index], tileWidth: width, thumbnailSize: thumbSize, model: model).frame(width: width, height: height)
                                        } else {
                                            RoundedRectangle(cornerRadius: 5).fill(Color.canvas.opacity(0.55))
                                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(0.035), lineWidth: 1))
                                                .frame(width: width, height: height)
                                                .onDrop(of: [UTType.fileURL.identifier], delegate: GridDropDelegate(targetID: selected.last?.id, tileWidth: width, append: true, model: model))
                                        }
                                    }
                                }
                            }
                        }
                    } else {
                        ScrollView(.vertical) {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns), spacing: gap) {
                                ForEach(selected) { item in
                                    GridTile(item: item, tileWidth: width, thumbnailSize: thumbSize, model: model).frame(height: height)
                                }
                            }.padding(2)
                            Color.clear.frame(height: model.drag?.origin == .grid ? 44 : 10)
                                .overlay { if model.drag?.origin == .grid { Text("여기에 놓아 마지막으로 이동").font(.system(size: 10)).foregroundStyle(Color.lime) } }
                                .onDrop(of: [UTType.fileURL.identifier], delegate: GridDropDelegate(targetID: selected.last?.id, tileWidth: width, append: true, model: model))
                        }
                    }
                }
            }.padding(.horizontal, 16)
    }
    private var selectedLargeViewer: some View {
        VStack(spacing: 0) {
            if let item = model.selectedCurrent {
                HStack {
                    Text("\(model.selectedIndex + 1) / \(model.session?.selected.count ?? 0)").font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.muted)
                    Spacer()
                    Text("휠 확대·축소").font(.system(size: 9)).foregroundStyle(Color.muted)
                    Text(model.selectionZoom == 1 ? "FIT" : "\(Int(model.selectionZoom * 100))%").font(.system(size: 9, design: .monospaced)).foregroundStyle(Color.lime).frame(width: 48)
                }.padding(.horizontal, 17).frame(height: 29)
                InteractivePhoto(path: item.path, zoom: $model.selectionZoom, offset: $model.selectionOffset,
                    onActivate: { model.activatePanel(.selection) }, onOpen: { model.preview = PreviewItem(path: item.path, title: item.name) },
                    accessibilityPrefix: "선택한 이미지", draggingURL: URL(fileURLWithPath: item.path),
                    onDragStart: { model.beginDrag(path: item.path, itemID: item.id, origin: .grid) }, onDragEnd: { model.endDrag() },
                    inputRouter: model.inputRouter, inputPanel: .selection)
                    .overlay(alignment: .bottomTrailing) {
                        Button { model.selectionZoom = 1; model.selectionOffset = .zero } label: {
                            Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.ink)
                                .frame(width: 30, height: 30).background(Color.canvas.opacity(0.88)).clipShape(Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.15), lineWidth: 1))
                        }.buttonStyle(.plain).help("선택한 이미지를 원래 크기와 위치로 되돌리기").padding(8)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, 16)
                HStack(spacing: 5) {
                    Text(item.name).font(.system(size: 10)).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted).help(item.path)
                    Spacer(minLength: 0)
                    IconButton(symbol: "pin", help: "선택한 이미지를 기준으로 고정") { model.pin(item) }
                    IconButton(symbol: "xmark", help: "이 이미지를 선택에서 빼기 · ⌘Z로 복구") { model.remove(item) }
                    IconButton(symbol: "arrow.up.left.and.arrow.down.right", help: "선택 이미지 더 크게 보기") { model.preview = PreviewItem(path: item.path, title: item.name) }
                }.padding(.horizontal, 16).frame(height: 34)
                HStack(spacing: 6) {
                    IconButton(symbol: "chevron.left", help: "이전 선택 이미지") { model.navigateSelected(-1) }
                    ScrollingFilmstrip(items: model.session?.selected ?? [], currentID: item.id, model: model,
                        onSelect: { model.goSelected($0) }, dragOrigin: .grid, accessibilityLabel: "선택한 이미지 썸네일 · 휠로 좌우 스크롤", focusPanel: .selection)
                        .frame(height: 56)
                    IconButton(symbol: "chevron.right", help: "다음 선택 이미지") { model.navigateSelected(1) }
                }.padding(.horizontal, 10).padding(.vertical, 8)
                Text("아래 썸네일로 선택한 이미지 탐색").font(.system(size: 9)).foregroundStyle(Color.muted).padding(.bottom, 14)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 30, weight: .ultraLight)).foregroundStyle(Color.muted)
                    Text("선택한 이미지를 크게 보여드려요").font(.system(size: 13, weight: .medium))
                    Text("가운데에서 1을 누르면 여기에 모입니다.").font(.system(size: 10)).foregroundStyle(Color.muted)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.background(Color.canvas.opacity(0.3))
    }
    private var bulkActionBar: some View {
        HStack(spacing: 10) {
            Text("\(model.checkedIDs.count)장 선택됨").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.lime)
            Button(model.checkedIDs.count == model.session?.selected.count ? "모두 해제" : "전체 선택") {
                if model.checkedIDs.count == model.session?.selected.count { model.checkedIDs = [] } else { model.selectAll() }
            }.font(.system(size: 10)).buttonStyle(.plain).foregroundStyle(Color.muted)
            Spacer(minLength: 0)
            Button { model.removeChecked() } label: {
                Text("선택에서 빼기").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.canvas).padding(.horizontal, 12).padding(.vertical, 10).background(Color.lime).clipShape(RoundedRectangle(cornerRadius: 7))
            }.buttonStyle(.plain).disabled(model.checkedIDs.isEmpty || model.busy)
            Button("취소") { model.exitMultiSelect() }.font(.system(size: 10)).buttonStyle(.plain).foregroundStyle(Color.muted)
        }.padding(.horizontal, 16).padding(.vertical, 12).background(Color.raised.opacity(0.65))
    }
    private func gridPicker(isColumns: Bool) -> some View {
        let value = isColumns ? (model.session?.columns ?? 5) : (model.session?.rows ?? 5)
        return Menu {
            ForEach(1...10, id: \.self) { number in
                Button("\(number)\(isColumns ? "열" : "행")") {
                    model.grid(columns: isColumns ? number : (model.session?.columns ?? 5), rows: isColumns ? (model.session?.rows ?? 5) : number)
                }
            }
        } label: { HStack(spacing: 5) { Text("\(value)"); Image(systemName: "chevron.down").font(.system(size: 7)) }.font(.system(size: 11, design: .monospaced)).padding(.horizontal, 9).padding(.vertical, 7).background(Color.raised).clipShape(RoundedRectangle(cornerRadius: 5)) }
            .menuStyle(.borderlessButton).fixedSize().help(isColumns ? "그리드 열 수" : "그리드 행 수")
    }
    private var footer: some View {
        HStack(spacing: 10) {
            Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(Color.lime)
            Text(model.busy ? "저장 중…" : "자동 저장됨").font(.system(size: 9)).foregroundStyle(Color.muted)
            Spacer()
            Text("\(model.activePanel.title) 활성 · ← → 탐색 · +/- 확대 · 0 맞춤").font(.system(size: 9)).foregroundStyle(Color.lime)
            Spacer()
            Button { model.undo() } label: { Label("실행 취소  ⌘Z", systemImage: "arrow.uturn.backward").font(.system(size: 9)).foregroundStyle(Color.muted) }.buttonStyle(.plain).disabled(model.session?.history.isEmpty ?? true)
        }.padding(.horizontal, 20).frame(height: 33).background(Color.canvas)
    }
}

struct GridTile: View {
    let item: Picture
    let tileWidth: CGFloat
    var thumbnailSize = 360
    @ObservedObject var model: AppModel
    @State private var hovering = false
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.canvas
            Photo(path: item.path, size: thumbnailSize)
            if hovering && !model.multiSelectMode {
                HStack(spacing: 0) {
                    Button { model.pin(item) } label: { Image(systemName: "pin").frame(maxWidth: .infinity, minHeight: 25) }.help("기준 이미지로 고정")
                    Button { model.remove(item) } label: { Image(systemName: "xmark").frame(maxWidth: .infinity, minHeight: 25) }.help("선택 해제 · 원래 위치로 이동")
                }.buttonStyle(.plain).font(.system(size: 9)).background(Color.black.opacity(0.8))
            }
        }.clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(alignment: .topLeading) {
                if model.multiSelectMode {
                    Image(systemName: model.checkedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18, weight: .semibold)).foregroundStyle(model.checkedIDs.contains(item.id) ? Color.lime : Color.ink)
                        .padding(5).background(Color.canvas.opacity(0.8)).clipShape(Circle()).padding(4)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(model.multiSelectMode && model.checkedIDs.contains(item.id) ? Color.lime : Color.clear, lineWidth: 2))
            .opacity(model.drag?.itemID == item.id ? 0.35 : 1)
            .overlay(alignment: model.gridDropAfter ? .trailing : .leading) {
                if model.gridDropTarget == item.id {
                    Capsule().fill(Color.lime).frame(width: 4).shadow(color: Color.lime.opacity(0.5), radius: 6).padding(.vertical, 2)
                }
            }
            .onHover {
                hovering = $0
            }
            .onTapGesture {
                if model.multiSelectMode { model.toggleCheck(item.id, extend: NSEvent.modifierFlags.contains(.shift)) }
                else { model.showSelected(item.id) }
            }
            .modifier(GridDragInteraction(item: item, tileWidth: tileWidth, model: model))
            .contextMenu {
                Button("기준 이미지로 고정") { model.pin(item) }
                Button("선택 해제 · 원래 위치로 이동") { model.remove(item) }
                Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) }
            }.help(item.name).accessibilityElement(children: .ignore).accessibilityLabel(item.name)
            .accessibilityAddTraits(.isButton).accessibilityValue(model.multiSelectMode ? (model.checkedIDs.contains(item.id) ? "체크됨" : "체크 안 됨") : "")
            .accessibilityAction {
                if model.multiSelectMode { model.toggleCheck(item.id) }
                else { model.showSelected(item.id) }
            }
    }
}

struct GridDragInteraction: ViewModifier {
    let item: Picture
    let tileWidth: CGFloat
    @ObservedObject var model: AppModel
    @ViewBuilder func body(content: Content) -> some View {
        if model.multiSelectMode { content }
        else {
            content.onDrag { model.dragProvider(item: item, origin: .grid) } preview: { ImageDragPreview(path: item.path, title: "드래그해서 순서 변경 / 기준 고정") }
                .onDrop(of: [UTType.fileURL.identifier], delegate: GridDropDelegate(targetID: item.id, tileWidth: tileWidth, model: model))
        }
    }
}

struct CollectionEditorView: View {
    @ObservedObject var model: AppModel
    @State var draft: CollectionDraft
    @FocusState private var nameFocused: Bool
    var suggestedPath: String { model.library.suggestedDestination(name: draft.name) ?? "" }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(draft.isNew ? "새 컬렉션" : "컬렉션 이름 변경").font(.system(size: 20, weight: .semibold))
            Text(draft.isNew ? "기준 3장 · 선택 목록 · 저장 폴더 · 진행 위치를 함께 기억해요." : "저장된 이미지와 작업 기록은 그대로 유지됩니다.").font(.system(size: 11)).foregroundStyle(Color.muted)
            VStack(alignment: .leading, spacing: 8) {
                Text("컬렉션 이름").font(.system(size: 11, weight: .medium))
                TextField("예: 크리스마스 파스텔", text: $draft.name).textFieldStyle(.roundedBorder).focused($nameFocused)
            }
            if draft.isNew {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("선택 이미지 저장 폴더").font(.system(size: 11, weight: .medium))
                        Spacer()
                        Button("폴더 변경…") { chooseFolder() }.font(.system(size: 10))
                    }
                    Text(draft.destination ?? suggestedPath).font(.system(size: 10)).foregroundStyle(Color.muted).lineLimit(3).textSelection(.enabled)
                    Text("폴더가 없으면 만들어요. 다른 컬렉션에서 선택·보류한 이미지는 해당 컬렉션에 유지됩니다.").font(.system(size: 10)).foregroundStyle(Color.muted).lineSpacing(4)
                }.padding(13).frame(maxWidth: .infinity, alignment: .leading).background(Color.panel).clipShape(RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                Spacer()
                Button("취소") { model.collectionEditor = nil }.keyboardShortcut(.cancelAction)
                Button(draft.isNew ? "컬렉션 만들기" : "이름 저장") { model.submitCollection(draft) }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).tint(Color.lime).foregroundStyle(Color.canvas)
                    .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy)
            }
        }.padding(26).frame(width: 510).background(Color.canvas).foregroundStyle(Color.ink).preferredColorScheme(.dark)
            .onAppear { nameFocused = true }
    }
    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "이 컬렉션의 선택 이미지 저장 폴더"
        panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.canCreateDirectories = true
        panel.prompt = "저장 폴더 지정"
        if panel.runModal() == .OK { draft.destination = panel.url?.path }
    }
}

struct ReferenceSlot: View {
    let slot: Int
    @ObservedObject var model: AppModel
    @State private var targeted = false
    @State private var zoom: CGFloat = 1
    @State private var detailOffset: CGSize = .zero
    var reference: Reference? { model.session?.references.first { $0.slot == slot } }
    var path: String? { reference.flatMap { model.session?.referencePath($0) } }
    var active: Bool { model.activeReferenceSlot == slot }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal").font(.system(size: 11)).frame(width: 19, height: 25)
                    .foregroundStyle(Color.muted).help("이 손잡이를 다른 기준 칸으로 드래그하면 자리가 바뀝니다")
                    .onDrag {
                        guard let path else { return NSItemProvider() }
                        model.beginDrag(path: path, itemID: reference?.itemID, origin: .reference)
                        return NSItemProvider(object: URL(fileURLWithPath: path) as NSURL)
                    } preview: { if let path { ImageDragPreview(path: path, title: "다른 기준 칸에 놓아 자리 교환") } }
                Text(String(format: "%02d", slot + 1)).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(active ? Color.lime : Color.muted)
                Spacer(minLength: 0)
                if path != nil {
                    Button { zoom = max(1, zoom - 0.5) } label: { Image(systemName: "minus.magnifyingglass").frame(width: 19, height: 25) }.buttonStyle(.plain).help("기준 이미지 축소")
                    Button { zoom = 1; detailOffset = .zero } label: { Text(zoom == 1 ? "FIT" : "\(Int(zoom * 100))%").font(.system(size: 8, design: .monospaced)).frame(width: 29, height: 25) }.buttonStyle(.plain).help("기준 이미지 맞춤 보기")
                    Button { zoom = min(16, zoom + 0.5) } label: { Image(systemName: "plus.magnifyingglass").frame(width: 19, height: 25) }.buttonStyle(.plain).help("기준 이미지 확대")
                }
                Button { model.chooseReference(slot: slot) } label: { Image(systemName: "folder").frame(width: 19, height: 25) }.buttonStyle(.plain).help("기준 이미지 \(slot + 1) 선택 / 교체")
                if let reference {
                    Button { model.run { try model.library.unpin(reference.id) } } label: { Image(systemName: "xmark").frame(width: 19, height: 25) }.buttonStyle(.plain).help("기준 이미지 \(slot + 1) 고정 해제")
                }
            }.font(.system(size: 10)).foregroundStyle(Color.muted).padding(.horizontal, 7).frame(height: 31)
            if let path {
                InteractivePhoto(path: path, zoom: $zoom, offset: $detailOffset,
                    onActivate: { model.activeReferenceSlot = slot; model.activatePanel(.references) },
                    onOpen: { model.preview = PreviewItem(path: path, title: "기준 이미지 \(slot + 1)") },
                    inputRouter: model.inputRouter, inputPanel: .references, referenceSlot: slot)
                    .overlay(alignment: .bottomTrailing) {
                        Button { zoom = 1; detailOffset = .zero } label: {
                            Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.ink)
                                .frame(width: 30, height: 30).background(Color.canvas.opacity(0.88)).clipShape(Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.15), lineWidth: 1))
                        }.buttonStyle(.plain).help("기준 이미지 \(slot + 1) 원래 크기와 위치로 되돌리기").padding(8)
                    }.padding(.horizontal, 6).padding(.bottom, 7)
            } else {
                Button { model.activeReferenceSlot = slot; model.chooseReference(slot: slot) } label: {
                    VStack(spacing: 9) {
                        Image(systemName: "photo.badge.plus").font(.system(size: 23, weight: .ultraLight))
                        Text("기준 이미지 \(slot + 1)").font(.system(size: 11))
                        Text("이미지를 끌어 놓거나 클릭").font(.system(size: 9)).foregroundStyle(Color.muted)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(Color.muted)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.canvas)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(targeted ? Color.lime : model.drag != nil ? Color.lime.opacity(0.5) : active ? Color.lime.opacity(0.45) : Color.white.opacity(0.08), style: StrokeStyle(lineWidth: targeted ? 3 : 1, dash: model.drag != nil && !targeted ? [6, 4] : [])))
            .overlay {
                if targeted {
                    ZStack {
                        Color.lime.opacity(0.12)
                        Label("놓아서 기준 \(slot + 1)에 고정", systemImage: "pin.fill").font(.system(size: 11, weight: .semibold)).padding(12).background(Color.lime).foregroundStyle(Color.canvas).clipShape(Capsule())
                    }.clipShape(RoundedRectangle(cornerRadius: 9)).allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle()).onTapGesture { model.activeReferenceSlot = slot }
            .onDrop(of: [UTType.fileURL.identifier], isTargeted: $targeted) { providers in
                guard let provider = providers.first else { return false }
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                    else if let value = item as? URL { url = value }
                    else if let value = item as? String { url = URL(string: value) }
                    else { url = nil }
                    DispatchQueue.main.async {
                        model.endDrag()
                        if let url, url.isFileURL { model.dropReference(url, slot: slot) }
                    }
                }
                return true
            }
            .contextMenu {
                if let item = model.current { Button("현재 이미지를 이 칸에 고정") { model.dropReference(URL(fileURLWithPath: item.path), slot: slot) } }
                Button("기준 이미지 선택 / 교체") { model.chooseReference(slot: slot) }
                if let reference { Button("고정 해제") { model.run { try model.library.unpin(reference.id) } } }
            }
            .onChange(of: reference?.id) { _ in zoom = 1; detailOffset = .zero }
    }
}

struct InteractivePhoto: NSViewRepresentable {
    let path: String
    @Binding var zoom: CGFloat
    @Binding var offset: CGSize
    let onActivate: () -> Void
    let onOpen: () -> Void
    var accessibilityPrefix = "기준 이미지"
    var draggingURL: URL?
    var onDragStart: (() -> Void)?
    var onDragEnd: (() -> Void)?
    var inputRouter: WorkspaceInputRouter?
    var inputPanel: WorkspacePanel?
    var referenceSlot: Int?
    func makeNSView(context: Context) -> DetailCanvas {
        let view = DetailCanvas()
        updateNSView(view, context: context)
        return view
    }
    func updateNSView(_ view: DetailCanvas, context: Context) {
        view.onTransform = { scale, position in zoom = scale; offset = position }
        view.onActivate = onActivate; view.onOpen = onOpen
        view.accessibilityPrefix = accessibilityPrefix
        view.draggingURL = draggingURL; view.onDragStart = onDragStart; view.onDragEnd = onDragEnd
        if let inputPanel { inputRouter?.registerDetail(inputPanel, view: view, slot: referenceSlot) }
        view.transform = DetailTransform(scale: zoom, offset: offset)
        view.setAccessibilityValue("\(Int(zoom * 100))%")
        view.setPath(path)
        view.needsDisplay = true
    }
}

final class DetailCanvas: NSView, NSDraggingSource {
    var transform = DetailTransform()
    var onTransform: ((CGFloat, CGSize) -> Void)?
    var onActivate: (() -> Void)?
    var onOpen: (() -> Void)?
    var accessibilityPrefix = "기준 이미지"
    var draggingURL: URL?
    var onDragStart: (() -> Void)?
    var onDragEnd: (() -> Void)?
    private var image: NSImage?
    private var path = ""
    private var dragStart: CGPoint?
    private var offsetStart = CGSize.zero
    private var closedCursor = false
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    func setPath(_ value: String) {
        guard path != value else { return }
        path = value
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(accessibilityPrefix + " · " + URL(fileURLWithPath: value).lastPathComponent)
        setAccessibilityHelp("휠 또는 트랙패드로 확대·축소, 드래그로 위치 조절. 오른쪽 아래 새로고침 버튼으로 초기화.")
        image = Thumbnails.shared.cached(path: value).map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        Task { [weak self] in
            let cg = await Thumbnails.shared.image(path: value, size: 3200)
            guard let self, self.path == value else { return }
            self.image = cg.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
            self.needsDisplay = true
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(red: 0.075, green: 0.083, blue: 0.079, alpha: 1).setFill()
        bounds.fill()
        guard let image else { return }
        var t = transform
        t.constrain(viewport: bounds.size, image: image.size)
        let fit = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let size = CGSize(width: image.size.width * fit * t.scale, height: image.size.height * fit * t.scale)
        let rect = NSRect(x: (bounds.width - size.width) / 2 + t.offset.width, y: (bounds.height - size.height) / 2 + t.offset.height, width: size.width, height: size.height)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    }
    override func scrollWheel(with event: NSEvent) {
        guard image != nil else { return }
        onActivate?()
        let amount = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.012 : 0.10)
        let cursor = convert(event.locationInWindow, from: nil)
        zoom(to: transform.scale * exp(amount), at: bounds.contains(cursor) ? cursor : NSPoint(x: bounds.midX, y: bounds.midY))
    }
    override func magnify(with event: NSEvent) {
        onActivate?()
        let cursor = convert(event.locationInWindow, from: nil)
        zoom(to: transform.scale * (1 + event.magnification), at: bounds.contains(cursor) ? cursor : NSPoint(x: bounds.midX, y: bounds.midY))
    }
    func changeZoom(by factor: CGFloat) { zoom(to: transform.scale * factor, at: NSPoint(x: bounds.midX, y: bounds.midY)) }
    func resetToFit() { transform = DetailTransform(); changed() }
    private func zoom(to value: CGFloat, at point: CGPoint) {
        guard let image else { return }
        transform.zoom(to: value, anchor: point, viewport: bounds.size, image: image.size)
        changed()
    }
    override func mouseDown(with event: NSEvent) {
        onActivate?()
        window?.makeFirstResponder(self)
        if event.clickCount == 2 { onOpen?(); return }
        dragStart = convert(event.locationInWindow, from: nil)
        offsetStart = transform.offset
        if transform.scale > 1 { NSCursor.closedHand.push(); closedCursor = true }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let image, let dragStart else { return }
        let location = convert(event.locationInWindow, from: nil)
        if transform.scale == 1 {
            guard let draggingURL, hypot(location.x - dragStart.x, location.y - dragStart.y) > 4 else { return }
            self.dragStart = nil
            onDragStart?()
            let item = NSDraggingItem(pasteboardWriter: draggingURL as NSURL)
            item.setDraggingFrame(NSRect(x: location.x - 60, y: location.y - 60, width: 120, height: 120), contents: image)
            beginDraggingSession(with: [item], event: event, source: self)
            return
        }
        transform.offset = CGSize(width: offsetStart.width + location.x - dragStart.x, height: offsetStart.height + location.y - dragStart.y)
        transform.constrain(viewport: bounds.size, image: image.size)
        changed()
    }
    override func mouseUp(with event: NSEvent) {
        dragStart = nil
        if closedCursor { NSCursor.pop(); closedCursor = false }
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: transform.scale > 1 ? .openHand : .arrow) }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { onDragEnd?() }
    private func changed() {
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
        onTransform?(transform.scale, transform.offset)
        setAccessibilityValue("\(Int(transform.scale * 100))%")
    }
}

struct ImageDragPreview: View {
    let path: String
    let title: String
    var body: some View {
        VStack(spacing: 0) {
            if let cg = Thumbnails.shared.cached(path: path) {
                Image(decorative: cg, scale: 1).resizable().scaledToFit().frame(width: 140, height: 140).padding(8)
            } else { Image(systemName: "photo").font(.system(size: 45)).frame(width: 140, height: 140) }
            Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.canvas).padding(9).frame(maxWidth: .infinity).background(Color.lime)
        }.frame(width: 190).background(Color.canvas).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.lime, lineWidth: 2)).shadow(color: .black.opacity(0.6), radius: 18, y: 8)
    }
}

struct GridDropDelegate: DropDelegate {
    let targetID: String?
    let tileWidth: CGFloat
    var append = false
    let model: AppModel
    func validateDrop(info: DropInfo) -> Bool { model.drag?.origin == .grid && model.drag?.itemID != nil && targetID != nil }
    func dropEntered(info: DropInfo) { update(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? { update(info); return DropProposal(operation: .move) }
    func dropExited(info: DropInfo) { if model.gridDropTarget == targetID { model.gridDropTarget = nil } }
    func performDrop(info: DropInfo) -> Bool {
        guard let id = model.drag?.itemID, let targetID else { return false }
        model.reorder(id, target: targetID, after: append || info.location.x > tileWidth / 2)
        return true
    }
    private func update(_ info: DropInfo) {
        model.gridDropTarget = targetID
        model.gridDropAfter = append || info.location.x > tileWidth / 2
    }
}

#if !INPUT_ROUTING_TESTS
@main
#endif
struct CurateApp: App {
    var body: some Scene {
        WindowGroup("Curate") { MainView() }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 1380, height: 900)
            .commands { CommandGroup(replacing: .newItem) {}; CurateCommands() }
    }
}

struct CurateCommands: Commands {
    @FocusedObject private var model: AppModel?
    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("실행 취소") { model?.undo() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(model == nil || model?.busy == true || model?.session?.history.isEmpty != false || model?.collectionEditor != nil || model?.preview != nil)
        }
        CommandGroup(after: .undoRedo) {
            Button("그리드 전체 선택") { if model?.multiSelectMode != true { model?.toggleMultiSelect() }; model?.selectAll() }
                .keyboardShortcut("a", modifiers: .command)
                .disabled(model?.activePanel != .selection || model?.session?.selected.isEmpty != false || model?.busy == true || model?.collectionEditor != nil)
        }
    }
}
