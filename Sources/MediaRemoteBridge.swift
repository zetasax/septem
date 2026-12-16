import AppKit

/// Legge "In riproduzione" di macOS tramite /usr/bin/perl + SeptemMedia.dylib (vedi Media/).
/// Un solo processo leggero che si sveglia solo quando cambia qualcosa.
final class MediaRemoteBridge: @unchecked Sendable {
    private var process: Process?
    private var buffer = Data()
    private var restarts = 0
    private var stopped = false
    private let queue = DispatchQueue(label: "septem.media")
    var onUpdate: (([String: Any]) -> Void)?
    var onFail: (() -> Void)?

    private static var resources: URL? { Bundle.main.resourceURL }
    private static var dylib: String? {
        guard let p = resources?.appendingPathComponent("SeptemMedia.dylib").path, FileManager.default.fileExists(atPath: p) else { return nil }
        return p
    }
    private static var script: String? {
        guard let p = resources?.appendingPathComponent("septem-media.pl").path, FileManager.default.fileExists(atPath: p) else { return nil }
        return p
    }
    static var available: Bool { dylib != nil && script != nil && FileManager.default.isExecutableFile(atPath: "/usr/bin/perl") }

    @discardableResult
    func start() -> Bool {
        guard Self.available, let lib = Self.dylib, let pl = Self.script else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [pl, lib, "septem_stream"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            guard !chunk.isEmpty else { return }
            self?.queue.async { self?.consume(chunk) }
        }
        p.terminationHandler = { [weak self] proc in
            out.fileHandleForReading.readabilityHandler = nil
            guard let self, !self.stopped else { return }
            self.restarts += 1
            if self.restarts > 3 || proc.terminationStatus != 0 && self.restarts > 1 {
                DispatchQueue.main.async { self.onFail?() }
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { self.start() }
        }
        do { try p.run() } catch { return false }
        process = p
        return true
    }

    func stop() {
        stopped = true
        process?.terminate()
        process = nil
    }

    private func consume(_ chunk: Data) {
        buffer.append(chunk)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer = Data(buffer[buffer.index(after: nl)...])
            guard let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            if obj["error"] != nil {
                DispatchQueue.main.async { self.onFail?() }
                continue
            }
            DispatchQueue.main.async { self.onUpdate?(obj) }
        }
    }

    /// play | pause | toggle | next | previous | seek
    static func send(_ command: String, _ arg: String = "") {
        guard available, let lib = dylib, let pl = script else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [pl, lib, "septem_send"]
        var env = ProcessInfo.processInfo.environment
        env["SEPTEM_CMD"] = command
        env["SEPTEM_ARG"] = arg
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}
