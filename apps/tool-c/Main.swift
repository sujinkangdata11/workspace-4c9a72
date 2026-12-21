import SwiftUI
import AppKit

@main struct ClipartStudioApp: App {
    @NSApplicationDelegateAdaptor(StudioDelegate.self) var delegate
    init() {
        if CommandLine.arguments.contains("--process-tree") || CommandLine.arguments.contains("--test-detail-editor") || CommandLine.arguments.contains("--self-test") || CommandLine.arguments.contains("--process") || CommandLine.arguments.contains("--render-info") || CommandLine.arguments.contains("--sales-from-run") || CommandLine.arguments.contains("--test-cover-editor") || CommandLine.arguments.contains("--test-cover-design") {
            do { try StudioTests.runCommandLine() } catch { fputs("ERROR: \(error.localizedDescription)\n", stderr); exit(1) }
            exit(0)
        }
    }
    var body: some Scene {
        WindowGroup { StudioView() }.windowStyle(.hiddenTitleBar).defaultSize(width: 1280, height: 850)
            .commands { CommandGroup(replacing: .newItem) {} }
    }
}
final class StudioDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.activate(ignoringOtherApps: true) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
