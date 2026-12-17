import AppKit

Lingua.allinea()

// Entry point. Septem is an "agent" app (LSUIElement): no Dock icon, lives in the notch + menu bar.
// Avviato da Claude con --mcp diventa solo un piccolo server MCP (niente finestre) e finisce qui.
if CommandLine.arguments.contains("--mcp") {
    #if MCP
    SeptemMCP.runIfRequested()
    #endif
    // Senza il modulo MCP non c'è niente da fare: esco subito invece di aprire un secondo Septem.
    exit(0)
}

// Un solo Septem alla volta: se ce n'è già uno aperto, questo si chiude.
// (Durante un aggiornamento quello vecchio si sta chiudendo: aspetto qualche secondo prima di decidere.)
if let id = Bundle.main.bundleIdentifier {
    func others() -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.processIdentifier != getpid() && !$0.isTerminated }
    }
    var waited = 0
    while !others().isEmpty && waited < 25 {
        Thread.sleep(forTimeInterval: 0.2)
        waited += 1
    }
    if !others().isEmpty { exit(0) }
}

MainActor.assumeIsolated {
    Migration.fromNotchy()   // prima di tutto: porta orario, compiti, statistiche e impostazioni dalla vecchia app
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) {
        app.run()
    }
}
