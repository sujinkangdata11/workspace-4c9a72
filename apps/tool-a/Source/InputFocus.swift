import AppKit
import SwiftUI

final class WeakInputView {
    weak var view: NSView?
    init(_ view: NSView) { self.view = view }
}

final class WorkspaceInputRouter {
    weak var model: AppModel?
    private var panels: [WorkspacePanel: WeakInputView] = [:]
    private var details: [WorkspacePanel: WeakInputView] = [:]
    private var references: [Int: WeakInputView] = [:]
    private var filmstrips: [WorkspacePanel: WeakInputView] = [:]
    init(model: AppModel) { self.model = model }
    func registerPanel(_ panel: WorkspacePanel, view: NSView) { panels[panel] = WeakInputView(view) }
    func registerDetail(_ panel: WorkspacePanel, view: DetailCanvas, slot: Int?) {
        if panel == .references, let slot { references[slot] = WeakInputView(view) }
        else { details[panel] = WeakInputView(view) }
    }
    func registerFilmstrip(_ panel: WorkspacePanel, view: NSView) { filmstrips[panel] = WeakInputView(view) }
    private func contains(_ view: NSView, event: NSEvent) -> Bool {
        view.window === event.window && view.convert(view.bounds, to: nil).contains(event.locationInWindow)
    }
    func activate(at event: NSEvent) {
        guard let model, model.preview == nil, model.collectionEditor == nil else { return }
        for (panel, entry) in panels {
            if let view = entry.view, contains(view, event: event) { model.activatePanel(panel); break }
        }
    }
    private func primaryDetail() -> DetailCanvas? {
        guard let model else { return nil }
        if model.activePanel == .references { return references[model.activeReferenceSlot]?.view as? DetailCanvas }
        if model.activePanel == .review && model.listMode { return nil }
        if model.activePanel == .selection && !model.selectionLargeEnabled { return nil }
        return details[model.activePanel]?.view as? DetailCanvas
    }
    func zoomActive(by factor: CGFloat) { primaryDetail()?.changeZoom(by: factor) }
    func resetActiveZoom() { primaryDetail()?.resetToFit() }
    private func scrollView(in panel: NSView) -> NSScrollView? {
        guard let window = panel.window, let content = window.contentView else { return nil }
        let rect = panel.convert(panel.bounds, to: nil)
        var found: [NSScrollView] = []
        func visit(_ view: NSView) {
            if let scroll = view as? NSScrollView, scroll.bounds.height > 100 {
                let r = scroll.convert(scroll.bounds, to: nil)
                if rect.contains(NSPoint(x: r.midX, y: r.midY)) { found.append(scroll) }
            }
            for child in view.subviews { visit(child) }
        }
        visit(content)
        return found.max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }
    func routeWheel(_ event: NSEvent) -> Bool {
        guard let model, model.session != nil, model.preview == nil, model.collectionEditor == nil,
              NSApp.modalWindow == nil, let panel = panels[model.activePanel]?.view,
              panel.window === event.window else { return false }
        var target: NSView?
        if model.activePanel == .references {
            target = references.values.compactMap(\.view).first { contains($0, event: event) } ?? primaryDetail()
        } else if let strip = filmstrips[model.activePanel]?.view, contains(strip, event: event) {
            target = strip
        } else { target = primaryDetail() ?? scrollView(in: panel) }
        if event.type == .magnify { target?.magnify(with: event) }
        else { target?.scrollWheel(with: event) }
        return true
    }
}

final class PanelMarkerView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct WorkspaceFocusFrame: ViewModifier {
    let panel: WorkspacePanel
    @ObservedObject var model: AppModel
    func body(content: Content) -> some View {
        content.background(WorkspacePanelMarker(panel: panel, router: model.inputRouter))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(model.activePanel == panel ? Color.lime.opacity(0.85) : Color.clear, lineWidth: 2).padding(2).allowsHitTesting(false))
    }
}

struct WorkspacePanelMarker: NSViewRepresentable {
    let panel: WorkspacePanel
    let router: WorkspaceInputRouter
    func makeNSView(context: Context) -> PanelMarkerView {
        let view = PanelMarkerView(); view.setAccessibilityElement(false)
        router.registerPanel(panel, view: view)
        return view
    }
    func updateNSView(_ view: PanelMarkerView, context: Context) { router.registerPanel(panel, view: view) }
}

struct ActivePanelBadge: View {
    let panel: WorkspacePanel
    @ObservedObject var model: AppModel
    var body: some View {
        if model.activePanel == panel {
            Text("활성").font(.system(size: 8, weight: .semibold)).foregroundStyle(Color.canvas)
                .padding(.horizontal, 6).padding(.vertical, 3).background(Color.lime).clipShape(Capsule())
        }
    }
}
