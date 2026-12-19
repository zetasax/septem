import SwiftUI
import AppKit

// Fotografa alcune viste di Septem in PNG (le usa la CI per controllare l'aspetto senza aprire l'app).
//   swiftc … Sources/*.swift (tranne main.swift) Packs/*/*.swift scripts/snapshots/Snapshots.swift -parse-as-library
@main
struct Snapshots {
    @MainActor static func main() {
        let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "snapshots")
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        func save<V: View>(_ name: String, _ size: CGSize, _ view: V) {
            let content = view
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .background(Color.black)
                .foregroundStyle(.white)
                .environment(\.colorScheme, .dark)
            let r = ImageRenderer(content: content)
            r.scale = 2
            guard let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { print("❌ \(name)"); return }
            try? png.write(to: out.appendingPathComponent("\(name).png"))
            print("📸 \(name)")
        }

        // Grafica: Essenziale e Plus, fermi e mentre il notch si apre (fotogrammi per una GIF).
        save("grafica-essenziale", CGSize(width: 400, height: 175),
             GraficaPreview(opzioni: .essenziale, phase: 0.6).padding(10))
        save("grafica-plus", CGSize(width: 400, height: 175),
             GraficaPreview(opzioni: .plus, phase: 0.6).padding(10))
        save("grafica-impostazioni", CGSize(width: 640, height: 330),
             GraficaSettings().padding(18).background(Color(hex: "#232325")))
        let anim = out.appendingPathComponent("grafica-anim")
        try? FileManager.default.createDirectory(at: anim, withIntermediateDirectories: true)
        for i in 0..<90 {
            let t = Double(i) / 30
            let open = max(0, t - 0.15)
            let view = HStack(spacing: 30) {
                VStack(spacing: 6) {
                    GraficaPreview(opzioni: .essenziale, phase: t, aperto: open)
                    Text(L("Essenziale")).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                }
                VStack(spacing: 6) {
                    GraficaPreview(opzioni: .plus, phase: t, aperto: open)
                    Text("Plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(20)
            let r = ImageRenderer(content: view.frame(width: 840, height: 230).background(Color(hex: "#0E0E10")).environment(\.colorScheme, .dark))
            r.scale = 1
            if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: anim.appendingPathComponent(String(format: "f%03d.png", i)))
            }
        }
        print("🎞️ grafica-anim")

        // Schermata di blocco: la scheda vera, in Essenziale e in Plus.
        GraficaPrefs.foto = true
        let cover = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: [NSColor(red: 1, green: 0.54, blue: 0.36, alpha: 1), NSColor(red: 0.76, green: 0.09, blue: 0.36, alpha: 1),
                                NSColor(red: 0.23, green: 0.11, blue: 0.44, alpha: 1)])?.draw(in: r, angle: -45)
            return true
        }
        let sp = SpotifyManager()
        sp.anteprima(track: TrackInfo(id: "x", name: "Canzone di prova", artist: "Artista", album: "Album", duration: 215),
                     artwork: cover, accent: Color(hex: "#FF5E7A"), position: 82)
        let sched = ScheduleModel()
        let lock = LockScreenController(spotify: sp, schedule: sched)
        let wall = LinearGradient(colors: [Color(hex: "#20304A"), Color(hex: "#0B0F18")], startPoint: .top, endPoint: .bottom)
        for l in [GraficaLivello.essenziale, .plus] {
            Grafica.shared.scegli(l)
            save("blocco-\(l.rawValue)", CGSize(width: 500, height: 290),
                 ZStack { wall; LockScreenCard(controller: lock, spotify: sp, schedule: sched) }.frame(width: 500, height: 290))
        }
        Grafica.shared.scegli(.essenziale)

        #if FOCUS
        save("focus-pronto", CGSize(width: 620, height: 180), FocusTab(focus: FocusTimer.shared).padding(22))
        FocusTimer.shared.startFocus()
        save("focus-in-corso", CGSize(width: 620, height: 180), FocusTab(focus: FocusTimer.shared).padding(22))
        FocusTimer.shared.stop()
        #endif

        save("aggiornamento", CGSize(width: 380, height: 300),
             UpdatePromptView(version: "1.6", current: "1.5.2",
                              notes: ["Focus, il timer di studio nel notch", "Conto alla rovescia per gli esami", "Meno batteria con Claude"],
                              onNow: {}, onLater: {}, onClose: {}))

        #if GITHUB
        save("github-vuoto", CGSize(width: 620, height: 180), GitHubTab(gh: GitHubMonitor.shared, openSettings: {}).padding(22))
        save("github-logo", CGSize(width: 80, height: 40), HStack { GitHubGlyph(size: 14); GitHubGlyph(size: 14, dim: true) }.padding(8))
        #endif
    }
}
