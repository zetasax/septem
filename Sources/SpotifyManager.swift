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

    private(set) var position: Double = 0
    private var positionDate = Date()

    var onStateChange: ((TrackInfo?, Bool) -> Void)?
    var onNewTrack: ((TrackInfo) -> Void)?

    private var artworkCache: [String: (NSImage, Color)] = [:]
    private var cacheOrder: [String] = []
    private var observers: [NSObjectProtocol] = []

    func start() {
        isRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == Self.bundleID }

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
            loadArtwork(for: t)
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
        isPlaying.toggle() // optimistic, Spotify confirms with its notification
        Self.run("tell application \"Spotify\" to playpause")
    }

    func pause() {
        guard isPlaying else { return }
        position = currentPosition(at: Date())
        positionDate = Date()
        isPlaying = false
        Self.run("tell application \"Spotify\" to pause")
    }

    func next() { Self.run("tell application \"Spotify\" to next track") }
    func previous() { Self.run("tell application \"Spotify\" to previous track") }

    func seek(to seconds: Double) {
        let s = max(0, seconds)
        position = s
        positionDate = Date()
        objectWillChange.send()
        Self.run("tell application \"Spotify\" to set player position to \(Int(s))")
    }

    func openSpotify() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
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
