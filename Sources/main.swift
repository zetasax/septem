import AppKit

// Entry point. Septem is an "agent" app (LSUIElement): no Dock icon, lives in the notch + menu bar.
// Avviato da Claude con --mcp diventa solo un piccolo server MCP (niente finestre) e finisce qui.
#if DEVELOPER
SeptemMCP.runIfRequested()
#endif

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
