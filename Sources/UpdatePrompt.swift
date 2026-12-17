import SwiftUI
import AppKit

// MARK: - "È uscito Septem X": la finestrella sotto il notch
//
// Compare quando esce una versione nuova: "Aggiorna ora" la installa subito (circa un minuto, poi
// Septem si riapre), "Più tardi" la installa da sola appena non usi il Mac per 10 minuti.
// Non ruba il focus a quello che stai facendo e sparisce da sola dopo un minuto e mezzo.

@MainActor
final class UpdatePrompt {
    static let shared = UpdatePrompt()
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(version: String) {
        close()
        let up = Updater.shared
        let view = UpdatePromptView(version: version, current: up.current, notes: Array(up.notes.prefix(3)),
                                    onNow: { [weak self] in self?.close(); Updater.shared.updateNow() },
                                    onLater: { [weak self] in self?.close(); Updater.shared.later() },
                                    onClose: { [weak self] in self?.close() })
        let host = FirstClickHostingView(rootView: view)
        let size = host.fittingSize
        host.frame = CGRect(origin: .zero, size: size)

        let geo = NotchGeometry.current()
        let frame = CGRect(x: geo.screenFrame.midX - size.width / 2,
                           y: geo.screenFrame.maxY - geo.notchHeight - 14 - size.height,
                           width: size.width, height: size.height)
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.contentView = host
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            p.animator().alphaValue = 1
        }
        panel = p
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000_000)
            if !Task.isCancelled { self?.close() }
        }
    }

    func close() {
        hideTask?.cancel()
        hideTask = nil
        guard let p = panel else { return }
        panel = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            p.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated { p.orderOut(nil) }
        })
    }
}

struct UpdatePromptView: View {
    let version: String
    let current: String
    let notes: [String]
    let onNow: () -> Void
    let onLater: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("È uscito Septem \(version)")).font(.system(size: 15, weight: .semibold))
                    Text(L("Hai la \(current) · i tuoi dati restano")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                }
                Spacer(minLength: 8)
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help("Chiudi: te lo richiedo domani")
            }
            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(notes, id: \.self) { n in
                        HStack(alignment: .top, spacing: 6) {
                            Text("•")
                            Text(n).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.8))
                    }
                }
            }
            HStack(spacing: 8) {
                Button(action: onNow) {
                    Text("Aggiorna ora").font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(Color.white))
                }
                .buttonStyle(.plain)
                Button(action: onLater) {
                    Text("Più tardi").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
            Text("Con «Più tardi» Septem si aggiorna da solo quando non usi il Mac per qualche minuto. Ci mette circa un minuto e poi si riapre.")
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 380, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Impostazioni › Aggiornamenti

struct UpdateSettingsSection: View {
    @ObservedObject var up: Updater = .shared
    @AppStorage("updater.notify") var notify = true
    @AppStorage("updater.auto") var auto = false

    private var available: String? {
        guard let v = up.latest, Updater.newer(v, than: up.current) else { return nil }
        return v
    }

    var body: some View {
        Section("Aggiornamenti") {
            LabeledContent("Versione installata", value: up.current)
            HStack {
                if let v = available {
                    Text(L("È uscita la \(v)")).fontWeight(.semibold)
                } else if up.latest != nil {
                    Text("Hai l'ultima versione").foregroundStyle(.secondary)
                } else {
                    Text("Non ho ancora controllato").foregroundStyle(.secondary)
                }
                Spacer()
                Button(up.checking ? "Controllo…" : L("Controlla ora")) {
                    Task { await Updater.shared.check(notify: false) }
                }
                .disabled(up.checking)
            }
            if let v = available {
                if !up.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(up.notes, id: \.self) { n in Text("• " + n) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button(L("Aggiorna ora alla \(v)")) { Updater.shared.updateNow() }
                        .buttonStyle(.borderedProminent)
                    if up.pendingVersion == nil {
                        Button("Più tardi, fallo da solo") { Updater.shared.later() }
                    } else {
                        Text("Si aggiorna da solo quando non usi il Mac").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Toggle("Avvisami quando esce una nuova versione", isOn: $notify)
            Toggle("Aggiorna da solo, senza chiedere, quando non uso il Mac", isOn: $auto)
            Text("Septem controlla ogni 6 ore con una richiesta piccolissima a GitHub. Aggiornare non chiede password: scarica la nuova versione, la compila e si riapre (circa un minuto). Orario, compiti, statistiche e impostazioni restano.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
