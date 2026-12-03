import AVFoundation
import MediaPlayer
import SwiftUI
import WidgetKit

/// "Instant update": keeps SkyTify alive in the background with a silent,
/// mixable audio session. While an app has an active audio session iOS
/// doesn't limit how often it reloads its widgets, so a track change shows
/// up within seconds instead of whenever the system gets to it.
@MainActor
final class LiveUpdater: ObservableObject {
    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            applyRunning()
        }
    }

    /// Other features (sleep timer) can keep the background watcher running.
    private var holds = Set<String>()

    func hold(_ reason: String, _ on: Bool) {
        if on { holds.insert(reason) } else { holds.remove(reason) }
        applyRunning()
    }

    private func applyRunning() {
        let shouldRun = isEnabled || !holds.isEmpty
        if shouldRun && loop == nil { start() }
        if !shouldRun && loop != nil { stop() }
    }
    @Published private(set) var isRunning = false
    @Published private(set) var lastChange: Date?

    private static let enabledKey = "LiveUpdateEnabled"
    private var player: AVAudioPlayer?
    private var loop: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var lastSignature: String?

    init() {
        isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        if isEnabled { start() }
    }

    // MARK: Lifecycle

    private func start() {
        guard loop == nil else { return }
        startSilentAudio()

        let music = MPMusicPlayerController.systemMusicPlayer
        music.beginGeneratingPlaybackNotifications()
        let names: [Notification.Name] = [
            .MPMusicPlayerControllerNowPlayingItemDidChange,
            .MPMusicPlayerControllerPlaybackStateDidChange,
        ]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor [weak self] in await self?.check() }
            })
        }
        // A call or Siri stops our audio; start it again afterwards.
        observers.append(NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.ended.rawValue else { return }
            Task { @MainActor [weak self] in self?.startSilentAudio() }
        })

        loop = Task { [weak self] in
            while !Task.isCancelled {
                let somethingPlaying = await self?.check() ?? false
                // Check often while music plays, less often when it's quiet.
                let seconds: UInt64 = somethingPlaying ? 3 : 10
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            }
        }
        isRunning = true
    }

    private func stop() {
        loop?.cancel()
        loop = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        isRunning = false
    }

    // MARK: Watching

    /// Reloads the widget when the track, play state, shuffle or repeat changed.
    /// Returns whether something is playing.
    @discardableResult
    private func check() async -> Bool {
        var parts: [String] = []
        var playing = false

        var appleObservation: PlaybackObservation?
        var spotifyObservation: PlaybackObservation?

        let music = MPMusicPlayerController.systemMusicPlayer
        if let item = music.nowPlayingItem {
            let isPlaying = music.playbackState == .playing
            playing = playing || isPlaying
            parts.append("a|\(item.persistentID)|\(isPlaying)|\(music.shuffleMode.rawValue)|\(music.repeatMode.rawValue)")
            appleObservation = PlaybackObservation(
                source: .appleMusic,
                // Same names as the widget's MusicReader, so both paths log one track.
                title: item.title.nonEmpty ?? "Без названия",
                artist: item.artist.nonEmpty ?? item.albumArtist.nonEmpty ?? "Неизвестный исполнитель",
                album: item.albumTitle ?? "",
                duration: item.playbackDuration,
                isPlaying: isPlaying
            )
        }

        if SpotifySessionStore.load() != nil, let state = try? await SpotifyAPI.playerState() {
            playing = playing || state.is_playing
            parts.append("s|\(state.item?.name ?? "-")|\(state.item?.duration_ms ?? 0)|\(state.is_playing)|\(state.shuffle_state ?? false)|\(state.repeat_state ?? "")")
            if let item = state.item {
                let images = (item.album?.images ?? []).sorted { ($0.width ?? 0) < ($1.width ?? 0) }
                spotifyObservation = PlaybackObservation(
                    source: .spotify,
                    title: item.name,
                    artist: (item.artists?.map(\.name).joined(separator: ", ")).nonEmpty ?? item.show?.name ?? "Spotify",
                    album: item.album?.name ?? "",
                    duration: Double(item.duration_ms) / 1000,
                    isPlaying: state.is_playing,
                    artworkURL: (images.first { ($0.width ?? 0) >= 250 } ?? images.last)?.url,
                    uri: item.uri
                )
            }
        }

        ListeningLog.shared.observe(ListeningLog.pick(spotify: spotifyObservation, apple: appleObservation))

        let signature = parts.joined(separator: "#")
        if signature != lastSignature {
            if lastSignature != nil {
                WidgetCenter.shared.reloadAllTimelines()
                lastChange = Date()
                // Lock Screen / Dynamic Island follow the change too
                let now = await NowPlayingSource.current()
                LiveActivityManager.shared.update(with: now.track)
            }
            lastSignature = signature
        }
        return playing
    }

    // MARK: Silent audio

    private func startSilentAudio() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            if player == nil {
                let player = try AVAudioPlayer(data: Self.silentWAV)
                player.numberOfLoops = -1
                player.volume = 0
                self.player = player
            }
            player?.play()
        } catch {
            isRunning = false
        }
    }

    /// One second of silence: 8 kHz, 8-bit mono PCM.
    private static let silentWAV: Data = {
        let sampleRate: UInt32 = 8000
        let samples = Data(repeating: 0x80, count: Int(sampleRate))
        func le<T: FixedWidthInteger>(_ value: T) -> Data {
            withUnsafeBytes(of: value.littleEndian) { Data($0) }
        }
        var wav = Data("RIFF".utf8)
        wav += le(UInt32(36 + samples.count))
        wav += Data("WAVEfmt ".utf8)
        wav += le(UInt32(16))          // fmt chunk size
        wav += le(UInt16(1))           // PCM
        wav += le(UInt16(1))           // mono
        wav += le(sampleRate)          // sample rate
        wav += le(sampleRate)          // byte rate
        wav += le(UInt16(1))           // block align
        wav += le(UInt16(8))           // bits per sample
        wav += Data("data".utf8)
        wav += le(UInt32(samples.count))
        wav += samples
        return wav
    }()
}
