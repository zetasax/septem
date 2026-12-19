import AppKit
import SwiftUI
import CoreImage

struct TrackInfo: Equatable, Codable {
    var id: String
    var name: String
    var artist: String
    var album: String
    /// seconds
    var duration: Double
}

private let scriptQueue = DispatchQueue(label: "septem.spotify.applescript", qos: .userInitiated)

/// Spotify integration with zero polling:
///  - state comes from Spotify's own distributed notification (posted on play/pause/skip),
///  - artwork from Spotify's public oEmbed endpoint (no login, no permissions),
///  - controls via AppleScript (macOS asks once "Septem wants to control Spotify" → OK, no admin).
@MainActor
final class SpotifyManager: NSObject, ObservableObject {
    nonisolated static let bundleID = "com.spotify.client"

    @Published private(set) var track: TrackInfo?
    @Published private(set) var isPlaying = false
    @Published private(set) var isRunning = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accent: Color = Theme.spotifyGreen
    /// App che sta suonando (Spotify, Musica, Safari, Chrome…), quando la sorgente è "In riproduzione" di macOS.
    @Published private(set) var sourceBundle = ""
    var sourceName: String {
        guard !sourceBundle.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: sourceBundle) else { return "Spotify" }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
    var sourceIcon: NSImage? {
        guard !sourceBundle.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: sourceBundle) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    /// Fonte principale: "In riproduzione" di macOS (qualsiasi app). Se non va, si torna a Spotify come prima.
    private let media = MediaRemoteBridge()
    private(set) var mediaActive = false

    private(set) var position: Double = 0
    private var positionDate = Date()

    var onStateChange: ((TrackInfo?, Bool) -> Void)?
    var onNewTrack: ((TrackInfo) -> Void)?

    private var artworkCache: [String: (NSImage, Color)] = [:]
    private var cacheOrder: [String] = []
    private var observers: [NSObjectProtocol] = []

    func start() {
        isRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == Self.bundleID }
        media.onUpdate = { [weak self] d in MainActor.assumeIsolated { self?.applyMedia(d) } }
        media.onFail = { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.mediaActive = false
                self.sourceBundle = ""
                if self.isRunning { self.refreshFromApp() }
            }
        }
        media.start()

        // .deliverImmediately: agent apps are never "active", without it AppKit would hold the notifications back.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(spotifyChanged(_:)),
            name: Notification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil, suspensionBehavior: .deliverImmediately)

        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            guard id == SpotifyManager.bundleID else { return }
            Task { @MainActor in self?.isRunning = true }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            guard id == SpotifyManager.bundleID else { return }
            Task { @MainActor in self?.spotifyQuit() }
        })

        if isRunning { refreshFromApp() }
    }

    @objc private func spotifyChanged(_ note: Notification) {
        guard !mediaActive else { return }    // c'è già L("In riproduzione") di macOS
        let info = note.userInfo ?? [:]
        let state = info["Player State"] as? String ?? ""
        let durationMs = (info["Duration"] as? NSNumber)?.doubleValue ?? 0
        let t = TrackInfo(id: info["Track ID"] as? String ?? "",
                          name: info["Name"] as? String ?? "",
                          artist: info["Artist"] as? String ?? "",
                          album: info["Album"] as? String ?? "",
                          duration: durationMs / 1000)
        let pos = (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0
        isRunning = true
        apply(state: state.lowercased(), track: t, position: pos)
    }

    // MARK: "In riproduzione" di macOS

    private func applyMedia(_ d: [String: Any]) {
        mediaActive = true
        let bundle = d["bundle"] as? String ?? ""
        let title = d["title"] as? String ?? ""
        if bundle.isEmpty && title.isEmpty {
            sourceBundle = ""
            isRunning = false
            setStopped()
            return
        }
        if sourceBundle != bundle { sourceBundle = bundle }
        isRunning = true
        let artist = d["artist"] as? String ?? ""
        let t = TrackInfo(id: "\(bundle)|\(title)|\(artist)", name: title, artist: artist,
                          album: d["album"] as? String ?? "", duration: (d["duration"] as? NSNumber)?.doubleValue ?? 0)
        let playing = (d["playing"] as? Bool) ?? false
        var pos = (d["elapsed"] as? NSNumber)?.doubleValue ?? 0
        let rate = (d["rate"] as? NSNumber)?.doubleValue ?? 0
        if let ts = (d["timestamp"] as? NSNumber)?.doubleValue, playing, rate > 0 {
            pos += Date().timeIntervalSince1970 - ts       // l'avanzamento è riferito al momento dell'ultimo aggiornamento
        }
        if let b64 = d["artwork"] as? String {
            if b64.isEmpty {
                if artwork != nil { withAnimation(Theme.spring) { artwork = nil; accent = Theme.spotifyGreen } }
            } else if let data = Data(base64Encoded: b64), let img = NSImage(data: data) {
                let color = Self.accentColor(from: data)
                withAnimation(Theme.spring) { artwork = img; accent = color }
            }
        }
        apply(state: playing ? "playing" : "paused", track: t, position: pos)
    }

    private func apply(state: String, track t: TrackInfo, position pos: Double) {
        if state == "stopped" {
            setStopped()
            return
        }
        let playing = state == "playing"
        let changed = !t.id.isEmpty && t.id != track?.id
        if !t.id.isEmpty && t != track { track = t }
        position = pos
        positionDate = Date()
        if isPlaying != playing { isPlaying = playing }
        if changed {
            if !mediaActive { loadArtwork(for: t) }
            if playing { onNewTrack?(t) }
        }
        onStateChange?(track, playing)
    }

    private func setStopped() {
        track = nil
        isPlaying = false
        artwork = nil
        accent = Theme.spotifyGreen
        onStateChange?(nil, false)
    }

    private func spotifyQuit() {
        isRunning = false
        setStopped()
    }

    /// Solo per le foto di controllo (CI): finge una canzone in riproduzione.
    func anteprima(track t: TrackInfo, artwork a: NSImage?, accent c: Color, position p: Double) {
        track = t; artwork = a; accent = c; isPlaying = true; position = p; positionDate = Date()
    }

    func currentPosition(at date: Date) -> Double {
        let dur = track?.duration ?? 0
        guard isPlaying else { return position }
        let p = position + date.timeIntervalSince(positionDate)
        return dur > 0 ? min(dur, p) : p
    }

    // MARK: Controls

    func playPause() {
        position = currentPosition(at: Date())
        positionDate = Date()
        isPlaying.toggle() // ottimistico: la conferma arriva dalla sorgente
        if mediaActive { MediaRemoteBridge.send("toggle") } else { Self.run("tell application \"Spotify\" to playpause") }
    }

    func pause() {
        guard isPlaying else { return }
        position = currentPosition(at: Date())
        positionDate = Date()
        isPlaying = false
        if mediaActive { MediaRemoteBridge.send("pause") } else { Self.run("tell application \"Spotify\" to pause") }
    }

    func next() {
        if mediaActive { MediaRemoteBridge.send("next") } else { Self.run("tell application \"Spotify\" to next track") }
    }
    func previous() {
        if mediaActive { MediaRemoteBridge.send("previous") } else { Self.run("tell application \"Spotify\" to previous track") }
    }

    func seek(to seconds: Double) {
        let s = max(0, seconds)
        position = s
        positionDate = Date()
        objectWillChange.send()
        if mediaActive { MediaRemoteBridge.send("seek", String(s)) }
        else { Self.run("tell application \"Spotify\" to set player position to \(Int(s))") }
    }

    func openSpotify() {
        let id = mediaActive && !sourceBundle.isEmpty ? sourceBundle : Self.bundleID
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Initial state (only if Spotify is already open; never launches it)

    private func refreshFromApp() {
        let src = """
        if application "Spotify" is running then
            tell application "Spotify"
                try
                    set t to current track
                    return (player state as string) & "||" & (name of t) & "||" & (artist of t) & "||" & (album of t) & "||" & (id of t) & "||" & ((duration of t) as string) & "||" & ((player position) as string)
                end try
            end tell
        end if
        return ""
        """
        Self.run(src) { [weak self] out in
            guard let out, !out.isEmpty else { return }
            Task { @MainActor in self?.parseInitial(out) }
        }
    }

    private func parseInitial(_ out: String) {
        let p = out.components(separatedBy: "||")
        guard p.count >= 7 else { return }
        func num(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        let t = TrackInfo(id: p[4], name: p[1], artist: p[2], album: p[3], duration: num(p[5]) / 1000)
        apply(state: p[0].lowercased(), track: t, position: num(p[6]))
    }

    nonisolated static func run(_ source: String, completion: (@Sendable (String?) -> Void)? = nil) {
        scriptQueue.async {
            var err: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&err)
            completion?(result?.stringValue)
        }
    }

    // MARK: Artwork (fetched once per track, cached, color extracted once)

    private func loadArtwork(for t: TrackInfo) {
        guard t.id.hasPrefix("spotify:track:") else {
            withAnimation(Theme.spring) { artwork = nil; accent = Theme.spotifyGreen }
            return
        }
        let tid = String(t.id.dropFirst("spotify:track:".count))
        if let cached = artworkCache[tid] {
            withAnimation(Theme.spring) { artwork = cached.0; accent = cached.1 }
            return
        }
        Task { [weak self] in
            var imageURL: URL?
            if let url = URL(string: "https://open.spotify.com/oembed?url=https://open.spotify.com/track/\(tid)"),
               let (data, _) = try? await URLSession.shared.data(from: url),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let thumb = obj["thumbnail_url"] as? String {
                imageURL = URL(string: thumb)
            }
            if imageURL == nil {
                imageURL = await Self.artworkURLViaAppleScript().flatMap { URL(string: $0) }
            }
            guard let imageURL,
                  let (imgData, _) = try? await URLSession.shared.data(from: imageURL),
                  let img = NSImage(data: imgData) else { return }
            let color = Self.accentColor(from: imgData)
            guard let self else { return }
            self.cache(tid, img, color)
            if self.track?.id == t.id {
                withAnimation(Theme.spring) {
                    self.artwork = img
                    self.accent = color
                }
            }
        }
    }

    private func cache(_ id: String, _ img: NSImage, _ color: Color) {
        artworkCache[id] = (img, color)
        cacheOrder.append(id)
        if cacheOrder.count > 40 {
            artworkCache.removeValue(forKey: cacheOrder.removeFirst())
        }
    }

    nonisolated private static func artworkURLViaAppleScript() async -> String? {
        await withCheckedContinuation { cont in
            run("if application \"Spotify\" is running then tell application \"Spotify\" to return artwork url of current track") { out in
                cont.resume(returning: out)
            }
        }
    }

    /// Average color of the cover, pushed to be vivid enough to glow on black.
    nonisolated private static func accentColor(from data: Data) -> Color {
        guard let ci = CIImage(data: data),
              let filter = CIFilter(name: "CIAreaAverage", parameters: [
                kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent)]),
              let output = filter.outputImage else { return Theme.spotifyGreen }
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CIContext(options: [.workingColorSpace: NSNull()])
        ctx.render(output, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                   format: .RGBA8, colorSpace: nil)
        let ns = NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: Double(min(1, s * 1.35 + 0.12)), brightness: Double(max(0.78, b)))
    }
}
