import Foundation

/// Notchy si chiama ora Septem: nuova identità dell'app, quindi nuova cartella dati e nuove impostazioni.
/// Al primo avvio copiamo tutto dalla vecchia app (senza cancellare niente) così non si perde nulla.
enum Migration {
    static func fromNotchy() {
        let d = UserDefaults.standard
        let flag = "migration.fromNotchy"
        guard !d.bool(forKey: flag) else { return }

        // 1. File: orario, compiti, statistiche
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let old = base.appendingPathComponent("Notchy", isDirectory: true)
        let new = base.appendingPathComponent("Septem", isDirectory: true)
        if fm.fileExists(atPath: old.path) {
            try? fm.createDirectory(at: new, withIntermediateDirectories: true)
            for name in (try? fm.contentsOfDirectory(atPath: old.path)) ?? [] {
                let dst = new.appendingPathComponent(name)
                if !fm.fileExists(atPath: dst.path) {
                    try? fm.copyItem(at: old.appendingPathComponent(name), to: dst)
                }
            }
        }

        // 2. Impostazioni (tranne quella del login: la nuova app deve registrarsi da sola)
        if let prefs = d.persistentDomain(forName: "local.personal.notchy") {
            for (k, v) in prefs where k != "loginSetupDone" && d.object(forKey: k) == nil {
                d.set(v, forKey: k)
            }
        }
        d.set(true, forKey: flag)
    }
}
