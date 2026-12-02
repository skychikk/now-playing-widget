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
