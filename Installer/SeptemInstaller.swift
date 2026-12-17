// L'installer di Septem. Lo compila install.sh al momento (swiftc, niente Xcode) e lo apre:
//   SeptemInstaller <cartella scaricata> <cartella di destinazione>
// Fa scegliere i moduli e i colori, poi copia solo i moduli scelti e lancia build.sh mostrando l'avanzamento.
// Niente password di amministratore: tutto resta nella tua cartella utente.
import SwiftUI
import AppKit

// MARK: - Moduli (gli stessi numeri di Estimate in SettingsWindow.swift)

struct Module: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let group: String
    let kb: Int
    let energy: Double
    var requires: [String] = []
}

// MARK: - Lingua (italiano / English)

var installerEnglish: Bool = !(Locale.preferredLanguages.first?.lowercased() ?? "it").hasPrefix("it")

func T(_ s: String) -> String { installerEnglish ? (installerEN[s] ?? s) : s }

/// Salva la lingua scelta anche per Septem, così l'app si apre già nella lingua giusta.
func saveInstallerLanguage() {
    let d = UserDefaults(suiteName: "local.personal.septem")
    d?.set(installerEnglish ? "en" : "it", forKey: "lingua")
    d?.set([installerEnglish ? "en" : "it"], forKey: "AppleLanguages")
}

let installerEN: [String: String] = [
    "Orario e lezioni": "Timetable and lessons",
    "Lezione in corso e countdown nel notch, avvisi, widget orario": "Current lesson and countdown in the notch, alerts, timetable widget",
    "Scuola": "School",
    "Compiti": "Tasks",
    "Lista dei compiti nel notch": "Your task list in the notch",
    "Timer di studio nel notch, con pause e minuti studiati": "Study timer in the notch, with breaks and minutes studied",
    "Scadenze automatiche, widget e schermata di blocco": "Automatic deadlines, widget and lock screen",
    "Archivio della scuola": "School archive",
    "Appunti e foto della tua scuola su septemib.it": "Notes and photos from your school on septemib.it",
    "Browser leggero con due pagine: Normale e Privata": "Lightweight browser with two pages: Normal and Private",
    "Spazi, preferiti, barra comandi, schermo diviso, anteprime, ritocchi": "Spaces, favourites, command bar, split view, previews, tweaks",
    "Claude nel notch": "Claude in the notch",
    "Timer, passaggi e avvisi quando Claude lavora (zero token)": "Timer, steps and alerts while Claude works (zero tokens)",
    "Sviluppo": "Development",
    "Claude aggiorna il notch anche quando lavora nel cloud": "Claude updates the notch even when it works in the cloud",
    "GitHub nel notch": "GitHub in the notch",
    "Repository recenti, build delle Actions e notifiche": "Recent repositories, Actions builds and notifications",
    "Studente IB": "IB student",
    "Personalizza": "Customise",
    "Orario, compiti, Focus, ManageBac, archivio e un browser leggero.": "Timetable, tasks, Focus, ManageBac, archive and a lightweight browser.",
    "Claude e GitHub nel notch e un browser completo per lavorare.": "Claude and GitHub in the notch and a full browser to work in.",
    "Scegli tu, funzione per funzione.": "You choose, feature by feature.",
    "Bianco e nero": "Black & white",
    "Carta": "Paper",
    "Notte blu": "Blue night",
    "Menta": "Mint",
    "Lavanda": "Lavender",
    "Corallo": "Coral",
    "Oro": "Gold",
    "Rosa": "Pink",
    "Preparo i file…": "Preparing the files…",
    "Minimo": "Minimal",
    "Molto basso": "Very low",
    "Basso": "Low",
    "Medio": "Medium",
    "Compilo Septem con i tuoi moduli…": "Building Septem with your modules…",
    "Installo": "Installing",
    "Installo in ~/Applications…": "Installing in ~/Applications…",
    "Avvio": "Launch",
    "Apro Septem…": "Opening Septem…",
    "Compilo": "Building",
    "Il notch del tuo Mac, a modo tuo.": "Your Mac's notch, your way.",
    "Inizia": "Start",
    "Niente password: Septem resta nella tua cartella utente.": "No password: Septem stays in your user folder.",
    "Workspaces consuma solo quando è aperto": "Workspaces only uses power while open",
    "Che Septem vuoi?": "Which Septem do you want?",
    "Il Core (notch, musica, statistiche, schermata di blocco) c'è sempre. Il resto lo scegli tu.": "The Core (notch, music, stats, lock screen) is always there. You choose the rest.",
    "Indietro": "Back",
    "Scegli le funzioni": "Choose the features",
    "Avanti": "Next",
    "Tutte le funzioni, una per una": "Every feature, one by one",
    "Vedi subito peso e batteria": "See size and battery right away",
    "Accendi solo quello che ti serve: il resto non finisce neanche sul tuo Mac.": "Turn on only what you need: the rest doesn't even end up on your Mac.",
    "Notch, musica da qualsiasi app, statistiche, schermata di blocco, aggiornamenti": "Notch, music from any app, stats, lock screen, updates",
    "I tuoi colori": "Your colours",
    "Septem nasce in bianco e nero. Scegli due colori per finestre, pulsanti e widget.": "Septem is black and white at heart. Pick two colours for windows, buttons and widgets.",
    "Principale": "Main",
    "Sfondo": "Background",
    "Il notch resta sempre nero, così sembra parte della fotocamera.": "The notch always stays black, so it looks like part of the camera.",
    "Li puoi cambiare quando vuoi da Septem › Impostazioni › Personalizza.": "You can change them any time in Septem › Settings › Customise.",
    "Installa Septem": "Install Septem",
    "finisce tra 12 min · aula 3": "ends in 12 min · room 3",
    "Apri": "Open",
    "Qualcosa è andato storto": "Something went wrong",
    "Installo Septem": "Installing Septem",
    "Nascondi dettagli": "Hide details",
    "Mostra dettagli": "Show details",
    "Chiudi": "Close",
    "Riprova": "Try again",
    "Septem è pronto": "Septem is ready",
    "Passa il mouse sul notch per aprirlo. Lo trovi anche nella barra dei menu.": "Hover over the notch to open it. You'll also find it in the menu bar.",
]

let coreKB = 3_400
var modules: [Module] { [
    Module(id: "orario", title: T("Orario e lezioni"), detail: T("Lezione in corso e countdown nel notch, avvisi, widget orario"), symbol: "calendar", group: "Scuola", kb: 260, energy: 0.4),
    Module(id: "compiti", title: T("Compiti"), detail: T("Lista dei compiti nel notch"), symbol: "checklist", group: "Scuola", kb: 90, energy: 0),
    Module(id: "focus", title: "Focus", detail: T("Timer di studio nel notch, con pause e minuti studiati"), symbol: "timer", group: "Scuola", kb: 120, energy: 0.05),
    Module(id: "managebac", title: "ManageBac", detail: T("Scadenze automatiche, widget e schermata di blocco"), symbol: "tray.full.fill", group: "Scuola", kb: 520, energy: 0.3),
    Module(id: "archivio", title: T("Archivio della scuola"), detail: T("Appunti e foto della tua scuola su septemib.it"), symbol: "books.vertical.fill", group: "Scuola", kb: 110, energy: 0),
    Module(id: "workspaces", title: "Workspaces", detail: T("Browser leggero con due pagine: Normale e Privata"), symbol: "rectangle.split.2x1.fill", group: "Browser", kb: 980, energy: 0),
    Module(id: "workspacespro", title: "Workspaces Pro", detail: T("Spazi, preferiti, barra comandi, schermo diviso, anteprime, ritocchi"), symbol: "square.stack.3d.up.fill", group: "Browser", kb: 1_300, energy: 0.3, requires: ["workspaces"]),
    Module(id: "claude", title: T("Claude nel notch"), detail: T("Timer, passaggi e avvisi quando Claude lavora (zero token)"), symbol: "sparkles", group: "Sviluppo", kb: 650, energy: 1.0),
    Module(id: "mcp", title: "Septem MCP", detail: T("Claude aggiorna il notch anche quando lavora nel cloud"), symbol: "point.3.connected.trianglepath.dotted", group: "Sviluppo", kb: 300, energy: 0.2, requires: ["claude"]),
    Module(id: "github", title: T("GitHub nel notch"), detail: T("Repository recenti, build delle Actions e notifiche"), symbol: "arrow.triangle.branch", group: "Sviluppo", kb: 240, energy: 0.15),
] }

enum Preset: String, CaseIterable, Identifiable {
    case studente, developer, custom
    var id: String { rawValue }
    var title: String { switch self { case .studente: return T("Studente IB"); case .developer: return "Developer"; case .custom: return T("Personalizza") } }
    var symbol: String { switch self { case .studente: return "graduationcap.fill"; case .developer: return "chevron.left.forwardslash.chevron.right"; case .custom: return "slider.horizontal.3" } }
    var tagline: String {
        switch self {
        case .studente: return T("Orario, compiti, Focus, ManageBac, archivio e un browser leggero.")
        case .developer: return T("Claude e GitHub nel notch e un browser completo per lavorare.")
        case .custom: return T("Scegli tu, funzione per funzione.")
        }
    }
    var ids: Set<String> {
        switch self {
        case .studente: return ["orario", "compiti", "focus", "managebac", "archivio", "workspaces"]
        case .developer: return ["claude", "mcp", "github", "workspaces", "workspacespro"]
        case .custom: return ["orario", "compiti", "workspaces"]
        }
    }
}

var colorPresets: [(String, String, String)] { [
    (T("Bianco e nero"), "#FFFFFF", "#000000"),
    (T("Carta"), "#111111", "#F4F1EA"),
    (T("Notte blu"), "#9CC2FF", "#0A1020"),
    (T("Menta"), "#7CF2C2", "#06130F"),
    (T("Lavanda"), "#C9B6FF", "#120E1E"),
    (T("Corallo"), "#FF9E80", "#1A0C08"),
    (T("Oro"), "#F5D27A", "#14110A"),
    (T("Rosa"), "#FFB3D1", "#1A0A12"),
] }

// MARK: - Stato

@MainActor
final class Installer: ObservableObject {
    static let shared = Installer()

    enum Step: Int { case intro, choose, custom, colors, install, done, failed }

    @Published var step: Step = .intro
    @Published var preset: Preset = .studente
    @Published var chosen: Set<String> = Preset.studente.ids
    @Published var ink = "#FFFFFF"
    @Published var paper = "#000000"
    @Published var introPhase = 0
    @Published var progress: Double = 0
    @Published var status = T("Preparo i file…")
    @Published var log: [String] = []
    @Published var showLog = false
    @Published var finalSize = ""

    let src: String
    let dest: String
    private var process: Process?
    private var creep: Timer?

    init() {
        let a = CommandLine.arguments
        src = a.count > 1 ? a[1] : ""
        dest = a.count > 2 ? a[2] : (NSHomeDirectory() + "/Library/Application Support/Septem/src")
        // Se esistono già dei colori salvati, riparto da quelli.
        if let d = try? Data(contentsOf: URL(fileURLWithPath: themePath)),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: String] {
            ink = o["ink"] ?? ink
            paper = o["paper"] ?? paper
        }
    }

    var support: String { NSHomeDirectory() + "/Library/Application Support/Septem" }
    var themePath: String { support + "/theme.json" }

    var inkColor: Color { Color(hex: ink) }
    var paperColor: Color { Color(hex: paper) }
    var paperIsDark: Bool { luminance(paper) < 0.5 }

    /// I moduli scelti più quelli che servono a loro.
    var closed: Set<String> {
        var s = chosen
        for m in modules where s.contains(m.id) { s.formUnion(m.requires) }
        return s
    }

    var sizeKB: Int { coreKB + modules.filter { closed.contains($0.id) }.reduce(0) { $0 + $1.kb } }
    var sizeMB: Double { Double(sizeKB) / 1024 }
    var energyScore: Double { 1 + modules.filter { closed.contains($0.id) }.reduce(0) { $0 + $1.energy } }
    var energyText: String {
        switch energyScore {
        case ..<1.5: return T("Minimo")
        case ..<2.2: return T("Molto basso")
        case ..<3: return T("Basso")
        default: return T("Medio")
        }
    }
    /// 1…5 tacche
    var energyBars: Int { min(5, max(1, Int((energyScore - 0.6) * 1.6))) }

    func pick(_ p: Preset) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
            preset = p
            if p != .custom { chosen = p.ids }
        }
    }

    func toggle(_ m: Module) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            if closed.contains(m.id) {
                chosen.remove(m.id)
                for other in modules where other.requires.contains(m.id) { chosen.remove(other.id) }
            } else {
                chosen.insert(m.id)
                chosen.formUnion(m.requires)
            }
            preset = .custom
        }
    }

    func go(_ s: Step) {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) { step = s }
    }

    // MARK: Installazione

    func install() {
        saveInstallerLanguage()
        go(.install)
        progress = 0.03
        status = T("Preparo i file…")
        log = []
        DispatchQueue.global(qos: .userInitiated).async { [src, dest, support, themePath, closed, ink, paper] in
            let error = Installer.prepare(src: src, dest: dest, support: support, themePath: themePath,
                                          modules: closed, ink: ink, paper: paper)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let error { self.fail(error) } else { self.build() }
                }
            }
        }
    }

    /// Copia solo i moduli scelti, salva la scelta e i colori.
    nonisolated static func prepare(src: String, dest: String, support: String, themePath: String,
                                    modules chosen: Set<String>, ink: String, paper: String) -> String? {
        let fm = FileManager.default
        do {
            try fm.createDirectory(atPath: support, withIntermediateDirectories: true)
            let order = modules.map(\.id).filter { chosen.contains($0) }
            try (order.joined(separator: " ") + "\n").write(toFile: support + "/packs", atomically: true, encoding: .utf8)
            let theme = try JSONSerialization.data(withJSONObject: ["ink": ink, "paper": paper])
            try theme.write(to: URL(fileURLWithPath: themePath), options: .atomic)
            guard !src.isEmpty, src != dest else { return nil }
            // i moduli non scelti e le immagini del README non servono
            let packs = src + "/Packs"
            for name in (try? fm.contentsOfDirectory(atPath: packs)) ?? [] where !chosen.contains(name.lowercased()) {
                try? fm.removeItem(atPath: packs + "/" + name)
            }
            try? fm.removeItem(atPath: src + "/docs")
            // un orario personale messo a mano resta
            if fm.fileExists(atPath: dest + "/timetable.json"), !fm.fileExists(atPath: src + "/timetable.json") {
                try? fm.copyItem(atPath: dest + "/timetable.json", toPath: src + "/timetable.json")
            }
            if fm.fileExists(atPath: dest) { try fm.removeItem(atPath: dest) }
            try fm.createDirectory(atPath: (dest as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try fm.moveItem(atPath: src, toPath: dest)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func build() {
        status = T("Compilo Septem con i tuoi moduli…")
        progress = 0.08
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["build.sh"]
        p.currentDirectoryURL = URL(fileURLWithPath: dest)
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            guard !d.isEmpty, let s = String(data: d, encoding: .utf8) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.read(s) } }
        }
        p.terminationHandler = { proc in
            let code = proc.terminationStatus
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    pipe.fileHandleForReading.readabilityHandler = nil
                    self.creep?.invalidate()
                    if code == 0 { self.finish() } else { self.fail(installerEnglish ? "The build didn't succeed (code \(code))." : "La compilazione non è andata a buon fine (codice \(code)).") }
                }
            }
        }
        // la compilazione non dice a che punto è: la barra avanza piano verso l'85%
        creep = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            MainActor.assumeIsolated {
                let s = Installer.shared
                if s.progress < 0.85 { s.progress += (0.86 - s.progress) * 0.012 }
            }
        }
        do { try p.run(); process = p } catch { fail(error.localizedDescription) }
    }

    private func read(_ chunk: String) {
        for line in chunk.split(separator: "\n").map(String.init) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            log.append(line)
            if log.count > 400 { log.removeFirst(log.count - 400) }
            if line.contains(T("Installo")) { status = T("Installo in ~/Applications…"); withAnimation { progress = max(progress, 0.9) } }
            else if line.contains(T("Avvio")) { status = T("Apro Septem…"); withAnimation { progress = max(progress, 0.96) } }
            else if line.contains(T("Compilo")) { status = T("Compilo Septem con i tuoi moduli…") }
        }
    }

    private func finish() {
        withAnimation(.easeOut(duration: 0.4)) { progress = 1 }
        let app = NSHomeDirectory() + "/Applications/Septem.app"
        finalSize = Installer.folderSize(app).map { String(format: "%.1f MB", Double($0) / 1_048_576).replacingOccurrences(of: ".", with: ",") } ?? ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { self.go(.done) } }
    }

    private func fail(_ why: String) {
        status = why
        showLog = true
        go(.failed)
    }

    nonisolated static func folderSize(_ path: String) -> Int? {
        guard let e = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return nil }
        var total = 0
        for case let u as URL in e {
            total += (try? u.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0
        }
        return total > 0 ? total : nil
    }
}

func luminance(_ hex: String) -> Double {
    var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.hasPrefix("#") { s.removeFirst() }
    var v: UInt64 = 0
    Scanner(string: s).scanHexInt64(&v)
    return 0.2126 * Double((v >> 16) & 0xFF) / 255 + 0.7152 * Double((v >> 8) & 0xFF) / 255 + 0.0722 * Double(v & 0xFF) / 255
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: 1)
    }
    var hex: String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .gray
        return String(format: "#%02X%02X%02X", Int((ns.redComponent * 255).rounded()),
                      Int((ns.greenComponent * 255).rounded()), Int((ns.blueComponent * 255).rounded()))
    }
}

// MARK: - App

@main
struct SeptemInstallerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        WindowGroup("Septem") {
            RootView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        let a = CommandLine.arguments
        if a.count > 1, let icon = NSImage(contentsOfFile: a[1] + "/AppIcon.icns") { NSApp.applicationIconImage = icon }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        let done = MainActor.assumeIsolated { Installer.shared.step == .done }
        exit(done ? 0 : 2)
    }
}

// MARK: - Viste

struct RootView: View {
    @ObservedObject var m = Installer.shared

    var body: some View {
        ZStack {
            m.paperColor.ignoresSafeArea()
            Backdrop()
            Group {
                switch m.step {
                case .intro: IntroView()
                case .choose: ChooseView()
                case .custom: CustomView()
                case .colors: ColorsView()
                case .install, .failed: InstallView()
                case .done: DoneView()
                }
            }
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 30)), removal: .opacity.combined(with: .offset(x: -30))))
            .id(m.step.rawValue)
        }
        .foregroundStyle(m.inkColor)
        .environment(\.colorScheme, m.paperIsDark ? .dark : .light)
        .tint(m.inkColor)
        .frame(width: 820, height: 580)
        .animation(.easeInOut(duration: 0.35), value: m.ink)
        .animation(.easeInOut(duration: 0.35), value: m.paper)
    }
}

/// Puntini che respirano piano sullo sfondo.
struct Backdrop: View {
    @ObservedObject var m = Installer.shared
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            Canvas { g, size in
                let t = ctx.date.timeIntervalSinceReferenceDate
                let step: CGFloat = 28
                var y: CGFloat = 14
                while y < size.height {
                    var x: CGFloat = 14
                    while x < size.width {
                        let d = hypot(x - size.width / 2, y - size.height * 0.42)
                        let a = 0.05 + 0.05 * sin(d / 40 - t * 1.2)
                        g.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)), with: .color(m.inkColor.opacity(max(0, a))))
                        x += step
                    }
                    y += step
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Il logo di Septem che si disegna.
struct LogoMark: View {
    var phase: Int
    var size: CGFloat = 96
    @ObservedObject var m = Installer.shared
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .trim(from: 0, to: phase >= 1 ? 1 : 0)
                .stroke(m.inkColor, style: StrokeStyle(lineWidth: size * 0.045, lineCap: .round))
                .animation(.easeInOut(duration: 1.1), value: phase)
            Capsule().fill(m.inkColor)
                .frame(width: phase >= 2 ? size * 0.36 : 0, height: size * 0.1)
                .offset(y: -size * 0.34)
                .animation(.spring(response: 0.5, dampingFraction: 0.7), value: phase)
            Text("7").font(.system(size: size * 0.5, weight: .light, design: .rounded))
                .scaleEffect(phase >= 3 ? 1 : 0.4)
                .opacity(phase >= 3 ? 1 : 0)
                .offset(y: size * 0.05)
                .animation(.spring(response: 0.6, dampingFraction: 0.6), value: phase)
        }
        .frame(width: size, height: size)
    }
}

struct IntroView: View {
    @ObservedObject var m = Installer.shared
    private let word = Array("Septem")

    var body: some View {
        VStack(spacing: 26) {
            Spacer()
            LogoMark(phase: m.introPhase)
            HStack(spacing: 2) {
                ForEach(word.indices, id: \.self) { i in
                    Text(String(word[i])).font(.system(size: 54, weight: .thin))
                        .opacity(m.introPhase >= 4 ? 1 : 0)
                        .offset(y: m.introPhase >= 4 ? 0 : 14)
                        .animation(.spring(response: 0.6, dampingFraction: 0.75).delay(Double(i) * 0.07), value: m.introPhase)
                }
            }
            Text(T("Il notch del tuo Mac, a modo tuo."))
                .font(.system(size: 15)).opacity(m.introPhase >= 5 ? 0.6 : 0)
                .animation(.easeOut(duration: 0.6), value: m.introPhase)
            Spacer()
            PrimaryButton(title: T("Inizia")) { m.go(.choose) }
                .opacity(m.introPhase >= 6 ? 1 : 0)
                .scaleEffect(m.introPhase >= 6 ? 1 : 0.9)
                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: m.introPhase)
            Text(T("Niente password: Septem resta nella tua cartella utente."))
                .font(.system(size: 11)).opacity(m.introPhase >= 6 ? 0.35 : 0)
            LanguageSwitch()
                .opacity(m.introPhase >= 6 ? 1 : 0)
                .padding(.bottom, 22)
        }
        .onAppear {
            guard m.introPhase == 0 else { return }
            for (i, t) in [0.15, 1.1, 1.5, 1.9, 2.5, 3.0].enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) { MainActor.assumeIsolated { m.introPhase = i + 1 } }
            }
        }
    }
}

/// Italiano / English: cambia subito i testi dell'installer e la lingua di Septem.
struct LanguageSwitch: View {
    @ObservedObject var m = Installer.shared
    var body: some View {
        HStack(spacing: 4) {
            option("Italiano", english: false)
            option("English", english: true)
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
    private func option(_ title: String, english: Bool) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) {
                installerEnglish = english
                m.objectWillChange.send()
            }
        } label: {
            Text(title).font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Capsule().fill(installerEnglish == english ? Color.primary.opacity(0.14) : .clear))
                .opacity(installerEnglish == english ? 1 : 0.5)
        }
        .buttonStyle(.plain)
    }
}

struct Header: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 28, weight: .light))
            Text(subtitle).font(.system(size: 13)).opacity(0.55)
        }
        .padding(.top, 38)
    }
}

/// In basso: quanto pesa e quanta batteria usa, aggiornato a ogni scelta.
struct EstimateBar: View {
    @ObservedObject var m = Installer.shared
    var body: some View {
        HStack(spacing: 22) {
            HStack(spacing: 10) {
                Image(systemName: "shippingbox").font(.system(size: 14))
                VStack(alignment: .leading, spacing: 1) {
                    Text("PESO STIMATO").font(.system(size: 9, weight: .heavy)).tracking(1).opacity(0.45)
                    Text(String(format: "%.1f MB", m.sizeMB).replacingOccurrences(of: ".", with: ","))
                        .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText(value: m.sizeMB))
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(m.inkColor.opacity(0.12))
                        Capsule().fill(m.inkColor).frame(width: g.size.width * min(1, m.sizeMB / 9.5))
                    }
                }
                .frame(width: 90, height: 4)
            }
            Rectangle().fill(m.inkColor.opacity(0.15)).frame(width: 1, height: 28)
            HStack(spacing: 10) {
                Image(systemName: "battery.75percent").font(.system(size: 14))
                VStack(alignment: .leading, spacing: 1) {
                    Text("BATTERIA").font(.system(size: 9, weight: .heavy)).tracking(1).opacity(0.45)
                    Text(m.energyText).font(.system(size: 15, weight: .semibold, design: .rounded))
                        .contentTransition(.interpolate)
                }
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 1.5).fill(m.inkColor.opacity(i < m.energyBars ? 0.9 : 0.15))
                            .frame(width: 6, height: 12)
                    }
                }
            }
            Spacer()
            Text(T("Workspaces consuma solo quando è aperto")).font(.system(size: 10)).opacity(0.35)
        }
        .padding(.horizontal, 22).frame(height: 58)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(m.inkColor.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(m.inkColor.opacity(0.1)))
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: m.sizeKB)
    }
}

struct ChooseView: View {
    @ObservedObject var m = Installer.shared
    var body: some View {
        VStack(spacing: 22) {
            Header(title: T("Che Septem vuoi?"), subtitle: T("Il Core (notch, musica, statistiche, schermata di blocco) c'è sempre. Il resto lo scegli tu."))
            HStack(spacing: 16) {
                ForEach(Preset.allCases) { p in PresetCard(preset: p) }
            }
            .padding(.horizontal, 34)
            Spacer(minLength: 0)
            EstimateBar().padding(.horizontal, 34)
            HStack {
                SecondaryButton(title: T("Indietro")) { m.go(.intro) }
                Spacer()
                PrimaryButton(title: m.preset == .custom ? T("Scegli le funzioni") : T("Avanti")) {
                    m.go(m.preset == .custom ? .custom : .colors)
                }
            }
            .padding(.horizontal, 34).padding(.bottom, 26)
        }
    }
}

struct PresetCard: View {
    let preset: Preset
    @ObservedObject var m = Installer.shared
    private let hoverState = State<Bool>(initialValue: false)
    private var hover: Bool { get { hoverState.wrappedValue } nonmutating set { hoverState.wrappedValue = newValue } }
    private var on: Bool { m.preset == preset }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: preset.symbol).font(.system(size: 26, weight: .light))
                .frame(width: 52, height: 52)
                .background(Circle().fill(m.inkColor.opacity(on ? 1 : 0.08)))
                .foregroundStyle(on ? m.paperColor : m.inkColor)
            Text(preset.title).font(.system(size: 19, weight: .semibold))
            Text(preset.tagline).font(.system(size: 12)).opacity(0.6).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(modules.filter { preset == .custom ? false : preset.ids.contains($0.id) }) { mod in
                    Label(mod.title, systemImage: mod.symbol).font(.system(size: 11)).opacity(0.75)
                }
                if preset == .custom {
                    Label(T("Tutte le funzioni, una per una"), systemImage: "checklist").font(.system(size: 11)).opacity(0.75)
                    Label(T("Vedi subito peso e batteria"), systemImage: "gauge.with.dots.needle.33percent").font(.system(size: 11)).opacity(0.75)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 280, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(m.inkColor.opacity(on ? 0.1 : (hover ? 0.06 : 0.03))))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(m.inkColor.opacity(on ? 0.9 : 0.12), lineWidth: on ? 1.5 : 1))
        .scaleEffect(on ? 1.02 : (hover ? 1.01 : 1))
        .contentShape(Rectangle())
        .onTapGesture { m.pick(preset) }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: on)
    }
}

struct CustomView: View {
    @ObservedObject var m = Installer.shared
    private let groups = ["Scuola", "Browser", "Sviluppo"]

    var body: some View {
        VStack(spacing: 16) {
            Header(title: T("Personalizza"), subtitle: T("Accendi solo quello che ti serve: il resto non finisce neanche sul tuo Mac."))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: "square.stack.3d.up").font(.system(size: 15)).frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Septem Core").font(.system(size: 13, weight: .semibold))
                            Text(T("Notch, musica da qualsiasi app, statistiche, schermata di blocco, aggiornamenti")).font(.system(size: 11)).opacity(0.55)
                        }
                        Spacer()
                        Text("SEMPRE").font(.system(size: 9, weight: .heavy)).tracking(1).opacity(0.4)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(m.inkColor.opacity(0.05)))
                    ForEach(groups, id: \.self) { g in
                        Text(T(g).uppercased()).font(.system(size: 10, weight: .heavy)).tracking(1.2).opacity(0.4).padding(.leading, 4)
                        ForEach(modules.filter { $0.group == g }) { mod in ModuleRow(module: mod) }
                    }
                }
                .padding(.horizontal, 34)
            }
            EstimateBar().padding(.horizontal, 34)
            HStack {
                SecondaryButton(title: T("Indietro")) { m.go(.choose) }
                Spacer()
                PrimaryButton(title: T("Avanti")) { m.go(.colors) }
            }
            .padding(.horizontal, 34).padding(.bottom, 26)
        }
    }
}

struct ModuleRow: View {
    let module: Module
    @ObservedObject var m = Installer.shared
    private var on: Bool { m.closed.contains(module.id) }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: module.symbol).font(.system(size: 15)).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(module.title).font(.system(size: 13, weight: .semibold))
                Text(module.detail).font(.system(size: 11)).opacity(0.55)
            }
            Spacer()
            Text("+\(String(format: "%.1f", Double(module.kb) / 1024).replacingOccurrences(of: ".", with: ",")) MB")
                .font(.system(size: 10, design: .rounded)).monospacedDigit().opacity(on ? 0.6 : 0.3)
            Toggle("", isOn: Binding(get: { on }, set: { _ in m.toggle(module) }))
                .toggleStyle(.switch).labelsHidden()
                .tint(luminance(m.ink) > 0.85 ? Color(white: 0.6) : m.inkColor)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(m.inkColor.opacity(on ? 0.08 : 0.02)))
        .contentShape(Rectangle())
        .onTapGesture { m.toggle(module) }
    }
}

struct ColorsView: View {
    @ObservedObject var m = Installer.shared
    var body: some View {
        VStack(spacing: 20) {
            Header(title: T("I tuoi colori"), subtitle: T("Septem nasce in bianco e nero. Scegli due colori per finestre, pulsanti e widget."))
            HStack(alignment: .center, spacing: 34) {
                VStack(alignment: .leading, spacing: 16) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 12), count: 4), spacing: 14) {
                        ForEach(colorPresets.indices, id: \.self) { i in
                            let p = colorPresets[i]
                            let on = m.ink == p.1 && m.paper == p.2
                            Button { withAnimation { m.ink = p.1; m.paper = p.2 } } label: {
                                ZStack {
                                    Circle().fill(Color(hex: p.2))
                                    Circle().trim(from: 0, to: 0.5).fill(Color(hex: p.1)).rotationEffect(.degrees(-45))
                                    Circle().strokeBorder(m.inkColor.opacity(0.25), lineWidth: 1)
                                    if on { Circle().strokeBorder(m.inkColor, lineWidth: 2).padding(-5) }
                                }
                                .frame(width: 40, height: 40)
                            }
                            .buttonStyle(.plain)
                            .help(p.0)
                        }
                    }
                    HStack(spacing: 18) {
                        ColorPicker(T("Principale"), selection: Binding(get: { m.inkColor }, set: { m.ink = $0.hex }), supportsOpacity: false)
                        ColorPicker(T("Sfondo"), selection: Binding(get: { m.paperColor }, set: { m.paper = $0.hex }), supportsOpacity: false)
                    }
                    .font(.system(size: 12))
                    Label(T("Il notch resta sempre nero, così sembra parte della fotocamera."), systemImage: "info.circle")
                        .font(.system(size: 11)).opacity(0.5)
                    Text(T("Li puoi cambiare quando vuoi da Septem › Impostazioni › Personalizza."))
                        .font(.system(size: 11)).opacity(0.35)
                }
                Preview()
            }
            .padding(.horizontal, 34)
            Spacer(minLength: 0)
            HStack {
                SecondaryButton(title: T("Indietro")) { m.go(m.preset == .custom ? .custom : .choose) }
                Spacer()
                PrimaryButton(title: T("Installa Septem")) { m.install() }
            }
            .padding(.horizontal, 34).padding(.bottom, 26)
        }
    }
}

/// Anteprima: il notch (sempre nero) e un widget con i colori scelti.
struct Preview: View {
    @ObservedObject var m = Installer.shared
    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.55), Color(white: 0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
            // il notch
            UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
                .fill(Color.black).frame(width: 120, height: 24)
                .overlay(HStack {
                    Image(systemName: "music.note").font(.system(size: 9)).foregroundStyle(.white)
                    Spacer()
                    Text("12m").font(.system(size: 9, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                }.padding(.horizontal, 10))
            VStack(alignment: .leading, spacing: 5) {
                Text("MARTEDÌ 16").font(.system(size: 9, weight: .heavy, design: .monospaced)).opacity(0.55)
                Text("Physics HL").font(.system(size: 22, weight: .light))
                Text(T("finisce tra 12 min · aula 3")).font(.system(size: 10)).opacity(0.65)
                HStack(spacing: 6) {
                    Text(T("Apri")).font(.system(size: 10, weight: .semibold)).foregroundStyle(m.paperColor)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(m.inkColor))
                    Text("Più tardi").font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().strokeBorder(m.inkColor.opacity(0.4)))
                }
                .padding(.top, 4)
            }
            .foregroundStyle(m.inkColor)
            .padding(16)
            .frame(width: 210, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(m.paperColor.opacity(0.92)))
            .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
            .padding(.top, 56)
        }
        .frame(width: 300, height: 250)
    }
}

struct InstallView: View {
    @ObservedObject var m = Installer.shared
    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                Circle().stroke(m.inkColor.opacity(0.1), lineWidth: 4)
                Circle().trim(from: 0, to: m.progress)
                    .stroke(m.inkColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.3), value: m.progress)
                if m.step == .failed {
                    Image(systemName: "exclamationmark").font(.system(size: 34, weight: .light))
                } else {
                    LogoMark(phase: 3, size: 70)
                }
            }
            .frame(width: 150, height: 150)
            Text(m.step == .failed ? T("Qualcosa è andato storto") : T("Installo Septem"))
                .font(.system(size: 24, weight: .light))
            Text(m.status).font(.system(size: 13)).opacity(0.6).multilineTextAlignment(.center).padding(.horizontal, 60)
            if m.step != .failed {
                Text("\(Int(m.progress * 100))%").font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit().opacity(0.4)
            }
            Spacer()
            if m.showLog {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(m.log.indices, id: \.self) { i in
                                Text(m.log[i]).font(.system(size: 10, design: .monospaced)).opacity(0.7).id(i)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(10)
                    }
                    .frame(height: 140)
                    .background(RoundedRectangle(cornerRadius: 10).fill(m.inkColor.opacity(0.05)))
                    .onChange(of: m.log.count) { _, n in proxy.scrollTo(n - 1) }
                }
                .padding(.horizontal, 34)
            }
            HStack {
                SecondaryButton(title: m.showLog ? T("Nascondi dettagli") : T("Mostra dettagli")) { withAnimation { m.showLog.toggle() } }
                Spacer()
                if m.step == .failed {
                    SecondaryButton(title: T("Chiudi")) { NSApp.terminate(nil) }
                    PrimaryButton(title: T("Riprova")) { m.install() }
                }
            }
            .padding(.horizontal, 34).padding(.bottom, 26)
        }
    }
}

struct DoneView: View {
    @ObservedObject var m = Installer.shared
    private let shownState = State<Bool>(initialValue: false)
    private var shown: Bool { get { shownState.wrappedValue } nonmutating set { shownState.wrappedValue = newValue } }

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle().fill(m.inkColor).frame(width: 110, height: 110).scaleEffect(shown ? 1 : 0.3)
                Image(systemName: "checkmark").font(.system(size: 46, weight: .semibold)).foregroundStyle(m.paperColor)
                    .scaleEffect(shown ? 1 : 0.2).opacity(shown ? 1 : 0)
            }
            Text(T("Septem è pronto")).font(.system(size: 30, weight: .light))
            Text(T("Passa il mouse sul notch per aprirlo. Lo trovi anche nella barra dei menu."))
                .font(.system(size: 13)).opacity(0.6)
            if !m.finalSize.isEmpty {
                Text(installerEnglish ? "Size \(m.finalSize) · battery: \(m.energyText.lowercased())" : "Pesa \(m.finalSize) · batteria: \(m.energyText.lowercased())")
                    .font(.system(size: 12, weight: .medium, design: .rounded)).opacity(0.45)
            }
            Spacer()
            PrimaryButton(title: T("Chiudi")) { NSApp.terminate(nil) }.padding(.bottom, 30)
        }
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.6).delay(0.1)) { shown = true } }
    }
}

// MARK: - Pulsanti

struct PrimaryButton: View {
    let title: String
    var action: () -> Void
    @ObservedObject var m = Installer.shared
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(m.paperColor)
                .padding(.horizontal, 26).frame(height: 40)
                .background(Capsule().fill(m.inkColor))
        }
        .buttonStyle(PressStyle())
        .keyboardShortcut(.defaultAction)
    }
}

struct SecondaryButton: View {
    let title: String
    var action: () -> Void
    @ObservedObject var m = Installer.shared
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 18).frame(height: 36)
                .background(Capsule().strokeBorder(m.inkColor.opacity(0.25)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
