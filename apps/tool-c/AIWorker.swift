import Foundation
import CoreGraphics

enum BackgroundModel: String, CaseIterable, Identifiable, Sendable {
    case classic = "classic"
    case birefnet = "birefnet-general"
    case bria = "bria-rmbg"
    case u2net = "u2net"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .classic: return "기존 방식 (1.8)"
        case .birefnet: return "BiRefNet"
        case .bria: return "BRIA RMBG 2.0 · 개인용"
        case .u2net: return "U²-Net"
        }
    }
}

final class AIWorker {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    init(model: BackgroundModel) throws {
        guard model != .classic, let resources = Bundle.main.resourceURL else { throw StudioError.message("AI 모델 경로를 찾지 못했습니다.") }
        let root = resources.appendingPathComponent("AI", isDirectory: true)
        let python = root.appendingPathComponent("runtime/bin/python3")
        let script = root.appendingPathComponent("model_worker.py")
        let modelURL = root.appendingPathComponent("models/\(model.rawValue).onnx")
        for (url, description) in [(python, "Python 실행 환경"), (script, "AI 실행 파일"), (modelURL, "AI 모델")] {
            guard FileManager.default.fileExists(atPath: url.path) else { throw StudioError.message("\(description)을 찾지 못했습니다: \(url.lastPathComponent)") }
        }
        process.executableURL = python
        process.arguments = [script.path, model.rawValue, modelURL.path]
        process.standardInput = input; process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        do { try check(readReply()) }
        catch { stop(); throw error }
    }
    private func readReply() throws -> [String: Any] {
        var line = Data()
        while true {
            let byte = output.fileHandleForReading.readData(ofLength: 1)
            if byte.isEmpty { throw StudioError.message("AI 모델 실행이 종료되었습니다. 여유 메모리를 확인하거나 다른 모델을 선택해 주세요.") }
            if byte[0] == 10 { break }
            line.append(byte)
            if line.count > 65536 { throw StudioError.message("AI 모델의 응답을 읽지 못했습니다.") }
        }
        guard let object = try JSONSerialization.jsonObject(with: line) as? [String: Any] else { throw StudioError.message("AI 모델 응답 형식이 올바르지 않습니다.") }
        return object
    }
    private func check(_ reply: [String: Any]) throws {
        if reply["ok"] as? Bool != true { throw StudioError.message(reply["error"] as? String ?? "AI 모델 처리에 실패했습니다.") }
    }
    func cutout(source: URL) throws -> CGImage {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("clipart-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let data = try JSONSerialization.data(withJSONObject: ["source": source.path, "target": temporary.path])
        try input.fileHandleForWriting.write(contentsOf: data + Data([10]))
        try check(readReply())
        return try ImageEngine.loadFull(temporary)
    }
    func stop() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate(); process.waitUntilExit() }
    }
    deinit { stop() }
}
