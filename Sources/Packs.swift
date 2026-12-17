import SwiftUI

// MARK: - Moduli di Septem
//
// Septem = Core (notch, musica, widget musica, schermata di blocco, statistiche, aggiornamenti)
// + i moduli che scegli quando lo installi. Il codice di un modulo sta in Packs/<Nome> e viene
// compilato solo se l'hai scelto (build.sh passa -D ORARIO, -D CLAUDE…): quello che non usi
// non c'è proprio nell'app.
//
// I preset dell'installer sono solo gruppi di moduli:
//   Studente IB → orario, compiti, focus, managebac, archivio, workspaces
//   Developer   → claude, mcp, github, workspacespro (che include workspaces)

enum Feature: String, CaseIterable, Identifiable {
    case orario, compiti, focus, managebac, archivio, workspaces, workspacespro, claude, mcp, github
    var id: String { rawValue }

    var title: String {
        switch self {
        case .orario: return L("Orario e lezioni")
        case .compiti: return L("Compiti")
        case .focus: return "Focus"
        case .managebac: return "ManageBac"
        case .archivio: return "Archivio della scuola"
        case .workspaces: return "Workspaces"
        case .workspacespro: return "Workspaces Pro"
        case .claude: return L("Claude nel notch")
        case .mcp: return "Septem MCP"
        case .github: return L("GitHub nel notch")
        }
    }

    var detail: String {
        switch self {
        case .orario: return L("Lezione in corso e countdown nel notch, avvisi, widget orario sulla scrivania")
        case .compiti: return L("Lista dei compiti nel notch, con la prossima lezione della materia")
        case .focus: return L("Timer di studio nel notch: concentrazione, pause e minuti studiati oggi")
        case .managebac: return L("Scadenze lette da ManageBac, widget scadenze, prossima scadenza sul blocco schermo")
        case .archivio: return L("Appunti e foto della tua scuola su septemib.it")
        case .workspaces: return L("Browser leggero con due pagine: Normale e Privata")
        case .workspacespro: return L("Browser completo: spazi, preferiti, barra comandi, schermo diviso, anteprime, ritocchi")
        case .claude: return L("Timer, passaggi e avvisi quando Claude lavora (zero token)")
        case .mcp: return L("Claude aggiorna il notch anche quando lavora nel cloud")
        case .github: return L("Repository recenti, build delle Actions e notifiche, con un avviso quando una build finisce")
        }
    }

    var symbol: String {
        switch self {
        case .orario: return "calendar"
        case .compiti: return "checklist"
        case .focus: return "timer"
        case .managebac: return "tray.full.fill"
        case .archivio: return "books.vertical.fill"
        case .workspaces: return "rectangle.split.2x1.fill"
        case .workspacespro: return "square.stack.3d.up.fill"
        case .claude: return "sparkles"
        case .mcp: return "point.3.connected.trianglepath.dotted"
        case .github: return "arrow.triangle.branch"
        }
    }

    /// Il modulo è dentro questa build di Septem?
    var installed: Bool {
        switch self {
        case .orario:
            #if ORARIO
            return true
            #else
            return false
            #endif
        case .compiti:
            #if COMPITI
            return true
            #else
            return false
            #endif
        case .focus:
            #if FOCUS
            return true
            #else
            return false
            #endif
        case .managebac:
            #if MANAGEBAC
            return true
            #else
            return false
            #endif
        case .archivio:
            #if ARCHIVIO
            return true
            #else
            return false
            #endif
        case .workspaces:
            #if WORKSPACES
            return true
            #else
            return false
            #endif
        case .workspacespro:
            #if WORKSPACESPRO
            return true
            #else
            return false
            #endif
        case .claude:
            #if CLAUDE
            return true
            #else
            return false
            #endif
        case .mcp:
            #if MCP
            return true
            #else
            return false
            #endif
        case .github:
            #if GITHUB
            return true
            #else
            return false
            #endif
        }
    }

    /// Moduli che servono a questo per funzionare.
    var requires: [Feature] {
        switch self {
        case .workspacespro: return [.workspaces]
        case .mcp: return [.claude]
        default: return []
        }
    }

    static var installedList: [Feature] { allCases.filter(\.installed) }

    /// La scuola (orario o compiti) c'è: servono le impostazioni dell'orario e le materie.
    static var school: Bool { Feature.orario.installed || Feature.compiti.installed || Feature.managebac.installed }

    // MARK: Scelta salvata

    /// La scelta salvata (la leggono build.sh e install.sh a ogni aggiornamento, così i moduli restano).
    static var choiceURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Septem/packs")
    }

    static func saveChoice(_ list: Set<Feature>) {
        var all = list
        for f in list { all.formUnion(f.requires) }
        let text = allCases.filter { all.contains($0) }.map(\.rawValue).joined(separator: " ") + "\n"
        try? FileManager.default.createDirectory(at: choiceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: choiceURL, options: .atomic)
    }
}

/// I due preset dell'installer.
enum Preset: String, CaseIterable, Identifiable {
    case studente, developer
    var id: String { rawValue }
    var title: String { self == .studente ? L("Studente IB") : "Developer" }
    var features: Set<Feature> {
        switch self {
        case .studente: return [.orario, .compiti, .focus, .managebac, .archivio, .workspaces]
        case .developer: return [.claude, .mcp, .github, .workspaces, .workspacespro]
        }
    }
}

// MARK: - Logo di Claude (anche gli avvisi del notch lo usano)

/// Colore di Claude, usato con parsimonia (stile Septem: bianco e nero).
let claudeCoral = Color(hex: "#D97757")

/// L'icona dell'app Claude installata sul Mac (la stessa del Dock), letta una volta sola.
let claudeAppIcon: NSImage? = {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") else { return nil }
    return NSWorkspace.shared.icon(forFile: url.path)
}()

/// Il logo di Claude nel notch: l'icona dell'app, oppure ✦ se l'app non c'è.
struct ClaudeGlyph: View {
    var size: CGFloat
    var dim = false
    var body: some View {
        if let icon = claudeAppIcon {
            Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .saturation(dim ? 0 : 1)
                .opacity(dim ? 0.55 : 1)
        } else {
            Image(systemName: "sparkles").font(.system(size: size * 0.8, weight: .semibold))
                .foregroundStyle(dim ? Color.white.opacity(0.45) : claudeCoral)
                .frame(width: size, height: size)
        }
    }
}
