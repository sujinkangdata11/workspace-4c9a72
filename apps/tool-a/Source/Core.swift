import Foundation
import CryptoKit
import CoreGraphics

enum ReviewStatus: String, Codable { case pending, selected, held, skipped, elsewhere }

enum WorkspacePanel: String {
    case references, review, selection
    var title: String {
        switch self { case .references: return "기준 이미지"; case .review: return "이미지 선택 리스트"; case .selection: return "선택한 이미지" }
    }
}

enum FilmstripScrolling {
    static func offset(current: CGFloat, deltaX: CGFloat, deltaY: CGFloat, precise: Bool, contentWidth: CGFloat, viewportWidth: CGFloat) -> CGFloat {
        let delta = abs(deltaX) > abs(deltaY) ? deltaX : deltaY
        return min(max(0, contentWidth - viewportWidth), max(0, current - delta * (precise ? 1 : 24)))
    }
}

struct DetailTransform {
    var scale: CGFloat = 1
    var offset: CGSize = .zero
    mutating func zoom(to value: CGFloat, anchor: CGPoint, viewport: CGSize, image: CGSize) {
        let next = min(16, max(1, value))
        let ratio = next / scale
        let x = anchor.x - viewport.width / 2
        let y = anchor.y - viewport.height / 2
        offset = CGSize(width: x - (x - offset.width) * ratio, height: y - (y - offset.height) * ratio)
        scale = next
        constrain(viewport: viewport, image: image)
    }
    mutating func constrain(viewport: CGSize, image: CGSize) {
        guard image.width > 0, image.height > 0 else { offset = .zero; return }
        let fit = min(viewport.width / image.width, viewport.height / image.height)
        let limitX = max(0, (image.width * fit * scale - viewport.width) / 2)
        let limitY = max(0, (image.height * fit * scale - viewport.height) / 2)
        offset = CGSize(width: min(limitX, max(-limitX, offset.width)), height: min(limitY, max(-limitY, offset.height)))
    }
}

struct Picture: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var originalPath: String
    var path: String
    var status: ReviewStatus = .pending
    var name: String { URL(fileURLWithPath: path).lastPathComponent }
}

struct Reference: Codable, Identifiable {
    var id = UUID().uuidString
    var itemID: String?
    var path: String
    var slot: Int?
}

struct Edit: Codable {
    var itemID: String
    var from: String
    var to: String
    var before: ReviewStatus
    var after: ReviewStatus
    var cursorBefore: String?
    var cursorAfter: String?
    var orderBefore: [String]?
    var orderAfter: [String]?
    var children: [Edit]?
    var affectedIDs: Set<String> { Set((children ?? [self]).map(\.itemID)) }
}

struct PendingEdit: Codable {
    var edit: Edit
    var undo: Bool
    var rollingBack: Bool?
}

struct ReviewCollection: Codable, Identifiable {
    var id = UUID().uuidString
    var name: String
    var destination: String?
    var reviews: [String: ReviewStatus] = [:]
    var references: [Reference] = []
    var history: [Edit] = []
    var currentID: String?
    var selectedOrder: [String] = []
    var columns = 5
    var rows = 5
    var hoverPreviewEnabled: Bool?
    var overviewEnabled: Bool?
    var queueFilter: String?
    var listViewEnabled: Bool?
    var selectionLargeViewEnabled: Bool?
    var selectionCurrentID: String?
    var selectedCount: Int { reviews.values.filter { $0 == .selected }.count }
}

struct ReviewSession: Codable {
    var source: String
    var destination: String?
    var managedDestinations: [String] = []
    var items: [Picture] = []
    var references: [Reference] = []
    var history: [Edit] = []
    var currentID: String?
    var columns = 5
    var rows = 5
    var pendingEdit: PendingEdit?
    var selectedOrder: [String]?
    var hoverPreviewEnabled: Bool?
    var overviewEnabled: Bool?
    var collections: [ReviewCollection]?
    var activeCollectionID: String?
    var queueFilter: String?
    var listViewEnabled: Bool?
    var selectionLargeViewEnabled: Bool?
    var selectionCurrentID: String?
    var activeCollection: ReviewCollection? { collections?.first { $0.id == activeCollectionID } }
    var selected: [Picture] {
        let pictures = items.filter { $0.status == .selected }
        guard let selectedOrder else { return pictures }
        let lookup = Dictionary(pictures.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = selectedOrder.compactMap { lookup[$0] }
        let used = Set(selectedOrder)
        return ordered + pictures.filter { !used.contains($0.id) }
    }
    func referencePath(_ ref: Reference) -> String {
        ref.itemID.flatMap { id in items.first { $0.id == id }?.path } ?? ref.path
    }
}

enum CurateError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

final class ReviewLibrary {
    static let extensions: Set<String> = ["jpg", "jpeg", "png", "webp", "heic", "heif", "tif", "tiff", "gif", "bmp", "avif"]
    let stateDirectory: URL
    var session: ReviewSession?
    private let fm = FileManager.default
    init(stateDirectory: URL? = nil) {
        self.stateDirectory = stateDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Curate")
    }
    private func canonical(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
    }
    private func stateURL(_ source: String) -> URL {
        let key = SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
        return stateDirectory.appendingPathComponent(key + ".json")
    }
    func save() throws {
        stashCollection()
        guard let session else { return }
        try fm.createDirectory(at: stateDirectory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(session)
        try data.write(to: stateURL(session.source), options: .atomic)
    }
    private func stashCollection() {
        guard var s = session else { return }
        if s.collections == nil || s.collections!.isEmpty {
            let first = ReviewCollection(name: "기본 컬렉션")
            s.collections = [first]; s.activeCollectionID = first.id
        }
        guard let index = s.collections?.firstIndex(where: { $0.id == s.activeCollectionID }) else { return }
        var collection = s.collections![index]
        collection.destination = s.destination
        collection.reviews = Dictionary(s.items.filter { $0.status != .pending && $0.status != .elsewhere }.map { ($0.id, $0.status) }, uniquingKeysWith: { first, _ in first })
        collection.references = s.references; collection.history = s.history
        collection.currentID = s.currentID; collection.selectedOrder = s.selected.map(\.id)
        collection.columns = s.columns; collection.rows = s.rows
        collection.hoverPreviewEnabled = s.hoverPreviewEnabled; collection.overviewEnabled = s.overviewEnabled
        collection.queueFilter = s.queueFilter; collection.listViewEnabled = s.listViewEnabled
        collection.selectionLargeViewEnabled = s.selectionLargeViewEnabled; collection.selectionCurrentID = s.selectionCurrentID
        s.collections![index] = collection
        session = s
    }
    private func activate(_ id: String) throws {
        guard var s = session, let collection = s.collections?.first(where: { $0.id == id }) else { throw CurateError.message("컬렉션을 찾을 수 없어요.") }
        let claimed = Set((s.collections ?? []).filter { $0.id != id }.flatMap { $0.reviews.filter { $0.value == .selected || $0.value == .held }.map(\.key) })
        for index in s.items.indices {
            let itemID = s.items[index].id
            s.items[index].status = claimed.contains(itemID) ? .elsewhere : (collection.reviews[itemID] ?? .pending)
        }
        s.activeCollectionID = id; s.destination = collection.destination
        s.references = collection.references; s.history = collection.history
        s.currentID = collection.currentID; s.selectedOrder = collection.selectedOrder
        s.columns = collection.columns; s.rows = collection.rows
        s.hoverPreviewEnabled = collection.hoverPreviewEnabled; s.overviewEnabled = collection.overviewEnabled
        s.queueFilter = collection.queueFilter; s.listViewEnabled = collection.listViewEnabled
        s.selectionLargeViewEnabled = collection.selectionLargeViewEnabled; s.selectionCurrentID = collection.selectionCurrentID
        session = s
    }
    func switchCollection(_ id: String) throws {
        guard session?.pendingEdit == nil else { throw CurateError.message("진행 중인 파일 이동을 먼저 복구해 주세요.") }
        guard session?.activeCollectionID != id else { return }
        let previous = session
        do { stashCollection(); try activate(id); try rescan() }
        catch { session = previous; throw error }
    }
    private func checkedName(_ name: String, excluding id: String? = nil) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 80 else { throw CurateError.message("컬렉션 이름을 1~80자로 입력해 주세요.") }
        guard !(session?.collections ?? []).contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else { throw CurateError.message("같은 이름의 컬렉션이 있어요. 다른 이름을 입력해 주세요.") }
        return name
    }
    func suggestedDestination(name: String) -> String? {
        guard let source = session?.source else { return nil }
        let safe = name.components(separatedBy: CharacterSet(charactersIn: "/:\u{0}")).joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        return URL(fileURLWithPath: source).appendingPathComponent("Curate 선택").appendingPathComponent(safe.isEmpty || safe == "." || safe == ".." ? "새 컬렉션" : safe).path
    }
    func createCollection(name: String, destination: String? = nil) throws {
        guard let s = session, s.pendingEdit == nil else { throw CurateError.message("먼저 이미지 폴더를 열어 주세요.") }
        let name = try checkedName(name)
        guard let destination = destination ?? suggestedDestination(name: name) else { return }
        try validateDestination(destination, activeID: nil)
        let previous = session
        do {
            stashCollection()
            var collection = ReviewCollection(name: name)
            collection.columns = s.columns; collection.rows = s.rows
            collection.hoverPreviewEnabled = s.hoverPreviewEnabled; collection.overviewEnabled = s.overviewEnabled
            collection.queueFilter = "검토 대기"; collection.listViewEnabled = true
            collection.selectionLargeViewEnabled = s.selectionLargeViewEnabled
            session?.collections?.append(collection)
            try activate(collection.id)
            try fm.createDirectory(atPath: canonical(destination), withIntermediateDirectories: true)
            try setDestination(destination)
            let firstID = session?.items.first { $0.status == .pending }?.id
            session?.currentID = firstID
            try save()
        } catch { session = previous; try? save(); throw error }
    }
    func renameCollection(_ name: String) throws {
        guard let id = session?.activeCollectionID else { return }
        let name = try checkedName(name, excluding: id)
        guard let index = session?.collections?.firstIndex(where: { $0.id == id }) else { return }
        session?.collections?[index].name = name
        try save()
    }
    private func validateDestination(_ path: String, activeID: String?) throws {
        guard let s = session else { return }
        let path = canonical(path)
        guard path != s.source, !s.source.hasPrefix(path + "/") else { throw CurateError.message("선택 폴더는 원본 폴더 또는 원본의 상위 폴더와 다르게 지정해 주세요.") }
        for other in s.collections ?? [] where other.id != activeID {
            if let existing = other.destination, existing == path || path.hasPrefix(existing + "/") || existing.hasPrefix(path + "/") {
                throw CurateError.message("‘\(other.name)’의 저장 폴더와 겹쳐요. 다른 폴더를 지정해 주세요.")
            }
            let owned = Set(other.reviews.filter { $0.value == .selected || $0.value == .held }.map(\.key))
            if s.items.contains(where: { owned.contains($0.id) && $0.path.hasPrefix(path + "/") }) {
                throw CurateError.message("이 폴더에는 ‘\(other.name)’의 이미지가 있어요. 다른 폴더를 지정해 주세요.")
            }
        }
    }
    func open(_ source: String) throws {
        let source = canonical(source)
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: source, isDirectory: &isDir), isDir.boolValue else { throw CurateError.message("이미지가 있는 폴더를 선택해 주세요.") }
        let url = stateURL(source)
        let loaded: ReviewSession
        if fm.fileExists(atPath: url.path) {
            loaded = try JSONDecoder().decode(ReviewSession.self, from: Data(contentsOf: url))
        } else { loaded = ReviewSession(source: source) }
        let previous = session
        session = loaded
        do {
            if session?.selectedOrder == nil { session?.selectedOrder = loaded.selected.map(\.id) }
            session?.references = Array(loaded.references.prefix(3).enumerated().map { index, reference in
                var ref = reference
                if ref.slot == nil { ref.slot = index }
                return ref
            })
            try recover()
            stashCollection()
            if let id = session?.activeCollectionID { try activate(id) }
            try rescan()
            try fm.createDirectory(at: stateDirectory, withIntermediateDirectories: true)
            try Data(source.utf8).write(to: stateDirectory.appendingPathComponent("last-session.txt"), options: .atomic)
        } catch { session = previous; throw error }
    }
    func restoreLast() throws {
        let url = stateDirectory.appendingPathComponent("last-session.txt")
        guard fm.fileExists(atPath: url.path) else { return }
        let path = try String(contentsOf: url, encoding: .utf8)
        if !path.isEmpty && fm.fileExists(atPath: path) { try open(path) }
    }
    func closeWorkspace() throws {
        guard session?.pendingEdit == nil else { throw CurateError.message("진행 중인 파일 이동이 끝난 뒤 작업을 닫아 주세요.") }
        try save()
        try fm.createDirectory(at: stateDirectory, withIntermediateDirectories: true)
        try Data().write(to: stateDirectory.appendingPathComponent("last-session.txt"), options: .atomic)
        session = nil
    }
    func setDestination(_ path: String) throws {
        guard var s = session else { return }
        let path = canonical(path)
        try validateDestination(path, activeID: s.activeCollectionID)
        guard path != s.source else { throw CurateError.message("선택 폴더는 원본 폴더와 다른 폴더로 지정해 주세요.") }
        // An ancestor would make recursive exclusion hide the entire source.
        guard !s.source.hasPrefix(path + "/") else { throw CurateError.message("원본 폴더의 상위 폴더는 선택 폴더로 지정할 수 없어요.") }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { throw CurateError.message("저장할 폴더가 존재하지 않아요.") }
        s.destination = path
        if !s.managedDestinations.contains(path) { s.managedDestinations.append(path) }
        let importedIDs = Set(s.items.filter { $0.path.hasPrefix(path + "/") && ($0.status == .pending || $0.status == .skipped) }.map(\.id))
        s.items.removeAll { importedIDs.contains($0.id) }
        s.history.removeAll { !$0.affectedIDs.isDisjoint(with: importedIDs) }
        if importedIDs.contains(s.currentID ?? "") { s.currentID = s.items.first?.id }
        session = s
        try save()
    }
    @discardableResult func rescan() throws -> Int {
        guard var s = session else { return 0 }
        let sourceURL = URL(fileURLWithPath: s.source)
        let heldRoot = sourceURL.appendingPathComponent("Curate 보류").path
        let excluded = Set(s.items.map(\.path))
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        var scanError: Error?
        guard let enumerator = fm.enumerator(at: sourceURL, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, error in scanError = error; return false }) else {
            throw CurateError.message("폴더를 읽을 수 없어요.")
        }
        var added: [Picture] = []
        for case let url as URL in enumerator {
            let p = url.standardizedFileURL.path
            if s.managedDestinations.contains(p) || p == heldRoot {
                enumerator.skipDescendants(); continue
            }
            let values = try url.resourceValues(forKeys: Set(keys))
            if values.isSymbolicLink == true { enumerator.skipDescendants(); continue }
            guard values.isRegularFile == true, Self.extensions.contains(url.pathExtension.lowercased()), !excluded.contains(p) else { continue }
            added.append(Picture(originalPath: p, path: p))
        }
        if let scanError { throw scanError }
        added.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        s.items.append(contentsOf: added)
        if s.currentID == nil { s.currentID = s.items.first?.id }
        session = s
        try save()
        return added.count
    }
    private func uniqueURL(in directory: URL, name: String) -> URL {
        let first = directory.appendingPathComponent(name)
        if !fm.fileExists(atPath: first.path) { return first }
        let ext = first.pathExtension
        let stem = first.deletingPathExtension().lastPathComponent
        var count = 2
        while true {
            let candidate = directory.appendingPathComponent(stem + " (\(count))" + (ext.isEmpty ? "" : "." + ext))
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            count += 1
        }
    }
    func review(id: String, status: ReviewStatus, nextID: String?) throws {
        guard let s = session, let item = s.items.first(where: { $0.id == id }) else { return }
        guard item.status != .elsewhere else { throw CurateError.message("다른 컬렉션에 보관된 이미지예요.") }
        guard item.status != status else { return }
        var target = item.path
        if status == .selected || status == .held {
            let root: URL
            if status == .selected {
                guard let destination = s.destination else { throw CurateError.message("먼저 ‘선택 폴더’를 지정해 주세요.") }
                root = URL(fileURLWithPath: destination)
            } else { root = URL(fileURLWithPath: s.source).appendingPathComponent("Curate 보류") }
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            target = uniqueURL(in: root, name: item.name).path
        } else if item.status == .selected || item.status == .held {
            target = item.originalPath
        }
        let orderBefore = s.selected.map(\.id)
        var orderAfter = orderBefore.filter { $0 != id }
        if status == .selected { orderAfter.append(id) }
        let edit = Edit(itemID: id, from: item.path, to: target, before: item.status, after: status, cursorBefore: s.currentID, cursorAfter: nextID, orderBefore: orderBefore, orderAfter: orderAfter)
        try transact(PendingEdit(edit: edit, undo: false))
    }
    func reorder(id: String, before targetID: String, afterTarget: Bool = false) throws {
        guard let s = session, id != targetID,
              let item = s.items.first(where: { $0.id == id && $0.status == .selected }) else { return }
        let before = s.selected.map(\.id)
        var after = before.filter { $0 != id }
        guard let index = after.firstIndex(of: targetID) else { return }
        after.insert(id, at: index + (afterTarget ? 1 : 0))
        guard before != after else { return }
        let edit = Edit(itemID: id, from: item.path, to: item.path, before: .selected, after: .selected, cursorBefore: s.currentID, cursorAfter: s.currentID, orderBefore: before, orderAfter: after)
        try transact(PendingEdit(edit: edit, undo: false))
    }
    func undo() throws {
        guard let edit = session?.history.last else { return }
        try transact(PendingEdit(edit: edit, undo: true))
    }
    func removeSelected(ids: Set<String>) throws {
        guard let s = session, !ids.isEmpty else { return }
        let pictures = s.selected.filter { ids.contains($0.id) }
        guard pictures.count == ids.count else { throw CurateError.message("선택 목록이 변경됐어요. 다시 체크해 주세요.") }
        let edits = pictures.map { item in
            Edit(itemID: item.id, from: item.path, to: item.originalPath, before: .selected, after: .pending, cursorBefore: s.currentID, cursorAfter: s.currentID)
        }
        let first = edits[0]
        let root = Edit(itemID: first.itemID, from: first.from, to: first.to, before: .selected, after: .pending,
            cursorBefore: s.currentID, cursorAfter: s.currentID, orderBefore: s.selected.map(\.id),
            orderAfter: s.selected.map(\.id).filter { !ids.contains($0) }, children: edits)
        try transact(PendingEdit(edit: root, undo: false))
    }
    private func operations(_ pending: PendingEdit) -> [Edit] {
        let edits = pending.edit.children ?? [pending.edit]
        return pending.undo ? Array(edits.reversed()) : edits
    }
    private func paths(_ edit: Edit, undo: Bool) -> (String, String) {
        (undo ? edit.to : edit.from, undo ? edit.from : edit.to)
    }
    private func transact(_ pending: PendingEdit) throws {
        guard let s = session, s.pendingEdit == nil else { throw CurateError.message("이전 파일 이동을 복구해야 해요. 앱을 다시 열어 주세요.") }
        var targets = Set<String>()
        let edits = operations(pending)
        for edit in edits {
            guard let item = s.items.first(where: { $0.id == edit.itemID }), item.status != .elsewhere else {
                throw CurateError.message("이 이미지는 다른 컬렉션에서 사용 중이에요. 해당 컬렉션에서 먼저 선택을 해제해 주세요.")
            }
            let (from, to) = paths(edit, undo: pending.undo)
            guard fm.fileExists(atPath: from) else { throw CurateError.message("이미지를 찾을 수 없어요. 외부에서 파일을 이동했는지 확인해 주세요.\n\(from)") }
            if from != to {
                guard targets.insert(to).inserted, !fm.fileExists(atPath: to) else {
                    throw CurateError.message("돌아갈 위치에 같은 이름의 파일이 있어요. 기존 파일의 이름을 변경한 뒤 다시 시도해 주세요. 묶음 전체의 파일은 그대로 유지됩니다.\n\(to)")
                }
            }
        }
        session?.pendingEdit = pending
        do { try save() } catch { session?.pendingEdit = nil; throw error }
        var completed: [Edit] = []
        do {
            for edit in edits {
                let (from, to) = paths(edit, undo: pending.undo)
                if from != to {
                    try fm.createDirectory(at: URL(fileURLWithPath: to).deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.moveItem(atPath: from, toPath: to)
                }
                completed.append(edit)
            }
        } catch {
            let originalError = error
            session?.pendingEdit?.rollingBack = true
            try? save()
            do {
                try rollback(completed, undo: pending.undo)
                session?.pendingEdit = nil
                try save()
            } catch {
                throw CurateError.message("파일 이동을 되돌리는 작업이 중단됐어요. 기록은 보존되어 있으며 앱을 다시 열면 복구합니다.\n\(error.localizedDescription)")
            }
            throw originalError
        }
        apply(pending)
        try save()
    }
    private func rollback(_ completed: [Edit], undo: Bool) throws {
        for edit in completed.reversed() {
            let (from, to) = paths(edit, undo: undo)
            if from != to {
                guard !fm.fileExists(atPath: from) else { throw CurateError.message("복구 위치에 같은 이름의 파일이 있어요.\n\(from)") }
                try fm.createDirectory(at: URL(fileURLWithPath: from).deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(atPath: to, toPath: from)
            }
        }
    }
    private func apply(_ pending: PendingEdit) {
        guard var s = session else { return }
        let root = pending.edit
        for edit in root.children ?? [root] {
            guard let index = s.items.firstIndex(where: { $0.id == edit.itemID }) else { continue }
            s.items[index].path = pending.undo ? edit.from : edit.to
            s.items[index].status = pending.undo ? edit.before : edit.after
        }
        if let order = pending.undo ? root.orderBefore : root.orderAfter { s.selectedOrder = order }
        else { s.selectedOrder = s.items.filter { $0.status == .selected }.map(\.id) }
        if !pending.undo && root.children == nil && root.before != .selected && root.after == .selected {
            s.selectionCurrentID = root.itemID
        }
        let selected = s.selected
        if !selected.contains(where: { $0.id == s.selectionCurrentID }) {
            let previousIndex = (root.orderBefore ?? []).firstIndex(of: s.selectionCurrentID ?? "") ?? 0
            s.selectionCurrentID = selected.isEmpty ? nil : selected[min(previousIndex, selected.count - 1)].id
        }
        s.currentID = pending.undo ? root.cursorBefore : root.cursorAfter
        if pending.undo { if !s.history.isEmpty { s.history.removeLast() } }
        else { s.history.append(root) }
        s.pendingEdit = nil
        session = s
    }
    private func recover() throws {
        guard let pending = session?.pendingEdit else { return }
        let edits = operations(pending)
        var completed: [Edit] = []
        var foundUnmoved = false
        for edit in edits {
            let (from, to) = paths(edit, undo: pending.undo)
            if from == to { completed.append(edit); continue }
            let fromExists = fm.fileExists(atPath: from), toExists = fm.fileExists(atPath: to)
            if !fromExists && toExists && !foundUnmoved { completed.append(edit) }
            else if fromExists && !toExists { foundUnmoved = true }
            else { throw CurateError.message("중단된 이동의 원본과 목적지를 확인해야 해요. 작업 기록은 보존되어 있어요.\n원본: \(from)\n목적지: \(to)") }
        }
        if completed.count == edits.count && pending.rollingBack != true { apply(pending) }
        else {
            session?.pendingEdit?.rollingBack = true
            try save()
            try rollback(completed, undo: pending.undo)
            session?.pendingEdit = nil
        }
        try save()
    }
    func pin(item: Picture, slot: Int? = nil) throws {
        if slot == nil && session?.references.contains(where: { $0.itemID == item.id }) == true { return }
        let used = Set(session?.references.compactMap(\.slot) ?? [])
        let slot = slot ?? (0..<3).first { !used.contains($0) } ?? 0
        let currentPath = session?.items.first { $0.id == item.id }?.path ?? item.path
        try setReference(path: currentPath, slot: slot)
    }
    func setReference(path: String, slot: Int) throws {
        guard var s = session, (0..<3).contains(slot) else { return }
        let path = canonical(path)
        guard fm.fileExists(atPath: path), Self.extensions.contains(URL(fileURLWithPath: path).pathExtension.lowercased()) else {
            throw CurateError.message("기준 칸에는 이미지 파일을 놓아 주세요.")
        }
        if let existing = s.references.firstIndex(where: { s.referencePath($0) == path }) {
            let oldSlot = s.references[existing].slot
            if let other = s.references.firstIndex(where: { $0.slot == slot }), other != existing {
                s.references[other].slot = oldSlot
            }
            s.references[existing].slot = slot
        } else {
            s.references.removeAll { $0.slot == slot }
            let item = s.items.first { $0.path == path }
            s.references.append(Reference(itemID: item?.id, path: path, slot: slot))
        }
        session = s
        try save()
    }
    func addReferences(_ urls: [URL]) throws {
        for url in urls.prefix(3) {
            let path = canonical(url.path)
            if session?.references.contains(where: { $0.path == path }) == true { continue }
            if let item = session?.items.first(where: { $0.path == path }) { try pin(item: item) }
            else {
                let used = Set(session?.references.compactMap(\.slot) ?? [])
                try setReference(path: path, slot: (0..<3).first { !used.contains($0) } ?? 0)
            }
        }
        try save()
    }
    func unpin(_ id: String) throws {
        session?.references.removeAll { $0.id == id }
        try save()
    }
    func setCursor(_ id: String?) throws { session?.currentID = id; try save() }
    func setGrid(columns: Int, rows: Int) throws {
        session?.columns = min(10, max(1, columns)); session?.rows = min(10, max(1, rows)); try save()
    }
    func setHoverPreview(_ enabled: Bool) throws { session?.hoverPreviewEnabled = enabled; try save() }
    func setOverview(_ enabled: Bool) throws { session?.overviewEnabled = enabled; try save() }
    func setView(filter: String?, list: Bool?) throws { session?.queueFilter = filter; session?.listViewEnabled = list; try save() }
    func setSelectionCursor(_ id: String) throws {
        guard session?.items.contains(where: { $0.id == id && $0.status == .selected }) == true else { throw CurateError.message("선택한 이미지에서만 탐색할 수 있어요.") }
        session?.selectionCurrentID = id
        try save()
    }
    func setSelectionView(large: Bool, currentID: String? = nil) throws {
        if let id = currentID {
            guard session?.items.contains(where: { $0.id == id && $0.status == .selected }) == true else { throw CurateError.message("선택한 이미지를 찾을 수 없어요.") }
            session?.selectionCurrentID = id
        }
        session?.selectionLargeViewEnabled = large
        try save()
    }
}
