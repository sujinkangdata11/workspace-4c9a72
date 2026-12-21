import AppKit
import Foundation

@main
struct InputRoutingTests {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let fm = FileManager.default
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CURATE_STATE_DIRECTORY"]!).deletingLastPathComponent()
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("Images"), destination = root.appendingPathComponent("Selected")
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let data = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jD1sAAAAASUVORK5CYII=")!
        for number in 1...4 { try data.write(to: source.appendingPathComponent("image-\(number).png")) }
        let model = AppModel()
        @MainActor func settle() async throws {
            let end = Date().addingTimeInterval(5)
            while model.busy && Date() < end { try await Task.sleep(nanoseconds: 10_000_000) }
            precondition(!model.busy, "operation did not finish")
            precondition(model.error == nil, model.error ?? "")
        }
        var checks = 0
        func check(_ value: @autoclosure () -> Bool, _ reason: String) { precondition(value(), reason); checks += 1 }
        @MainActor func press(_ code: UInt16, command: Bool = false) -> Bool {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: command ? .command : [], timestamp: 0,
                windowNumber: 0, context: nil, characters: code == 0 ? "a" : code == 6 ? "z" : "", charactersIgnoringModifiers: code == 0 ? "a" : code == 6 ? "z" : "", isARepeat: false, keyCode: code)!
            return model.key(event)
        }
        try await settle()
        try model.library.open(source.path); try model.library.setDestination(destination.path)
        let items = model.library.session!.items
        for item in items.prefix(2) { try model.library.review(id: item.id, status: .selected, nextID: items[2].id) }
        model.sync()
        check(model.activePanel == .review, "review column is active when a workspace opens")
        model.activatePanel(.selection)
        _ = press(123); try await settle()
        check(model.selectedCurrent?.id == items[0].id, "left arrow navigates selected images in the selected column")
        check(model.current?.id == items[2].id, "selected navigation leaves review cursor unchanged")
        model.activatePanel(.references); model.activeReferenceSlot = 1
        _ = press(124)
        check(model.activeReferenceSlot == 2 && model.selectedCurrent?.id == items[0].id && model.current?.id == items[2].id, "reference navigation affects only reference slot")
        _ = press(18)
        check(model.activeReferenceSlot == 0 && model.session!.selected.count == 2, "reference number key chooses a slot without selecting a review file")
        _ = press(49)
        check(model.preview == nil, "empty reference slot does not open an unrelated review image")
        model.activatePanel(.review)
        _ = press(124); try await settle()
        check(model.current?.id == items[3].id && model.selectedCurrent?.id == items[0].id, "review navigation leaves selected cursor unchanged")
        model.activatePanel(.selection)
        _ = press(18)
        check(model.session!.selected.count == 2 && model.current?.id == items[3].id, "selected column ignores review-only number shortcuts")
        _ = press(0, command: true)
        check(model.multiSelectMode && model.checkedIDs.count == 2, "command A selects the focused selected grid")
        _ = press(51); try await settle()
        check(model.session!.selected.isEmpty && !model.multiSelectMode, "focused delete removes checked images as one batch")
        _ = press(6, command: true); try await settle()
        check(model.session!.selected.count == 2 && model.current?.id == items[3].id, "one undo restores batch without moving review cursor")
        print("PASS: \(checks) active-column keyboard routing checks.")
    }
}
