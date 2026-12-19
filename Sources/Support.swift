import AppKit
import SwiftUI

// MARK: - Preferences

enum Prefs {
    static let showLessonInNotch = "showLessonInNotch"
    static let autoPause = "autoPauseAtLesson"
    static let peekTrack = "peekOnTrackChange"
    static let lessonPeeks = "lessonPeeks"
    static let chargingPeek = "chargingPeek"
    static let haptics = "haptics"
    static let menuBarCountdown = "menuBarCountdown"
    static let desktopWidget = "desktopWidget"
    static let visualizer = "visualizer"
    static let lastTab = "lastTab"
    static let lockScreen = "lockScreenNowPlaying"
    static let loginSetupDone = "loginSetupDone"
    static let claudeTab = "claudeTab"
    static let claudePeeks = "claudePeeks"
    static let claudeDetect = "claudeDetect"

    static func register() {
        UserDefaults.standard.register(defaults: [
            showLessonInNotch: true,
            autoPause: false,
            peekTrack: true,
            lessonPeeks: true,
            chargingPeek: true,
            haptics: true,
            menuBarCountdown: false,
            desktopWidget: true,
            visualizer: true,
            lastTab: "school",
            lockScreen: true,
            loginSetupDone: false,
            claudeTab: true,
            claudePeeks: true,
            claudeDetect: true,
        ])
    }

    static func bool(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
}

// MARK: - Storage (tiny JSON files in ~/Library/Application Support/Septem)

private let ioQueue = DispatchQueue(label: "septem.io", qos: .utility)

enum Storage {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Septem", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    /// Encodes on the caller, writes on a serial background queue (never blocks the UI).
    static func save<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        let target = url(name)
        ioQueue.async { try? data.write(to: target, options: .atomic) }
    }

    /// Append-only log: one JSON object per line. Writing a play costs a few bytes, not the whole history.
    static func appendLine<T: Encodable>(_ value: T, _ name: String) {
        guard var data = try? JSONEncoder().encode(value) else { return }
        data.append(0x0A)
        let target = url(name)
        ioQueue.async {
            if let handle = try? FileHandle(forWritingTo: target) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            } else {
                try? data.write(to: target, options: .atomic)
            }
        }
    }

    static func loadLines<T: Decodable>(_ type: T.Type, _ name: String) -> [T] {
        guard let text = try? String(contentsOf: url(name), encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        var out: [T] = []
        for line in text.split(separator: "\n") where !line.isEmpty {
            if let v = try? decoder.decode(T.self, from: Data(line.utf8)) { out.append(v) }
        }
        return out
    }
}

// MARK: - Theme

enum Theme {
    // Dipendono dal livello di grafica (Impostazioni › Personalizza › Grafica).
    static var spring: Animation { GraficaPrefs.attive.animazioni.spring }
    static var snappy: Animation { GraficaPrefs.attive.animazioni.snappy }
    static let spotifyGreen = Color(hex: "#1DB954")
    static var it: Locale { Lingua.locale }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }

    var hexString: String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .gray
        return String(format: "#%02X%02X%02X",
                      Int((ns.redComponent * 255).rounded()),
                      Int((ns.greenComponent * 255).rounded()),
                      Int((ns.blueComponent * 255).rounded()))
    }
}

// MARK: - Formatting

enum Fmt {
    static func hm(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    static func time(_ d: Date) -> String {
        d.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Theme.it))
    }

    static func weekday(_ d: Date) -> String {
        d.formatted(Date.FormatStyle().weekday(.wide).locale(Theme.it))
    }

    static func dayHeader(_ d: Date) -> String {
        d.formatted(Date.FormatStyle().weekday(.wide).day().month(.abbreviated).locale(Theme.it)).uppercased()
    }

    /// "23 min", "1 h 05 min"
    static func countdown(_ seconds: TimeInterval) -> String {
        let m = max(0, Int((seconds / 60).rounded(.up)))
        if m < 60 { return L("\(m) min") }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h) h" : L("\(h) h \(r) min")
    }

    /// Compact form for the notch wings: "23'", "1h05"
    static func compact(_ seconds: TimeInterval) -> String {
        let m = max(0, Int((seconds / 60).rounded(.up)))
        if m < 60 { return "\(m)'" }
        return "\(m / 60)h" + String(format: "%02d", m % 60)
    }

    static func clock(_ seconds: Double) -> String {
        let t = max(0, Int(seconds))
        return String(format: "%d:%02d", t / 60, t % 60)
    }

    static func listening(_ seconds: Double) -> String {
        let m = Int(seconds / 60)
        if m < 60 { return L("\(m) min") }
        return "\(m / 60) h \(m % 60) min"
    }

    /// "oggi 10:25", "domani 08:45", "giovedì 12:10"
    static func relativeDay(_ d: Date, now: Date = Date()) -> String {
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: now) { return L("oggi \(time(d))") }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(d, inSameDayAs: tomorrow) {
            return L("domani \(time(d))")
        }
        return L("\(weekday(d)) \(time(d))")
    }
}

// MARK: - Shared small views

/// Behind-window blur (real macOS vibrancy). Static content => composited by WindowServer, ~free.
struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blending
        v.state = .active
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.blendingMode = blending
    }
}

struct PressableStyle: ButtonStyle {
    var hoverFill: Color = .white.opacity(0.1)
    func makeBody(configuration: Configuration) -> some View {
        PressableBody(configuration: configuration, hoverFill: hoverFill)
    }

    private struct PressableBody: View {
        let configuration: ButtonStyleConfiguration
        let hoverFill: Color
        private let hoveringState = State<Bool>(initialValue: false)
        private var hovering: Bool { get { hoveringState.wrappedValue } nonmutating set { hoveringState.wrappedValue = newValue } }
        var body: some View {
            configuration.label
                .padding(6)
                .background(Circle().fill(hovering ? hoverFill : .clear))
                .scaleEffect(configuration.isPressed ? 0.86 : (hovering ? 1.06 : 1))
                .animation(Theme.snappy, value: configuration.isPressed)
                .animation(Theme.snappy, value: hovering)
                .onHover { hovering = $0 }
                .contentShape(Circle())
        }
    }
}


// MARK: - Logo di Septem (barra dei menu)

enum SeptemLogo {
    /// Il logo disegnato come immagine "template": macOS lo colora da solo (bianco o nero come le altre icone).
    static let menuBar: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let box = NSBezierPath(roundedRect: NSRect(x: 1.6, y: 2.1, width: 14.8, height: 14.3), xRadius: 4.2, yRadius: 4.2)
            box.lineWidth = 1.3
            box.stroke()
            // il "notch" in alto
            NSBezierPath(roundedRect: NSRect(x: 6.3, y: 1.2, width: 5.4, height: 2.6), xRadius: 1.3, yRadius: 1.3).fill()
            // il 7
            let seven = NSBezierPath()
            seven.move(to: NSPoint(x: 6.0, y: 7.0))
            seven.line(to: NSPoint(x: 12.0, y: 7.0))
            seven.line(to: NSPoint(x: 8.3, y: 13.8))
            seven.lineWidth = 1.6
            seven.lineCapStyle = .round
            seven.lineJoinStyle = .round
            seven.stroke()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Septem"
        return img
    }()
}
