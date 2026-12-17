import SwiftUI

// MARK: - I due colori di Septem
//
// Septem nasce in bianco e nero. Puoi scegliere due colori (nell'installer o in Impostazioni › Aspetto):
//  • Principale: testi, icone e pulsanti di finestre e widget (di base bianco)
//  • Sfondo: sfondi di finestre e schede, ombre dei widget (di base nero)
// Il notch resta sempre nero, così sembra parte della fotocamera.
// I colori stanno in ~/Library/Application Support/Septem/theme.json (lo scrive anche l'installer).

enum Palette {
    struct Colors: Codable, Equatable {
        var ink: String
        var paper: String
        static let classic = Colors(ink: "#FFFFFF", paper: "#000000")
    }

    /// Coppie pronte, mostrate nell'installer e nelle impostazioni.
    static let presets: [(String, Colors)] = [
        (L("Bianco e nero"), .classic),
        (L("Carta"), Colors(ink: "#111111", paper: "#F4F1EA")),
        (L("Notte blu"), Colors(ink: "#9CC2FF", paper: "#0A1020")),
        (L("Menta"), Colors(ink: "#7CF2C2", paper: "#06130F")),
        (L("Lavanda"), Colors(ink: "#C9B6FF", paper: "#120E1E")),
        (L("Corallo"), Colors(ink: "#FF9E80", paper: "#1A0C08")),
        (L("Oro"), Colors(ink: "#F5D27A", paper: "#14110A")),
        (L("Rosa"), Colors(ink: "#FFB3D1", paper: "#1A0A12")),
    ]

    static let changed = Notification.Name("SeptemPaletteChanged")

    private(set) static var current: Colors = load()

    static var ink: Color { Color(hex: current.ink) }
    static var paper: Color { Color(hex: current.paper) }
    static var inkNS: NSColor { NSColor(ink) }
    static var paperNS: NSColor { NSColor(paper) }

    /// Lo sfondo è scuro? (decide se le finestre usano l'aspetto scuro o chiaro)
    static var paperIsDark: Bool { luminance(current.paper) < 0.5 }
    static var scheme: ColorScheme { paperIsDark ? .dark : .light }

    /// Colore per interruttori e pulsanti: il principale, ma se è quasi bianco
    /// (il pallino degli interruttori di macOS è bianco) uso un grigio che si vede.
    static var control: Color {
        let l = luminance(current.ink)
        return l > 0.85 ? Color(white: paperIsDark ? 0.62 : 0.3) : ink
    }

    static var url: URL { Storage.url("theme.json") }

    static func load() -> Colors {
        guard let d = try? Data(contentsOf: url), let c = try? JSONDecoder().decode(Colors.self, from: d) else { return .classic }
        return c
    }

    static func set(_ c: Colors) {
        guard c != current else { return }
        current = c
        if let d = try? JSONEncoder().encode(c) { try? d.write(to: url, options: .atomic) }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static func luminance(_ hex: String) -> Double {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255, g = Double((v >> 8) & 0xFF) / 255, b = Double(v & 0xFF) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }
}

/// Fa ridisegnare una vista quando cambiano i colori (i widget usano .id(palette.version)).
@MainActor
final class PaletteWatcher: ObservableObject {
    static let shared = PaletteWatcher()
    @Published private(set) var version = 0
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: Palette.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.version += 1 }
        }
    }
}

extension View {
    /// Finestre di Septem: sfondo, aspetto (chiaro/scuro) e colore dei controlli scelti da te.
    func septemWindowStyle() -> some View {
        self.modifier(SeptemWindowStyle())
    }
}

private struct SeptemWindowStyle: ViewModifier {
    @ObservedObject var palette = PaletteWatcher.shared
    func body(content: Content) -> some View {
        content
            .tint(Palette.control)
            .environment(\.colorScheme, Palette.scheme)
            .background(Palette.paper.ignoresSafeArea())
            .onChange(of: palette.version) { _, _ in }   // osservare basta a ridisegnare tinta e sfondo
    }
}
