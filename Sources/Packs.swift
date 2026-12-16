import SwiftUI

// MARK: - Pacchetti di Septem
//
// Septem = Core (notch, musica, widget, schermata di blocco, statistiche, aggiornamenti)
// + i pacchetti che scegli quando lo installi. Il codice di un pacchetto sta in Packs/<Nome>
// e viene compilato solo se l'hai scelto (build.sh passa -D STUDENTE / -D DEVELOPER):
// quello che non usi non c'è proprio nell'app.

enum Pack: String, CaseIterable, Identifiable {
    case studente, developer
    var id: String { rawValue }

    var title: String {
        switch self {
        case .studente: return "Studente IB"
        case .developer: return "Developer"
        }
    }

    var detail: String {
        switch self {
        case .studente: return "Orario e lezioni nel notch, compiti, scadenze di ManageBac, archivio della scuola, Workspaces"
        case .developer: return "Claude nel notch (timer, passaggi, avvisi, zero token), Septem MCP, Workspaces"
        }
    }

    var symbol: String {
        switch self {
        case .studente: return "graduationcap.fill"
        case .developer: return "chevron.left.forwardslash.chevron.right"
        }
    }

    /// Il pacchetto è dentro questa build di Septem?
    var installed: Bool {
        switch self {
        case .studente:
            #if STUDENTE
            return true
            #else
            return false
            #endif
        case .developer:
            #if DEVELOPER
            return true
            #else
            return false
            #endif
        }
    }

    static var installedPacks: [Pack] { allCases.filter(\.installed) }

    /// La scelta salvata (la legge install.sh a ogni aggiornamento, così i pacchetti restano).
    static var choiceURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Septem/packs")
    }

    static func saveChoice(_ packs: [Pack]) {
        let text = packs.map(\.rawValue).joined(separator: " ") + "\n"
        try? FileManager.default.createDirectory(at: choiceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: choiceURL, options: .atomic)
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
