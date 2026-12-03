import MediaPlayer
import SwiftUI
import WidgetKit

enum TrackSource: String {
    case appleMusic
    case spotify
}

enum RepeatState: String {
    case off, all, one
}

/// A snapshot of the track that is playing right now.
struct TrackInfo {
    let source: TrackSource
    let title: String
    let artist: String
    let album: String
    let genre: String?
    let year: Int?
    let playCount: Int
    let popularity: Int?
    let deviceName: String?
    let deviceType: String?
    let duration: TimeInterval
    /// When the track would have started if it had played without pauses.
    let startDate: Date
    let elapsedAtSnapshot: TimeInterval
    let isPlaying: Bool
    let shuffleOn: Bool
    let repeatState: RepeatState
    let artwork: UIImage?
    var palette: Palette
    /// Stable per-track seed: the same song always gets the same waveform.
    let seed: UInt64
    var artworkURL: String? = nil
    var uri: String? = nil
    /// Spotify track ID (for the heart) and whether it's in "Liked Songs".
    var trackID: String? = nil
    var isLiked: Bool? = nil

    var endDate: Date { startDate.addingTimeInterval(duration) }

    func elapsed(at date: Date) -> TimeInterval {
        guard isPlaying else { return elapsedAtSnapshot }
        return min(duration, max(0, date.timeIntervalSince(startDate)))
    }

    func progress(at date: Date) -> Double {
        duration > 0 ? elapsed(at: date) / duration : 0
    }

    var repeatOn: Bool { repeatState != .off }
    var repeatSymbol: String { repeatState == .one ? "repeat.1" : "repeat" }

    var deviceSymbol: String {
        switch deviceType?.lowercased() {
        case "computer": return "laptopcomputer"
        case "smartphone": return "iphone"
        case "tablet": return "ipad"
        case "tv", "castvideo": return "tv"
        case "speaker", "castaudio", "avr", "stb", "audiodongle": return "hifispeaker.fill"
        case "automobile": return "car.fill"
        case "gameconsole": return "gamecontroller.fill"
        default: return "speaker.wave.2.fill"
        }
    }
}

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    var track: TrackInfo?
    /// Animation frame: drives the bouncing bars, equalizer and vinyl spin.
    let frame: Int
    var spotifyConnected = false
    var spotifyError: String? = nil
    var design: WidgetDesign = .classic
    var custom = WidgetCustomization()

    var progress: Double { track?.progress(at: date) ?? 0 }
}

struct NowPlayingProvider: AppIntentTimelineProvider {
    /// Seconds between animation frames while a track plays.
    static let step: TimeInterval = 2

    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), track: .sample, frame: 0)
    }

    func snapshot(for configuration: SkyTifyWidgetConfig, in context: Context) async -> NowPlayingEntry {
        if context.isPreview {
            return configuration.styled(NowPlayingEntry(date: Date(), track: .sample, frame: 0))
        }
        SpotifySessionStore.adoptWidgetKey(configuration.spotifyKey)
        let now = await NowPlayingSource.current()
        return configuration.styled(NowPlayingEntry(date: Date(), track: now.track ?? .sample, frame: 0,
                                                          spotifyConnected: now.spotifyConnected))
    }

    func timeline(for configuration: SkyTifyWidgetConfig, in context: Context) async -> Timeline<NowPlayingEntry> {
        SpotifySessionStore.adoptWidgetKey(configuration.spotifyKey)
        let now = await NowPlayingSource.current()
        let timeline = Self.timeline(for: now, at: Date())
        return Timeline(entries: timeline.entries.map { configuration.styled($0) }, policy: timeline.policy)
    }

    static func timeline(for now: NowPlayingSource.Result, at date: Date) -> Timeline<NowPlayingEntry> {
        guard let track = now.track else {
            let idle = NowPlayingEntry(date: date, track: nil, frame: 0,
                                       spotifyConnected: now.spotifyConnected, spotifyError: now.spotifyError)
            return Timeline(entries: [idle], policy: .after(date.addingTimeInterval(15 * 60)))
        }

        guard track.isPlaying else {
            let paused = NowPlayingEntry(date: date, track: track, frame: 0, spotifyConnected: now.spotifyConnected)
            return Timeline(entries: [paused], policy: .after(date.addingTimeInterval(10 * 60)))
        }

        // One frame every `step` seconds until the end of the track (capped),
        // then ask for a fresh timeline to pick up the next song.
        let remaining = max(0, track.endDate.timeIntervalSince(date))
        let count = min(Int(remaining / step), 150)
        let entries = (0...count).map { i -> NowPlayingEntry in
            let frameDate = date.addingTimeInterval(Double(i) * step)
            return NowPlayingEntry(date: frameDate, track: track, frame: Int(track.elapsed(at: frameDate) / step),
                                   spotifyConnected: now.spotifyConnected)
        }
        let reload = min(track.endDate, date.addingTimeInterval(Double(count + 1) * step))
        return Timeline(entries: entries, policy: .after(reload.addingTimeInterval(2)))
    }
}

/// Picks what to show: whatever is playing, Spotify first; otherwise the paused track.
enum NowPlayingSource {
    struct Result {
        var track: TrackInfo?
        var spotifyConnected: Bool
        var spotifyError: String?
    }

    static func current() async -> Result {
        let apple = await MainActor.run { MusicReader.current() }
        let connected = SpotifySessionStore.load() != nil

        var spotify: TrackInfo?
        var spotifyError: String?
        if connected {
            do {
                spotify = try await SpotifyReader.current()
            } catch {
                spotifyError = error.localizedDescription
            }
        }

        let track: TrackInfo?
        if let spotify, spotify.isPlaying {
            track = spotify
        } else if let apple, apple.isPlaying {
            track = apple
        } else {
            track = spotify ?? apple
        }
        // Login can be cleared during a failed token refresh.
        return Result(track: track, spotifyConnected: SpotifySessionStore.load() != nil, spotifyError: spotifyError)
    }
}

enum MusicReader {
    static func current() -> TrackInfo? {
        let player = MPMusicPlayerController.systemMusicPlayer
        guard let item = player.nowPlayingItem else { return nil }

        let title = item.title.nonEmpty ?? "Без названия"
        let artist = item.artist.nonEmpty ?? item.albumArtist.nonEmpty ?? "Неизвестный исполнитель"
        let duration = item.playbackDuration > 0 ? item.playbackDuration : 180

        var elapsed = player.currentPlaybackTime
        if !elapsed.isFinite || elapsed < 0 { elapsed = 0 }
        elapsed = min(elapsed, duration)

        let artwork = item.artwork?
            .image(at: CGSize(width: 320, height: 320))?
            .downscaled(maxSide: 320)
        let seed = StableHash.of("\(title)|\(artist)")
        let shuffle = player.shuffleMode
        let repeatState: RepeatState
        switch player.repeatMode {
        case .all: repeatState = .all
        case .one: repeatState = .one
        default: repeatState = .off
        }

        return TrackInfo(
            source: .appleMusic,
            title: title,
            artist: artist,
            album: item.albumTitle ?? "",
            genre: item.genre.nonEmpty,
            year: item.releaseDate.map { Calendar.current.component(.year, from: $0) },
            playCount: item.playCount,
            popularity: nil,
            deviceName: nil,
            deviceType: nil,
            duration: duration,
            startDate: Date().addingTimeInterval(-elapsed),
            elapsedAtSnapshot: elapsed,
            isPlaying: player.playbackState == .playing,
            shuffleOn: shuffle == .songs || shuffle == .albums,
            repeatState: repeatState,
            artwork: artwork,
            palette: artwork.flatMap { Palette(image: $0) } ?? Palette.preset(seed: seed),
            seed: seed
        )
    }
}

enum SpotifyReader {
    /// nil when nothing is playing on any of the user's devices.
    static func current() async throws -> TrackInfo? {
        guard let state = try await SpotifyAPI.playerState(), let item = state.item else { return nil }

        let title = item.name
        let artist = (item.artists?.map(\.name).joined(separator: ", ")).nonEmpty
            ?? item.show?.name ?? "Spotify"
        let duration = item.duration_ms > 0 ? Double(item.duration_ms) / 1000 : 180
        let elapsed = min(duration, max(0, Double(state.progress_ms ?? 0) / 1000))

        let images = item.album?.images ?? item.show?.images ?? item.images ?? []
        let bySize = images.sorted { ($0.width ?? 0) < ($1.width ?? 0) }
        let picked = bySize.first { ($0.width ?? 0) >= 250 } ?? bySize.last
        var artwork: UIImage?
        if let link = picked?.url, let url = URL(string: link),
           let download = try? await URLSession.shared.data(from: url) {
            artwork = UIImage(data: download.0)?.downscaled(maxSide: 320)
        }

        var isLiked: Bool?
        if let id = item.id, item.uri?.hasPrefix("spotify:track:") == true {
            isLiked = try? await SpotifyAPI.isSaved(trackID: id)
        }

        let seed = StableHash.of("\(title)|\(artist)")
        let repeatState: RepeatState
        switch state.repeat_state {
        case "context": repeatState = .all
        case "track": repeatState = .one
        default: repeatState = .off
        }

        return TrackInfo(
            source: .spotify,
            title: title,
            artist: artist,
            album: item.album?.name ?? item.show?.name ?? "",
            genre: nil,
            year: item.album?.release_date.flatMap { Int($0.prefix(4)) },
            playCount: 0,
            popularity: item.popularity,
            deviceName: state.device?.name,
            deviceType: state.device?.type,
            duration: duration,
            startDate: Date().addingTimeInterval(-elapsed),
            elapsedAtSnapshot: elapsed,
            isPlaying: state.is_playing,
            shuffleOn: state.shuffle_state ?? false,
            repeatState: repeatState,
            artwork: artwork,
            palette: artwork.flatMap { Palette(image: $0) } ?? Palette.preset(seed: seed),
            seed: seed,
            artworkURL: picked?.url,
            uri: item.uri,
            trackID: item.id,
            isLiked: isLiked
        )
    }
}

extension TrackInfo {
    static var sample: TrackInfo {
        let seed = StableHash.of("Северное сияние|SkyTify")
        return TrackInfo(
            source: .spotify,
            title: "Северное сияние",
            artist: "SkyTify",
            album: "Ночной эфир",
            genre: "Synthwave",
            year: 2026,
            playCount: 0,
            popularity: 87,
            deviceName: "iPhone",
            deviceType: "Smartphone",
            duration: 214,
            startDate: Date().addingTimeInterval(-83),
            elapsedAtSnapshot: 83,
            isPlaying: true,
            shuffleOn: false,
            repeatState: .all,
            artwork: nil,
            palette: .preset(seed: seed),
            seed: seed
        )
    }
}

extension Optional where Wrapped == String {
    var nonEmpty: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}

extension UIImage {
    /// Widgets have a tight memory budget, so artwork is kept small.
    func downscaled(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > 0 else { return self }
        let scale = min(1, maxSide / longest)
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
