import SwiftUI
import AppKit

struct CoverInspector: View {
    @ObservedObject var session: CoverEditorSession
    @State private var tab = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("편집 도구", selection: $tab) { Text("레이어").tag(0); Text("디자인").tag(1) }.pickerStyle(.segmented)
            if tab == 0 { layers } else { design }
        }.font(.system(size: 12)).padding(14)
        .onChange(of: session.settings.coverDesign) { _, _ in session.refreshDesign() }
        .onChange(of: session.settings.coverTitle) { _, _ in session.refreshDesign() }
        .onChange(of: session.settings.palette) { _, _ in session.refreshDesign() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in session.refreshLibrary() }
    }
    private var layers: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("위쪽 레이어가 맨 위에 표시됩니다.").font(.system(size: 11, weight: .semibold))
            Text("목록을 드래그하거나 ▲·▼로 한 단계씩 이동하세요.").font(.system(size: 10)).foregroundStyle(.secondary)
            if let p = session.placements.first(where: { $0.id == session.selected }) {
                Text(name(p)).font(.system(size: 11, weight: .semibold)).lineLimit(2).truncationMode(.middle)
                HStack {
                    Button("▲ 위로") { session.moveLayer(1) }.disabled(session.placements.last?.id == p.id)
                    Button("▼ 아래로") { session.moveLayer(-1) }.disabled(session.placements.first?.id == p.id)
                    Spacer()
                }
                HStack { Button("맨 위") { session.reorder(front: true) }; Button("맨 아래") { session.reorder(front: false) } }
                HStack { Text("크기 \(Int(p.scale * 100))%"); Slider(value: value(p, \.scale), in: 0.04...0.8) }
                HStack { Text("회전 \(Int(p.rotation))°"); Slider(value: value(p, \.rotation), in: -180...180, step: 1) }
            }
            Divider()
            List {
                ForEach(Array(session.placements.reversed())) { p in
                    HStack(spacing: 6) {
                        Toggle("표시: \(name(p))", isOn: value(p, \.visible)).labelsHidden()
                        Button { session.selected = p.id } label: {
                            HStack(spacing: 7) {
                                if let image = session.scene.images[p.filename] { Image(nsImage: NSImage(cgImage: image, size: .zero)).resizable().scaledToFit().frame(width: 35, height: 35) }
                                Text(name(p)).lineLimit(2).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                            }.padding(5).background(session.selected == p.id ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 6))
                        }.buttonStyle(.plain)
                    }.font(.system(size: 10)).listRowInsets(EdgeInsets(top: 2, leading: 1, bottom: 2, trailing: 1))
                }.onMove { session.reorderRows(from: $0, to: $1) }
            }.listStyle(.plain)
            Label("배경 · 가장 아래에 고정", systemImage: "lock.fill").font(.system(size: 10)).foregroundStyle(.secondary)
            Button("배경·폰트·박스 선택 →") { tab = 1 }
        }
    }
    private var design: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                Text("스타일 프리셋").font(.headline)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(["스윗", "헤리티지", "에디토리얼", "미니멀"], id: \.self) { label in Button(label) { applyPreset(label) }.frame(maxWidth: .infinity) }
                }
                Text("타이틀").font(.headline)
                TextField("+50 illust clipart", text: $session.settings.coverTitle, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(1...3)
                Picker("폰트 / 제목 이미지", selection: fontSelection) {
                    ForEach(fontChoices) { choice in Text(choice.label).tag(choice.id) }
                }.pickerStyle(.menu)
                HStack { Text("글자 크기"); Slider(value: $session.settings.coverDesign.fontScale, in: 0.5...1.6, step: 0.05) }
                    .disabled(!session.settings.coverDesign.titleImage.isEmpty)
                Toggle("파일 수·규격 표시", isOn: $session.settings.coverDesign.showDetails)
                HStack {
                    Button("폰트·제목 폴더 열기", systemImage: "folder") { NSWorkspace.shared.open(DesignLibrary.fonts) }
                    Spacer()
                }
                Text("Fonts에 TTF·OTF 폰트 또는 완성된 제목 PNG/JPG를 넣으세요.").font(.system(size: 10)).foregroundStyle(.secondary)
                Divider()
                Text("타이틀 박스").font(.headline)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(CoverArtwork.boxes, id: \.0) { style, label in
                        Button {
                            session.settings.coverDesign.boxStyle = style
                        } label: {
                            Text(label).frame(maxWidth: .infinity).padding(.vertical, 7)
                                .background(session.settings.coverDesign.boxStyle == style ? Color.accentColor.opacity(0.15) : Color.gray.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                        }.buttonStyle(.plain)
                    }
                }
                Picker("포인트 색상", selection: $session.settings.palette) { Text("로즈").tag("rose"); Text("세이지").tag("sage"); Text("블루").tag("blue") }
                Divider()
                Text("배경").font(.headline)
                Picker("배경 선택", selection: backgroundSelection) {
                    ForEach(backgroundChoices) { choice in Text(choice.label).tag(choice.id) }
                }.pickerStyle(.menu)
                if !session.settings.coverDesign.backgroundImage.isEmpty {
                    FilePreview(url: URL(fileURLWithPath: session.settings.coverDesign.backgroundImage), maxSize: 320).frame(height: 75).frame(maxWidth: .infinity).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                }
                Button("배경 이미지 폴더 열기", systemImage: "folder") { NSWorkspace.shared.open(DesignLibrary.backgrounds) }
                Text("Backgrounds에 PNG·JPG·WEBP 등을 넣으면 목록에서 선택할 수 있습니다.").font(.system(size: 10)).foregroundStyle(.secondary)
                Divider()
                Button("소재 목록 새로고침", systemImage: "arrow.clockwise") { session.refreshLibrary() }
                Text(DesignLibrary.root.path).font(.system(size: 9)).foregroundStyle(.secondary).textSelection(.enabled)
            }.padding(.vertical, 2)
        }
    }
    private var fontID: String {
        let d = session.settings.coverDesign
        if !d.titleImage.isEmpty { return "image:" + d.titleImage }
        if !d.fontFile.isEmpty { return "font:" + d.fontFile + "|" + d.fontName }
        return "system:" + d.fontName
    }
    private var fontChoices: [DesignChoice] {
        if session.fonts.contains(where: { $0.id == fontID }) { return session.fonts }
        if !session.settings.coverDesign.fontFile.isEmpty, let i = session.fonts.firstIndex(where: { $0.id.hasSuffix("|" + session.settings.coverDesign.fontName) }) {
            var choices = session.fonts; choices[i] = DesignChoice(id: fontID, label: choices[i].label); return choices
        }
        return session.fonts + [DesignChoice(id: fontID, label: "저장된 선택 · " + session.settings.coverDesign.fontName)]
    }
    private var fontSelection: Binding<String> {
        Binding(get: { fontID }, set: { id in
            var d = session.settings.coverDesign; d.titleImage = ""; d.fontFile = ""
            if id.hasPrefix("image:") { d.titleImage = String(id.dropFirst(6)) }
            else if id.hasPrefix("font:"), let split = id.lastIndex(of: "|") { d.fontFile = String(id[id.index(id.startIndex, offsetBy: 5)..<split]); d.fontName = String(id[id.index(after: split)...]) }
            else { d.fontName = String(id.dropFirst(7)) }
            session.settings.coverDesign = d
        })
    }
    private var backgroundID: String { session.settings.coverDesign.backgroundImage.isEmpty ? session.settings.coverDesign.backgroundStyle : "image:" + session.settings.coverDesign.backgroundImage }
    private var backgroundChoices: [DesignChoice] {
        session.backgrounds.contains(where: { $0.id == backgroundID }) ? session.backgrounds : session.backgrounds + [DesignChoice(id: backgroundID, label: "저장된 배경 이미지")]
    }
    private var backgroundSelection: Binding<String> {
        Binding(get: { backgroundID }, set: { id in
            if id.hasPrefix("image:") { session.settings.coverDesign.backgroundImage = String(id.dropFirst(6)) }
            else { session.settings.coverDesign.backgroundImage = ""; session.settings.coverDesign.backgroundStyle = id }
        })
    }
    private func applyPreset(_ label: String) {
        var d = session.settings.coverDesign; d.titleImage = ""; d.fontFile = ""; d.backgroundImage = ""
        switch label {
        case "헤리티지": d.fontName = "SnellRoundhand"; d.boxStyle = "oval"; d.backgroundStyle = "tartan"; session.settings.palette = "sage"
        case "에디토리얼": d.fontName = "Didot"; d.boxStyle = "arch"; d.backgroundStyle = "paper"; session.settings.palette = "blue"
        case "미니멀": d.fontName = "AvenirNext-DemiBold"; d.boxStyle = "none"; d.backgroundStyle = "white"; session.settings.palette = "sage"
        default: d.fontName = "Baskerville"; d.boxStyle = "scallop"; d.backgroundStyle = "gingham"; session.settings.palette = "rose"
        }
        session.settings.coverDesign = d
    }
    private func name(_ p: CoverPlacement) -> String { p.filename == CoverArtwork.titleID ? "타이틀 + 박스" : p.filename }
    private func value<T>(_ p: CoverPlacement, _ path: WritableKeyPath<CoverPlacement, T>) -> Binding<T> {
        Binding(get: { (session.placements.first { $0.id == p.id } ?? p)[keyPath: path] }, set: { v in
            guard var p = session.placements.first(where: { $0.id == p.id }) else { return }
            p[keyPath: path] = v; session.update(p)
        })
    }
}
