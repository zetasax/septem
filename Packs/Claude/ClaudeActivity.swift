import AppKit
import Darwin
import CoreServices

/// Capisce se Claude sta lavorando senza chiedere niente a Claude e senza permessi:
/// quando Claude risponde o esegue una task, l'app sul Mac riceve e disegna continuamente
/// (la CPU dei suoi processi sale e resta su). Septem misura solo quella, ogni 3 secondi,
/// e solo mentre l'app Claude è aperta. Zero token.
@MainActor
final class ClaudeActivity {
    static let shared = ClaudeActivity()

    /// (sta lavorando, da quando, quando si è fermato)
    var onChange: ((Bool, Date?, Date?) -> Void)?

    private(set) var working = false
    private(set) var since: Date?
    private(set) var endedAt: Date?

    private var timer: Timer?
    private var pids: [pid_t] = []
    private var pidsAt = Date.distantPast
    private var lastCPU: UInt64 = 0
    private var lastAt = Date()
    private var hot = 0
    private var cold = 0
    private var smooth = 0.0
    /// Claude è aperto ma fermo da un po': controllo ogni 8 secondi invece di 3 (meno batteria).
    private var slow = false
    private lazy var timebase: (Double) = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return Double(tb.numer) / Double(tb.denom)
    }()

    // Soglie (tarate con la modalità diagnostica)
    static var threshold: Double {
        let v = UserDefaults.standard.double(forKey: "claudeCPUThreshold")
        return v > 0 ? v : 12
    }
    private let hotNeeded = 3        // ~9 s sopra soglia → sta lavorando
    private let coldNeeded = 7       // ~21 s sotto soglia → si è fermato

    func setRunning(_ running: Bool) {
        if running && UserDefaults.standard.bool(forKey: Prefs.claudeDetect) {
            guard timer == nil else { return }
            pids = []; pidsAt = .distantPast; lastCPU = 0; hot = 0; cold = 0; smooth = 0
            setInterval(3)
            probeStart()
        } else {
            timer?.invalidate()
            timer = nil
            probeStop()
            if working { finish() }
        }
    }

    private func setInterval(_ seconds: TimeInterval) {
        timer?.invalidate()
        let t = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = seconds / 3
        RunLoop.main.add(t, forMode: .common)
        timer = t
        slow = seconds > 3
    }

    private func tick() {
        let now = Date()
        if now.timeIntervalSince(pidsAt) > (slow ? 60 : 20) || pids.isEmpty {
            pids = Self.claudePIDs()
            pidsAt = now
        }
        let cpu = pids.reduce(UInt64(0)) { $0 + Self.cpuTime($1) }
        let dt = now.timeIntervalSince(lastAt)
        defer { lastCPU = cpu; lastAt = now }
        guard lastCPU > 0, dt > 0.5, cpu >= lastCPU else { return }
        let pct = Double(cpu - lastCPU) * timebase / 1e9 / dt * 100
        smooth = smooth * 0.4 + pct * 0.6

        // Se stai usando tu Claude (scrivi, scorri) non conta: è la tua attività, non la sua.
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ClaudeMonitor.bundleID
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let userBusy = front && idle < 2.5

        if smooth > Self.threshold && !userBusy {
            hot += 1; cold = 0
        } else if smooth <= Self.threshold * 0.6 {
            cold += 1; hot = max(0, hot - 1)
        }
        if !working && hot >= hotNeeded {
            working = true
            since = now.addingTimeInterval(-Double(hotNeeded) * 3)
            endedAt = nil
            onChange?(true, since, nil)
        } else if working && cold >= coldNeeded {
            finish(at: now.addingTimeInterval(-Double(coldNeeded) * 3))
        }
        // Calma da circa un minuto: rallento. Appena la CPU di Claude risale torno a 3 secondi.
        if !working && !slow && cold >= 20 {
            setInterval(8)
        } else if slow && smooth > Self.threshold * 0.6 {
            setInterval(3)
        }
        probeLog(pct: pct, front: front, idle: idle)
    }

    private func finish(at date: Date = Date()) {
        working = false
        endedAt = date
        onChange?(false, since, endedAt)
    }

    // MARK: Processi di Claude (app + aiutanti Electron)

    private static func claudePIDs() -> [pid_t] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var buf = [pid_t](repeating: 0, count: Int(n) + 32)
        let count = buf.withUnsafeMutableBufferPointer { proc_listallpids($0.baseAddress, Int32($0.count * MemoryLayout<pid_t>.size)) }
        var out: [pid_t] = []
        var path = [CChar](repeating: 0, count: 4096)
        for pid in buf.prefix(Int(max(0, count))) where pid > 0 {
            let len = proc_pidpath(pid, &path, UInt32(path.count))
            guard len > 0 else { continue }
            let p = String(cString: path)
            if p.contains("/Claude.app/Contents/") { out.append(pid) }
        }
        return out
    }

    private static func cpuTime(_ pid: pid_t) -> UInt64 {
        var info = rusage_info_v2()
        let r = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        return r == 0 ? info.ri_user_time + info.ri_system_time : 0
    }

    // MARK: Modalità diagnostica (solo se esiste il file "claude-probe.on" nella cartella del progetto)

    private var probeURL: URL?
    private var probeStream: FSEventStreamRef?
    private var probeCounts: [String: Int] = [:]

    private func probeStart() {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Computer Science/Septem")
        guard FileManager.default.fileExists(atPath: dir.appendingPathComponent("claude-probe.on").path) else { return }
        probeURL = dir.appendingPathComponent("claude-probe.log")
        let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Claude").path
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let cb: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let me = Unmanaged<ClaudeActivity>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self)
            var keys: [String] = []
            for i in 0..<count {
                guard let p = list[i] as? String, let r = p.range(of: "/Application Support/Claude/") else { continue }
                let rest = p[r.upperBound...].split(separator: "/").prefix(2).joined(separator: "/")
                keys.append(rest.isEmpty ? "." : rest)
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { keys.forEach { me.probeCounts[$0, default: 0] += 1 } } }
        }
        if let s = FSEventStreamCreate(nil, cb, &ctx, [support] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0,
                                       FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents)) {
            FSEventStreamSetDispatchQueue(s, .main)
            FSEventStreamStart(s)
            probeStream = s
        }
        probeWrite("# start \(Date()) threshold=\(Self.threshold)")
    }

    private func probeStop() {
        if let s = probeStream { FSEventStreamStop(s); FSEventStreamInvalidate(s); FSEventStreamRelease(s) }
        probeStream = nil
        probeURL = nil
    }

    private func probeLog(pct: Double, front: Bool, idle: Double) {
        guard probeURL != nil else { return }
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        let files = probeCounts.sorted { $0.value > $1.value }.prefix(4).map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        probeCounts = [:]
        probeWrite(String(format: "%@ cpu=%.1f smooth=%.1f front=%d idle=%.0f hot=%d cold=%d working=%d pids=%d %@",
                          f.string(from: Date()), pct, smooth, front ? 1 : 0, idle, hot, cold, working ? 1 : 0, pids.count, files))
    }

    private func probeWrite(_ line: String) {
        guard let url = probeURL, let d = (line + "\n").data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: url) { _ = try? h.seekToEnd(); try? h.write(contentsOf: d); try? h.close() }
        else { try? d.write(to: url) }
    }
}
