import Foundation

@main
struct CollectionTests {
    static func main() throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("collections-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        func directory(_ name: String) throws -> URL {
            let url = root.appendingPathComponent(name)
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ reason: String) {
            precondition(condition(), reason); checks += 1
        }
        func fails(_ reason: String, _ action: () throws -> Void) {
            do { try action(); fatalError(reason) } catch { checks += 1 }
        }
        let source = try directory("source"), destination = try directory("pastel"), state = try directory("state")
        let data = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jD1sAAAAASUVORK5CYII=")!
        for number in 1...12 { try data.write(to: source.appendingPathComponent("picture-\(number).png")) }
        let library = ReviewLibrary(stateDirectory: state)
        try library.open(source.path)
        try library.setDestination(destination.path)
        let candidates = library.session!.items
        let aItems = [candidates[2], candidates[0], candidates[1]]
        for item in aItems { try library.review(id: item.id, status: .selected, nextID: candidates[3].id) }
        for (slot, item) in aItems.enumerated() { try library.pin(item: item, slot: slot) }
        let order = aItems.map(\.id), paths = library.session!.selected.map(\.path)
        check(library.session!.collections?.count == 1, "existing work creates a default collection")
        // Load a previous release's JSON without collection metadata.
        let sessionFile = try fm.contentsOfDirectory(at: state, includingPropertiesForKeys: nil).first { $0.pathExtension == "json" }!
        var legacy = try JSONSerialization.jsonObject(with: Data(contentsOf: sessionFile)) as! [String: Any]
        legacy.removeValue(forKey: "collections"); legacy.removeValue(forKey: "activeCollectionID")
        try JSONSerialization.data(withJSONObject: legacy).write(to: sessionFile, options: .atomic)
        let migrated = ReviewLibrary(stateDirectory: state); try migrated.restoreLast()
        check(migrated.session!.selected.map(\.id) == order, "legacy selections migrate without changing order")
        check(migrated.session!.references.count == 3, "legacy references migrate")
        let originalHistoryCount = migrated.session!.history.count
        try migrated.removeSelected(ids: Set(order))
        check(migrated.session!.selected.isEmpty, "batch removes every checked item")
        check(migrated.session!.history.count == originalHistoryCount + 1, "batch creates one undo record")
        check(aItems.allSatisfy { fm.fileExists(atPath: $0.originalPath) }, "batch restores all original file locations")
        let afterBatch = ReviewLibrary(stateDirectory: state); try afterBatch.restoreLast()
        try afterBatch.undo()
        check(afterBatch.session!.selected.map(\.id) == order, "one undo after restart restores full batch and order")
        check(paths.allSatisfy { fm.fileExists(atPath: $0) }, "batch undo restores all destination files")
        check(afterBatch.session!.history.count == originalHistoryCount, "one undo consumes whole batch")
        check(afterBatch.session!.references.allSatisfy { fm.fileExists(atPath: afterBatch.session!.referencePath($0)) }, "pinned images follow batch removal and restoration")
        // One conflict must leave the whole batch untouched.
        try data.write(to: URL(fileURLWithPath: aItems[1].originalPath))
        fails("batch should fail preflight on a collision") { try afterBatch.removeSelected(ids: Set(order)) }
        check(paths.allSatisfy { fm.fileExists(atPath: $0) } && afterBatch.session!.selected.count == 3, "collision leaves all selected files untouched")
        try fm.removeItem(atPath: aItems[1].originalPath)
        // Force a failure after the first move: another original parent is a file.
        let blockedParent = root.appendingPathComponent("not-a-folder")
        try data.write(to: blockedParent)
        let blockedIndex = afterBatch.session!.items.firstIndex { $0.id == order[1] }!
        let realOriginal = afterBatch.session!.items[blockedIndex].originalPath
        afterBatch.session!.items[blockedIndex].originalPath = blockedParent.appendingPathComponent("blocked.png").path
        try afterBatch.save()
        fails("mid-batch IO failure should roll back") { try afterBatch.removeSelected(ids: Set(order)) }
        check(paths.allSatisfy { fm.fileExists(atPath: $0) }, "mid-batch failure rolls back earlier moves")
        check(afterBatch.session!.pendingEdit == nil && afterBatch.session!.selected.count == 3, "failed batch preserves metadata and clears recovered journal")
        afterBatch.session!.items[blockedIndex].originalPath = realOriginal
        try afterBatch.save()
        let selected = afterBatch.session!.selected
        let childEdits = selected.map { item in Edit(itemID: item.id, from: item.path, to: item.originalPath, before: .selected, after: .pending, cursorBefore: candidates[3].id, cursorAfter: candidates[3].id) }
        let first = childEdits[0]
        let batch = Edit(itemID: first.itemID, from: first.from, to: first.to, before: .selected, after: .pending,
            cursorBefore: candidates[3].id, cursorAfter: candidates[3].id, orderBefore: order, orderAfter: [], children: childEdits)
        // Crash after only the first member moved: rollback should restore the group.
        afterBatch.session!.pendingEdit = PendingEdit(edit: batch, undo: false)
        try afterBatch.save()
        try fm.moveItem(atPath: first.from, toPath: first.to)
        let partial = ReviewLibrary(stateDirectory: state); try partial.restoreLast()
        check(paths.allSatisfy { fm.fileExists(atPath: $0) }, "restart rolls back a partially moved batch")
        check(partial.session!.selected.map(\.id) == order && partial.session!.pendingEdit == nil, "partial batch recovery preserves selection order")
        // Crash after all members moved: finish the one group record.
        partial.session!.pendingEdit = PendingEdit(edit: batch, undo: false); try partial.save()
        for edit in childEdits { try fm.moveItem(atPath: edit.from, toPath: edit.to) }
        let complete = ReviewLibrary(stateDirectory: state); try complete.restoreLast()
        check(complete.session!.selected.isEmpty && complete.session!.history.last?.children?.count == 3, "restart finalizes a fully moved batch")
        // Also cover a crash partway through undo, with reverse file order.
        complete.session!.pendingEdit = PendingEdit(edit: batch, undo: true); try complete.save()
        let last = childEdits.last!
        try fm.moveItem(atPath: last.to, toPath: last.from)
        let partialUndo = ReviewLibrary(stateDirectory: state); try partialUndo.restoreLast()
        check(aItems.allSatisfy { fm.fileExists(atPath: $0.originalPath) }, "restart rolls back a partial batch undo")
        try partialUndo.undo()
        check(partialUndo.session!.selected.map(\.id) == order, "batch remains undoable after interrupted undo")
        try partialUndo.renameCollection("파스텔")
        let aID = partialUndo.session!.activeCollectionID!
        try partialUndo.setGrid(columns: 3, rows: 4)
        try partialUndo.setHoverPreview(false); try partialUndo.setOverview(false)
        try partialUndo.setView(filter: "전체 이미지", list: false)
        try partialUndo.setCursor(candidates[3].id)
        let otherDestination = root.appendingPathComponent("vintage")
        try partialUndo.createCollection(name: "빈티지", destination: otherDestination.path)
        let bID = partialUndo.session!.activeCollectionID!
        check(bID != aID && partialUndo.session!.selected.isEmpty && partialUndo.session!.references.isEmpty, "new collection starts with an empty grid and references")
        check(partialUndo.session!.items.filter { order.contains($0.id) }.allSatisfy { $0.status == .elsewhere }, "other collection's selected files stay assigned there")
        check(paths.allSatisfy { fm.fileExists(atPath: $0) }, "creating collection does not relocate existing selection")
        check(fm.fileExists(atPath: otherDestination.path), "new destination folder is created")
        let bItem = partialUndo.session!.items.first { $0.status == .pending && fm.fileExists(atPath: $0.path) }!
        try partialUndo.review(id: bItem.id, status: .selected, nextID: bItem.id)
        try partialUndo.pin(item: bItem)
        let bPath = partialUndo.session!.selected[0].path
        check(bPath.hasPrefix(otherDestination.path + "/"), "new selection uses its collection destination")
        fails("collections should not share destination folders") { try partialUndo.setDestination(destination.path) }
        check(partialUndo.session!.destination == otherDestination.path, "rejected destination does not alter collection")
        try partialUndo.setGrid(columns: 2, rows: 6)
        try partialUndo.setView(filter: "전체 이미지", list: true)
        try partialUndo.setHoverPreview(true); try partialUndo.setOverview(true)
        try partialUndo.switchCollection(aID)
        check(partialUndo.session!.selected.map(\.id) == order && partialUndo.session!.references.count == 3, "switch restores original selection and references")
        check(partialUndo.session!.columns == 3 && partialUndo.session!.rows == 4, "grid layout is collection-specific")
        check(partialUndo.session!.overviewEnabled == false && partialUndo.session!.hoverPreviewEnabled == false, "preview settings are collection-specific")
        check(partialUndo.session!.currentID == candidates[3].id && partialUndo.session!.listViewEnabled == false, "cursor and review view are restored")
        check(partialUndo.session!.items.first { $0.id == bItem.id }?.status == .elsewhere, "other collection's file is excluded from active review")
        check(fm.fileExists(atPath: bPath) && paths.allSatisfy { fm.fileExists(atPath: $0) }, "switching collections does not move files")
        try partialUndo.switchCollection(bID)
        let reopened = ReviewLibrary(stateDirectory: state); try reopened.restoreLast()
        check(reopened.session!.activeCollectionID == bID && reopened.session!.selected.first?.id == bItem.id, "restart restores active collection and selection")
        check(reopened.session!.columns == 2 && reopened.session!.rows == 6 && reopened.session!.references.count == 1, "restart restores per-collection layout and references")
        fails("duplicate collection name should be refused") { try reopened.createCollection(name: "파스텔") }
        fails("rename should not duplicate another collection") { try reopened.renameCollection("파스텔") }
        // An older collection must not undo a file currently owned by another one.
        try reopened.switchCollection(aID)
        try reopened.removeSelected(ids: [order[0]])
        try reopened.switchCollection(bID)
        try reopened.review(id: order[0], status: .selected, nextID: nil)
        let reassigned = reopened.session!.items.first { $0.id == order[0] }!.path
        try reopened.switchCollection(aID)
        fails("undo should not take files from another collection") { try reopened.undo() }
        check(fm.fileExists(atPath: reassigned) && reopened.session!.selected.count == 2, "cross-collection undo refusal preserves other collection's file")
        try reopened.createCollection(name: "자동 폴더")
        let auto = reopened.session!.destination!
        check(auto.hasPrefix(source.path + "/Curate 선택/") && fm.fileExists(atPath: auto), "default collection destination is generated")
        try data.write(to: URL(fileURLWithPath: auto).appendingPathComponent("not-an-original.png"))
        _ = try reopened.rescan()
        check(!reopened.session!.items.contains { $0.name == "not-an-original.png" }, "rescan excludes collection destinations")
        try reopened.switchCollection(bID)
        check(reopened.session!.selectionLargeViewEnabled ?? true, "selection defaults to large image and filmstrip view")
        let reviewCursor = reopened.session!.currentID
        let selectedForPreview = reopened.session!.selected[0].id
        try reopened.setSelectionCursor(selectedForPreview)
        check(reopened.session!.selectionCurrentID == selectedForPreview && reopened.session!.currentID == reviewCursor, "selection preview cursor is independent from review cursor")
        try reopened.setSelectionView(large: false)
        try reopened.switchCollection(aID)
        check(reopened.session!.selectionLargeViewEnabled ?? true, "selection view preferences are collection-specific")
        try reopened.switchCollection(bID)
        check(reopened.session!.selectionLargeViewEnabled == false && reopened.session!.selectionCurrentID == selectedForPreview, "switch restores selection view and preview cursor")
        let selectionResume = ReviewLibrary(stateDirectory: state); try selectionResume.restoreLast()
        check(selectionResume.session!.selectionLargeViewEnabled == false && selectionResume.session!.selectionCurrentID == selectedForPreview, "restart restores selection browsing mode and cursor")
        let pendingForPreview = reopened.session!.items.first { $0.status == .pending }!.id
        fails("selection viewer must not browse unselected images") { try reopened.setSelectionCursor(pendingForPreview) }
        try reopened.setSelectionView(large: true, currentID: reopened.session!.selected.last!.id)
        check(reopened.session!.selectionLargeViewEnabled == true && reopened.session!.currentID == reviewCursor, "grid click can open a selected image without changing review")
        let savedSelection = reopened.session!.selected.map(\.id)
        let savedReferences = reopened.session!.references.map(\.id)
        let imageLocations = reopened.session!.items.map(\.path)
        let collectionCount = reopened.session!.collections!.count
        try reopened.closeWorkspace()
        check(reopened.session == nil, "start over closes the active workspace")
        check((try? String(contentsOf: state.appendingPathComponent("last-session.txt"), encoding: .utf8)) == "", "start screen does not auto-open old workspace")
        check(imageLocations.allSatisfy { fm.fileExists(atPath: $0) }, "closing workspace leaves every image in place")
        let home = ReviewLibrary(stateDirectory: state); try home.restoreLast()
        check(home.session == nil, "restarting after close stays at the start screen")
        try home.open(source.path)
        check(home.session!.activeCollectionID == bID && home.session!.selected.map(\.id) == savedSelection, "opening same source resumes saved collection and selections")
        check(home.session!.references.map(\.id) == savedReferences && home.session!.collections!.count == collectionCount, "closing preserves references and all collections")
        print("PASS: \(checks) collection and batch checks: migration, one-step undo, IO rollback, interrupted batch recovery, isolated collections and saved views.")
    }
}
