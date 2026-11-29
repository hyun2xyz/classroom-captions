import Foundation
import Security

enum TranslationProvider: String, Encodable {
    case offline, gemini
    case googleCloud = "google-cloud"
}

enum OfflineTranslationEngine: String, Encodable {
    case m2m100
    case hyMT2 = "hy-mt2"
}

enum GoogleKeys {
    private static let service = "io.github.hyun2xyz.classroom-captions"

    private static func query(service: String, account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    private static func read(_ query: [String: Any]) -> String? {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data, let key = String(data: data, encoding: .utf8),
              isValidFormat(key) else { return nil }
        return key
    }

    static func isValidFormat(_ key: String) -> Bool {
        key.utf8.count >= 20 && key.utf8.count <= 255 &&
            key.utf8.allSatisfy { (45...46).contains($0) || (48...57).contains($0) ||
                (65...90).contains($0) || $0 == 95 || (97...122).contains($0) }
    }

    static func saved(_ provider: TranslationProvider) -> String? {
        read(query(service: service, account: provider.rawValue))
    }

    static func save(_ key: String, for provider: TranslationProvider) -> Bool {
        var item = query(service: service, account: provider.rawValue)
        let data = Data(key.utf8)
        let updated = SecItemUpdate(item as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return true }
        guard updated == errSecItemNotFound else { return false }
        item[kSecValueData as String] = data
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

final class CaptionWorker {
    struct Event: Decodable {
        let event: String
        let source: String?
        let translation: String?
        let provider: String?
        let fallback: Bool?
        let translation_model: String?
        let local_fallback: Bool?
        let error: String?
        let asr_ms: Int?
        let mt_ms: Int?
    }

    private struct Options: Encodable {
        let provider: TranslationProvider
        let key: String?
        let direction: CaptionDirection
        let offlineEngine: OfflineTranslationEngine
    }

    private struct Segment: Encodable {
        let audio: Data
        let isFinal: Bool
    }

    static let runtime = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Classroom Captions", isDirectory: true)
    private static let hyPython = runtime.appendingPathComponent("venv-hy-mt2/bin/python")

    static var hyMT2Available: Bool {
        let files = FileManager.default
        return files.isExecutableFile(atPath: hyPython.path)
            && files.fileExists(atPath: runtime.appendingPathComponent("venv-hy-mt2/.ready").path)
            && files.fileExists(atPath: runtime.appendingPathComponent("models/hy-mt2-1.8b-4bit/model.safetensors").path)
    }

    private let process = Process()
    private let toWorker = Pipe()
    private let fromWorker = Pipe()
    private let writer = DispatchQueue(label: "classroom-captions.worker-input")
    private let reader = DispatchQueue(label: "classroom-captions.worker-output")
    private var incoming = Data()
    private var onEvent: ((Event) -> Void)?
    private var onExit: (() -> Void)?

    func start(provider: TranslationProvider, key: String?, direction: CaptionDirection,
               offlineEngine: OfflineTranslationEngine,
               onEvent: @escaping (Event) -> Void, onExit: @escaping () -> Void) throws {
        let python = offlineEngine == .hyMT2 && Self.hyMT2Available
            ? Self.hyPython : Self.runtime.appendingPathComponent("venv/bin/python")
        guard FileManager.default.isExecutableFile(atPath: python.path),
              let script = Bundle.main.url(forResource: "captions", withExtension: "py") else {
            throw CocoaError(.fileNoSuchFile)
        }
        self.onEvent = onEvent
        self.onExit = onExit
        process.executableURL = python
        process.arguments = ["-u", script.path, Self.runtime.path]
        process.standardOutput = fromWorker
        process.standardInput = toWorker
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.onExit?() }
        }
        let output = fromWorker.fileHandleForReading
        output.readabilityHandler = { [weak self] handle in
            let bytes = handle.availableData
            if !bytes.isEmpty { self?.reader.async { [weak self] in self?.receive(bytes) } }
        }
        try process.run()
        send(Options(provider: provider, key: key, direction: direction, offlineEngine: offlineEngine))
    }

    func transcribe(_ update: CaptionAudio) {
        send(Segment(audio: update.audio, isFinal: update.isFinal))
    }

    private func send<T: Encodable>(_ message: T) {
        writer.async { [weak self] in
            guard let self else { return }
            do {
                var line = try JSONEncoder().encode(message)
                line.append(10)
                try self.toWorker.fileHandleForWriting.write(contentsOf: line)
            } catch {
                DispatchQueue.main.async { [weak self] in self?.onExit?() }
            }
        }
    }

    private func receive(_ bytes: Data) {
        incoming.append(bytes)
        while let newline = incoming.firstIndex(of: 10) {
            let line = incoming[..<newline]
            if let event = try? JSONDecoder().decode(Event.self, from: Data(line)) {
                DispatchQueue.main.async { [weak self] in self?.onEvent?(event) }
            }
            incoming.removeSubrange(...newline)
        }
        if incoming.count > 1_000_000 { incoming.removeAll() }
    }

    func stop() {
        onEvent = nil
        onExit = nil
        fromWorker.fileHandleForReading.readabilityHandler = nil
        if process.isRunning { process.terminate() }
        try? fromWorker.fileHandleForReading.close()
        let input = toWorker.fileHandleForWriting
        writer.async { try? input.close() }
    }
}
