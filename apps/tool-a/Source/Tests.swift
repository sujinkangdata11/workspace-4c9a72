import Foundation
import AppKit

@main
struct CoreTests {
    static func main() throws {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        var checks = 0
        func check(_ value: @autoclosure () -> Bool, _ message: String) {
            precondition(value(), message); checks += 1
        }
        func folder(_ name: String) throws -> URL {
            let url = base.appendingPathComponent(name); try fm.createDirectory(at: url, withIntermediateDirectories: true); return url
        }
        let source = try folder("source"), target = try folder("target"), state = try folder("state")
        let bytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jD1sAAAAASUVORK5CYII=")!
        for i in 1...1500 { try bytes.write(to: source.appendingPathComponent("image-\(i).png")) }
        let hidden = source.appendingPathComponent(".hidden"); try fm.createDirectory(at: hidden, withIntermediateDirectories: true)
        try bytes.write(to: hidden.appendingPathComponent("hidden.png"))
        let nested = source.appendingPathComponent("nested"); try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        try bytes.write(to: nested.appendingPathComponent("extra.png"))
        try fm.createSymbolicLink(at: source.appendingPathComponent("link.png"), withDestinationURL: source.appendingPathComponent("image-1.png"))
        let library = ReviewLibrary(stateDirectory: state)
        try library.open(source.path)
        check(library.session!.items.count == 1501, "1500 files + nested; exclude hidden and symlink")
        check(library.session!.items.first!.name == "image-1.png", "natural filename sorting")
        try library.setDestination(target.path)
        let item = library.session!.items[0], second = library.session!.items[1]
        try bytes.write(to: target.appendingPathComponent(item.name))
        try library.pin(item: item)
        try library.review(id: item.id, status: .selected, nextID: second.id)
        let moved = library.session!.items[0]
        check(moved.name == "image-1 (2).png", "collision creates unique filename")
        check(!fm.fileExists(atPath: item.path) && fm.fileExists(atPath: moved.path), "selection moves file")
        check(library.session!.referencePath(library.session!.references[0]) == moved.path, "pinned reference follows move")
        check((try? Data(contentsOf: target.appendingPathComponent(item.name))) == bytes, "existing file untouched")
        // Replenishing the source under the same original name must import a new image.
        try bytes.write(to: URL(fileURLWithPath: item.path))
        let added = try library.rescan()
        check(added == 1, "new file at a moved original path is discovered")
        do { try library.undo(); fatalError("Undo should refuse collision") } catch {}
        check(library.session!.selected.count == 1 && fm.fileExists(atPath: moved.path), "undo collision preserves both files")
        try fm.removeItem(atPath: item.path)
        try library.undo()
        check(fm.fileExists(atPath: item.path) && !fm.fileExists(atPath: moved.path), "undo restores original file")
        check(library.session!.items[0].status == .pending, "undo restores status")
        try library.review(id: second.id, status: .held, nextID: item.id)
        check(library.session!.items[1].path.contains("Curate 보류"), "hold moves to dedicated folder")
        let afterHold = library.session!.items.count
        _ = try library.rescan()
        check(library.session!.items.count == afterHold, "rescan excludes hold and duplicates")
        try library.review(id: second.id, status: .selected, nextID: item.id)
        check(library.session!.items[1].status == .selected, "held item can be selected")
        try library.undo()
        check(library.session!.items[1].status == .held, "undo selection restores held status and folder")
        try library.setGrid(columns: 3, rows: 7)
        let reopened = ReviewLibrary(stateDirectory: state)
        try reopened.restoreLast()
        check(reopened.session!.rows == 7 && reopened.session!.columns == 3, "grid persisted")
        check(reopened.session!.references.count == 1 && !reopened.session!.history.isEmpty, "references and undo persisted")
        let selectedInside = source.appendingPathComponent("my-selection")
        try fm.createDirectory(at: selectedInside, withIntermediateDirectories: true)
        try bytes.write(to: selectedInside.appendingPathComponent("existing.png"))
        _ = try reopened.rescan()
        check(reopened.session!.items.contains { $0.path.hasSuffix("existing.png") }, "subdirectory scanned")
        try reopened.setDestination(selectedInside.path)
        check(!reopened.session!.items.contains { $0.path.hasSuffix("existing.png") }, "destination images excluded from source queue")
        _ = try reopened.rescan()
        check(!reopened.session!.items.contains { $0.path.hasSuffix("existing.png") }, "destination stays excluded")
        // Simulate a crash after the file move, before the final state save.
        let crashItem = reopened.session!.items.first { $0.status == .pending && fm.fileExists(atPath: $0.path) }!
        let crashTarget = selectedInside.appendingPathComponent("recovered.png").path
        let edit = Edit(itemID: crashItem.id, from: crashItem.path, to: crashTarget, before: .pending, after: .selected, cursorBefore: crashItem.id, cursorAfter: nil)
        reopened.session!.pendingEdit = PendingEdit(edit: edit, undo: false)
        try reopened.save()
        try fm.moveItem(atPath: crashItem.path, toPath: crashTarget)
        let recovered = ReviewLibrary(stateDirectory: state)
        try recovered.open(source.path)
        check(recovered.session!.items.first { $0.id == crashItem.id }?.path == crashTarget, "interrupted move recovered")
        check(recovered.session!.pendingEdit == nil, "recovery journal finalized")
        try recovered.undo()
        check(fm.fileExists(atPath: crashItem.path), "recovered operation remains undoable")
        let external = try folder("references")
        var refs: [URL] = []
        for name in ["a.png", "b.png", "c.png", "d.png"] {
            let url = external.appendingPathComponent(name); try bytes.write(to: url); refs.append(url)
        }
        for slot in 0..<3 { try recovered.setReference(path: refs[slot].path, slot: slot) }
        check(recovered.session!.references.count == 3, "exactly three reference slots")
        try recovered.setReference(path: refs[0].path, slot: 2)
        check(recovered.session!.references.first { $0.slot == 2 }?.path == refs[0].path, "dragging reference changes its slot")
        check(recovered.session!.references.first { $0.slot == 0 }?.path == refs[2].path, "occupied reference slots swap")
        try recovered.setReference(path: refs[3].path, slot: 1)
        check(recovered.session!.references.count == 3 && recovered.session!.references.first { $0.slot == 1 }?.path == refs[3].path, "dropping a new image replaces one slot")
        check(refs.allSatisfy { fm.fileExists(atPath: $0.path) }, "pinning and reordering do not move source files")
        let final = ReviewLibrary(stateDirectory: state); try final.open(source.path)
        check(final.session!.references.first { $0.slot == 2 }?.path == refs[0].path, "reference slot order persists")
        check(final.session!.hoverPreviewEnabled ?? true, "hover preview defaults to on")
        let candidates = Array(final.session!.items.filter { $0.status == .pending && fm.fileExists(atPath: $0.path) }.prefix(3))
        let sequence = [candidates[2], candidates[0], candidates[1]]
        for candidate in sequence { try final.review(id: candidate.id, status: .selected, nextID: nil) }
        let ids = sequence.map(\.id)
        check(final.session!.selected.map(\.id) == ids, "grid follows selection order")
        let locations = final.session!.selected.map(\.path)
        try final.reorder(id: ids[0], before: ids[2], afterTarget: true)
        check(final.session!.selected.map(\.id) == [ids[1], ids[2], ids[0]], "drag can move first image after last")
        check(locations.allSatisfy { fm.fileExists(atPath: $0) }, "grid reorder preserves file locations")
        try final.undo()
        check(final.session!.selected.map(\.id) == ids, "grid reorder undo restores placement")
        try final.reorder(id: ids[2], before: ids[0])
        check(final.session!.selected.map(\.id) == [ids[2], ids[0], ids[1]], "drag can move last image before first")
        try final.setHoverPreview(false)
        let settings = ReviewLibrary(stateDirectory: state); try settings.open(source.path)
        check(settings.session!.hoverPreviewEnabled == false, "hover toggle persisted")
        check(settings.session!.selected.map(\.id) == [ids[2], ids[0], ids[1]], "grid order persisted")
        check(settings.session!.overviewEnabled ?? true, "overview defaults to on")
        try settings.setOverview(false)
        let scrolling = ReviewLibrary(stateDirectory: state); try scrolling.open(source.path)
        check(scrolling.session!.overviewEnabled == false, "scroll mode persisted")
        try scrolling.setOverview(true)
        let overview = ReviewLibrary(stateDirectory: state); try overview.open(source.path)
        check(overview.session!.overviewEnabled == true, "overview mode can be restored")
        var detail = DetailTransform()
        let viewport = CGSize(width: 100, height: 100)
        detail.zoom(to: 2, anchor: CGPoint(x: 75, y: 50), viewport: viewport, image: viewport)
        check(detail.scale == 2 && detail.offset == CGSize(width: -25, height: 0), "wheel zoom preserves detail under cursor")
        let otherReference = DetailTransform()
        check(otherReference.scale == 1 && otherReference.offset == .zero, "reference viewports remain independent")
        detail.zoom(to: 1, anchor: CGPoint(x: 75, y: 50), viewport: viewport, image: viewport)
        check(detail.scale == 1 && detail.offset == .zero, "fit restores original size and position")
        detail.zoom(to: 100, anchor: CGPoint(x: 50, y: 50), viewport: viewport, image: viewport)
        check(detail.scale == 16, "detail zoom has a bounded maximum")
        print("PASS: \(checks) file-operation checks, including 1,500-image import, collisions, undo, persistence and crash recovery.")
    }
}
