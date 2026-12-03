import AppIntents
import MediaPlayer

/// Buttons in the widget run these intents (iOS 17 interactive widgets).
/// Each one knows which player it controls: the Music app locally, or
/// Spotify through its Web API (playback control needs Spotify Premium).
/// WidgetKit reloads the timeline afterwards; the short pause lets the
/// player update its state first.

private func settle(_ milliseconds: UInt64) async {
    try? await Task.sleep(nanoseconds: milliseconds * 1_000_000)
}

struct TogglePlaybackIntent: AppIntent {
    static let title: LocalizedStringResource = "Пауза / воспроизведение"
    static let isDiscoverable = false

    @Parameter(title: "Источник") var source: String
    @Parameter(title: "Играет") var isPlaying: Bool

    init() {}

    init(source: TrackSource, isPlaying: Bool) {
        self.source = source.rawValue
        self.isPlaying = isPlaying
    }

    func perform() async throws -> some IntentResult {
        if source == TrackSource.spotify.rawValue {
            try? await SpotifyAPI.send(isPlaying ? .pause : .play)
            await settle(700)
        } else {
            await MainActor.run {
                let player = MPMusicPlayerController.systemMusicPlayer
                if player.playbackState == .playing {
                    player.pause()
                } else {
                    player.play()
                }
            }
            await settle(350)
        }
        return .result()
    }
}

struct NextTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Следующий трек"
    static let isDiscoverable = false

    @Parameter(title: "Источник") var source: String

    init() {}

    init(source: TrackSource) {
        self.source = source.rawValue
    }

    func perform() async throws -> some IntentResult {
        if source == TrackSource.spotify.rawValue {
            try? await SpotifyAPI.send(.next)
            await settle(900)
        } else {
            await MainActor.run { MPMusicPlayerController.systemMusicPlayer.skipToNextItem() }
            await settle(450)
        }
        return .result()
    }
}

struct PreviousTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Предыдущий трек"
    static let isDiscoverable = false

    @Parameter(title: "Источник") var source: String

    init() {}

    init(source: TrackSource) {
        self.source = source.rawValue
    }

    func perform() async throws -> some IntentResult {
        if source == TrackSource.spotify.rawValue {
            try? await SpotifyAPI.send(.previous)
            await settle(900)
        } else {
            await MainActor.run {
                let player = MPMusicPlayerController.systemMusicPlayer
                // Like the Music app: first tap restarts the song, a quick second tap goes back.
                if player.currentPlaybackTime > 3 {
                    player.skipToBeginning()
                } else {
                    player.skipToPreviousItem()
                }
            }
            await settle(450)
        }
        return .result()
    }
}

struct ToggleShuffleIntent: AppIntent {
    static let title: LocalizedStringResource = "Перемешать"
    static let isDiscoverable = false

    @Parameter(title: "Источник") var source: String
    @Parameter(title: "Включено") var isOn: Bool

    init() {}

    init(source: TrackSource, isOn: Bool) {
        self.source = source.rawValue
        self.isOn = isOn
    }

    func perform() async throws -> some IntentResult {
        if source == TrackSource.spotify.rawValue {
            try? await SpotifyAPI.send(.shuffle(!isOn))
            await settle(600)
        } else {
            await MainActor.run {
                let player = MPMusicPlayerController.systemMusicPlayer
                let on = player.shuffleMode == .songs || player.shuffleMode == .albums
                player.shuffleMode = on ? .off : .songs
            }
            await settle(250)
        }
        return .result()
    }
}

struct CycleRepeatIntent: AppIntent {
    static let title: LocalizedStringResource = "Повтор"
    static let isDiscoverable = false

    @Parameter(title: "Источник") var source: String
    @Parameter(title: "Сейчас") var current: String

    init() {}

    init(source: TrackSource, current: RepeatState) {
        self.source = source.rawValue
        self.current = current.rawValue
    }

    func perform() async throws -> some IntentResult {
        if source == TrackSource.spotify.rawValue {
            // off -> whole playlist -> one track -> off
            let next: String
            switch RepeatState(rawValue: current) ?? .off {
            case .off: next = "context"
            case .all: next = "track"
            case .one: next = "off"
            }
            try? await SpotifyAPI.send(.repeatMode(next))
            await settle(600)
        } else {
            await MainActor.run {
                let player = MPMusicPlayerController.systemMusicPlayer
                switch player.repeatMode {
                case .all: player.repeatMode = .one
                case .one: player.repeatMode = .none
                default: player.repeatMode = .all
                }
            }
            await settle(250)
        }
        return .result()
    }
}

struct ToggleLikeIntent: AppIntent {
    static let title: LocalizedStringResource = "Нравится"
    static let isDiscoverable = false

    @Parameter(title: "Трек") var trackID: String
    @Parameter(title: "Уже нравится") var isLiked: Bool

    init() {}

    init(trackID: String, isLiked: Bool) {
        self.trackID = trackID
        self.isLiked = isLiked
    }

    func perform() async throws -> some IntentResult {
        try? await SpotifyAPI.setSaved(!isLiked, trackID: trackID)
        await settle(500)
        return .result()
    }
}

/// Which player a Control Center button should act on.
enum SmartPlayer {
    /// Spotify if it's playing (or ready), otherwise the Music app.
    static func pickSpotify() async -> (spotify: Bool, playing: Bool) {
        if SpotifySessionStore.load() != nil, let state = try? await SpotifyAPI.playerState() {
            if state.is_playing { return (true, true) }
            let musicPlaying = await MainActor.run { MPMusicPlayerController.systemMusicPlayer.playbackState == .playing }
            if musicPlaying { return (false, true) }
            return (true, false)
        }
        let musicPlaying = await MainActor.run { MPMusicPlayerController.systemMusicPlayer.playbackState == .playing }
        return (false, musicPlaying)
    }
}

struct SmartPlayPauseIntent: AppIntent {
    static let title: LocalizedStringResource = "SkyTify: пауза или старт"
    static let description = IntentDescription("Ставит на паузу или продолжает то, что играет в Spotify или «Музыке».")

    func perform() async throws -> some IntentResult {
        let target = await SmartPlayer.pickSpotify()
        if target.spotify {
            try? await SpotifyAPI.send(target.playing ? .pause : .play)
        } else {
            await MainActor.run {
                let player = MPMusicPlayerController.systemMusicPlayer
                if target.playing { player.pause() } else { player.play() }
            }
        }
        await settle(400)
        return .result()
    }
}

struct SmartNextIntent: AppIntent {
    static let title: LocalizedStringResource = "SkyTify: следующий трек"
    static let description = IntentDescription("Переключает на следующий трек в Spotify или «Музыке».")

    func perform() async throws -> some IntentResult {
        let target = await SmartPlayer.pickSpotify()
        if target.spotify {
            try? await SpotifyAPI.send(.next)
        } else {
            await MainActor.run { MPMusicPlayerController.systemMusicPlayer.skipToNextItem() }
        }
        await settle(400)
        return .result()
    }
}

/// Starts a track, album or playlist in Spotify (widget buttons). Needs Premium.
struct PlaySpotifyIntent: AppIntent {
    static let title: LocalizedStringResource = "Включить в Spotify"
    static let isDiscoverable = false

    @Parameter(title: "Ссылка Spotify") var uri: String

    init() {}

    init(uri: String) {
        self.uri = uri
    }

    func perform() async throws -> some IntentResult {
        try? await SpotifyAPI.play(uri: uri)
        await settle(900)
        return .result()
    }
}
