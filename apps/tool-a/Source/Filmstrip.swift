import AppKit
import SwiftUI

struct ScrollingFilmstrip: NSViewRepresentable {
    let items: [Picture]
    let currentID: String?
    @ObservedObject var model: AppModel
    var onSelect: ((String) -> Void)?
    var dragOrigin: DragInfo.Origin = .list
    var accessibilityLabel = "이미지 탐색 썸네일 · 휠로 좌우 스크롤"
    var focusPanel: WorkspacePanel = .review

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }
    func makeNSView(context: Context) -> FilmstripScrollView {
        let scroll = FilmstripScrollView()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false; scroll.hasVerticalScroller = false
        scroll.horizontalScrollElasticity = .none; scroll.verticalScrollElasticity = .none
        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = NSSize(width: 53, height: 52)
        layout.minimumInteritemSpacing = 6; layout.minimumLineSpacing = 6
        layout.sectionInset = NSEdgeInsets(top: 2, left: 2, bottom: 2, right: 2)
        let collection = NSCollectionView(frame: NSRect(x: 0, y: 0, width: 200, height: 56))
        collection.collectionViewLayout = layout
        collection.backgroundColors = [.clear]
        collection.isSelectable = true; collection.allowsMultipleSelection = false
        collection.register(FilmstripCell.self, forItemWithIdentifier: FilmstripCell.identifier)
        collection.dataSource = context.coordinator; collection.delegate = context.coordinator
        collection.setDraggingSourceOperationMask(.copy, forLocal: true)
        collection.setDraggingSourceOperationMask(.copy, forLocal: false)
        collection.autoresizingMask = [.height]
        scroll.documentView = collection
        scroll.setAccessibilityLabel(accessibilityLabel)
        model.inputRouter.registerFilmstrip(focusPanel, view: scroll)
        return scroll
    }
    func updateNSView(_ scroll: FilmstripScrollView, context: Context) {
        guard let collection = scroll.documentView as? NSCollectionView else { return }
        let coordinator = context.coordinator
        coordinator.onSelect = onSelect; coordinator.dragOrigin = dragOrigin
        scroll.setAccessibilityLabel(accessibilityLabel)
        model.inputRouter.registerFilmstrip(focusPanel, view: scroll)
        let changed = coordinator.items != items
        let selectionChanged = coordinator.currentID != currentID
        coordinator.updating = true
        coordinator.items = items; coordinator.currentID = currentID
        collection.setFrameSize(NSSize(width: max(scroll.contentSize.width, CGFloat(items.count) * 59 + 4), height: 56))
        if changed { collection.reloadData() }
        if let index = items.firstIndex(where: { $0.id == currentID }) {
            if changed || selectionChanged {
                collection.selectionIndexPaths = [IndexPath(item: index, section: 0)]
                let expected = currentID
                DispatchQueue.main.async { [weak collection, weak coordinator] in
                    guard let collection, let coordinator, coordinator.currentID == expected,
                          let currentIndex = coordinator.items.firstIndex(where: { $0.id == expected }) else { return }
                    collection.layoutSubtreeIfNeeded()
                    collection.scrollToItems(at: [IndexPath(item: currentIndex, section: 0)], scrollPosition: .centeredHorizontally)
                }
            }
        } else { collection.selectionIndexPaths = [] }
        coordinator.updating = false
    }
    final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate {
        let model: AppModel
        var items: [Picture] = []
        var currentID: String?
        var updating = false
        var onSelect: ((String) -> Void)?
        var dragOrigin: DragInfo.Origin = .list
        init(model: AppModel) { self.model = model }
        func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { items.count }
        func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
            let cell = collectionView.makeItem(withIdentifier: FilmstripCell.identifier, for: indexPath) as! FilmstripCell
            let item = items[indexPath.item]
            cell.configure(item) { [weak self] in self?.choose(item.id) }
            return cell
        }
        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
            guard !updating, let index = indexPaths.first?.item, items.indices.contains(index), items[index].id != currentID else { return }
            choose(items[index].id)
        }
        private func choose(_ id: String) { if let onSelect { onSelect(id) } else { model.go(id) } }
        func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool { !model.busy }
        func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
            guard items.indices.contains(indexPath.item) else { return nil }
            return URL(fileURLWithPath: items[indexPath.item].path) as NSURL
        }
        func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forItemsAt indexPaths: Set<IndexPath>) {
            guard let index = indexPaths.first?.item, items.indices.contains(index) else { return }
            let item = items[index]
            model.beginDrag(path: item.path, itemID: item.id, origin: dragOrigin)
        }
        func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, dragOperation operation: NSDragOperation) { model.endDrag() }
    }
}

final class FilmstripScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        guard let documentView else { return }
        let next = FilmstripScrolling.offset(current: contentView.bounds.origin.x,
            deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY,
            precise: event.hasPreciseScrollingDeltas, contentWidth: documentView.bounds.width, viewportWidth: contentSize.width)
        contentView.scroll(to: NSPoint(x: next, y: 0))
        reflectScrolledClipView(contentView)
    }
}

final class FilmstripThumbnailView: NSView {
    var onPress: (() -> Void)?
    override func accessibilityPerformPress() -> Bool { onPress?(); return true }
}

final class FilmstripCell: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("CurateFilmstripCell")
    private var loadTask: Task<Void, Never>?
    private var itemID: String?
    override func loadView() {
        let root = FilmstripThumbnailView(frame: NSRect(x: 0, y: 0, width: 53, height: 52))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(red: 0.105, green: 0.116, blue: 0.109, alpha: 1).cgColor
        root.layer?.cornerRadius = 5; root.layer?.masksToBounds = true
        let photo = NSImageView(frame: root.bounds.insetBy(dx: 3, dy: 3))
        photo.imageScaling = .scaleProportionallyUpOrDown
        photo.autoresizingMask = [.width, .height]
        root.addSubview(photo); imageView = photo; view = root
        root.setAccessibilityElement(true); root.setAccessibilityRole(.button)
    }
    override var isSelected: Bool { didSet { updateSelection() } }
    override func prepareForReuse() { super.prepareForReuse(); loadTask?.cancel(); itemID = nil; imageView?.image = nil }
    func configure(_ item: Picture, onPress: @escaping () -> Void) {
        _ = view
        loadTask?.cancel(); itemID = item.id
        (view as? FilmstripThumbnailView)?.onPress = onPress
        view.toolTip = item.name
        view.setAccessibilityLabel(item.name)
        imageView?.image = Thumbnails.shared.cached(path: item.path).map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        updateSelection()
        loadTask = Task { [weak self] in
            let cg = await Thumbnails.shared.image(path: item.path, size: 160)
            guard let self, !Task.isCancelled, self.itemID == item.id else { return }
            self.imageView?.image = cg.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        }
    }
    private func updateSelection() {
        guard isViewLoaded else { return }
        view.layer?.borderWidth = isSelected ? 1.5 : 0
        view.layer?.borderColor = NSColor(red: 0.79, green: 0.94, blue: 0.51, alpha: 1).cgColor
        view.setAccessibilityValue(isSelected ? "현재 이미지" : "")
    }
}
