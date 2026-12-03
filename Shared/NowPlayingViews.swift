import SwiftUI
import WidgetKit

struct NowPlayingEntryView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) var scheme
    @Environment(\.showsWidgetContainerBackground) var showsBackground
    let entry: NowPlayingEntry

    var body: some View {
        content
            // dark backgrounds need light text, whatever the system appearance
            .environment(\.colorScheme, entry.custom.background == .cover ? scheme : .dark)
            .environment(\.widgetCustom, entry.custom)
            .fontDesign(entry.custom.fontDesign(for: entry.design))
            .containerBackground(for: .widget) { background }
    }

    @ViewBuilder
    private var content: some View {
        if let track = entry.track, !showsBackground, family == .systemSmall {
            // StandBy (iPhone on the charger, sideways): big and simple
            StandByNowPlayingView(entry: entry, track: track)
        } else if let track = entry.track, entry.design == .cover, family == .accessoryCircular {
            CoverCircleView(entry: entry, track: track)
        } else if let track = entry.track, entry.design == .cover,
                  [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge].contains(family) {
            // Just the cover, like a photo
            PulseArtworkFill(image: track.artwork, palette: track.palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        } else if let track = entry.track, entry.design == .pulse,
           [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge].contains(family) {
            switch family {
            case .systemSmall: PulseSmallView(entry: entry, track: track)
            case .systemMedium: PulseMediumView(entry: entry, track: track)
            default: PulseLargeView(entry: entry, track: track)
            }
        } else if let track = entry.track {
            switch family {
            case .systemSmall: SmallNowPlayingView(entry: entry, track: track)
            case .systemLarge, .systemExtraLarge: LargeNowPlayingView(entry: entry, track: track)
            case .accessoryRectangular: RectangularNowPlayingView(entry: entry, track: track)
            case .accessoryCircular: CircularNowPlayingView(entry: entry, track: track)
            case .accessoryInline: Label("\(track.title) · \(track.artist)", systemImage: "music.note")
            default: MediumNowPlayingView(entry: entry, track: track)
            }
        } else {
            IdleView(family: family, spotifyConnected: entry.spotifyConnected, spotifyError: entry.spotifyError)
        }
    }

    private var bgPalette: Palette { entry.track?.palette ?? .idle }

    @ViewBuilder
    private var background: some View {
        switch family {
        case .accessoryCircular: AccessoryWidgetBackground()
        case .accessoryRectangular, .accessoryInline: Color.clear
        default:
            switch entry.custom.background {
            case .gradient:
                ZStack {
                    LinearGradient(colors: [bgPalette.accent, bgPalette.accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Color.black.opacity(0.4)
                }
            case .dark:
                ZStack {
                    Color(hex: 0x14142A)
                    RadialGradient(colors: [bgPalette.accent.opacity(0.3), .clear], center: .topLeading, startRadius: 0, endRadius: 260)
                }
            case .black:
                ZStack {
                    Color.black
                    RadialGradient(colors: [bgPalette.accent.opacity(0.18), .clear], center: .topLeading, startRadius: 0, endRadius: 240)
                }
            case .cover:
                if entry.design == .pulse, entry.track != nil {
                    PulseBackground(artwork: entry.track?.artwork, palette: bgPalette)
                } else {
                    ArtworkBackground(artwork: entry.track?.artwork, palette: bgPalette)
                }
            }
        }
    }
}

// MARK: - Home screen

struct StandByNowPlayingView: View {
    let entry: NowPlayingEntry
    let track: TrackInfo

    var body: some View {
        VStack(spacing: 8) {
            ArtworkView(image: track.artwork, palette: track.palette, size: 92, corner: 20)
            VStack(spacing: 1) {
                Text(track.title)
                    .font(.system(size: 15, weight: .bold))
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 12, weight: .medium))
                    .opacity(0.7)
                    .lineLimit(1)
            }
            LiveProgressBar(track: track, date: entry.date, accent: track.palette.accent)
                .frame(width: 110)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SmallNowPlayingView: View {
    let entry: NowPlayingEntry
    let track: TrackInfo
    @Environment(\.widgetCustom) private var custom

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                ArtworkView(image: track.artwork, palette: track.palette, size: 50, corner: 12)
                Spacer(minLength: 4)
                if custom.showControls {
                    PlayPauseButton(source: track.source, isPlaying: track.isPlaying, size: 13)
                }
            }
            Spacer(minLength: 4)
            EqualizerBadge(frame: entry.frame, isPlaying: track.isPlaying, accent: track.palette.accent,
                           source: track.source, compact: true)
            Text(track.title)
                .font(.system(size: 15, weight: .bold))
                .lineLimit(1)
                .padding(.top, 3)
            Text(track.artist)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
            if custom.wave != .hidden {
                WaveformView(seed: track.seed, barCount: 20, progress: entry.progress, frame: entry.frame,
                             isPlaying: track.isPlaying, accent: track.palette.accent)
                    .frame(height: 18)
                    .padding(.top, 6)
            } else {
                LiveProgressBar(track: track, date: entry.date, accent: track.palette.accent)
                    .padding(.top, 8)
            }
        }
        .foregroundStyle(.white)
        .padding(14)
    }
}

struct MediumNowPlayingView: View {
    let entry: NowPlayingEntry
    let track: TrackInfo
    @Environment(\.widgetCustom) private var custom

    var body: some View {
        HStack(spacing: 14) {
            ArtworkView(image: track.artwork, palette: track.palette, size: 122, corner: 16)

            VStack(alignment: .leading, spacing: 0) {
                EqualizerBadge(frame: entry.frame, isPlaying: track.isPlaying, accent: track.palette.accent,
                               source: track.source)
                Text(track.title)
                    .font(.system(size: 17, weight: .bold))
                    .lineLimit(1)
                    .padding(.top, 4)
                Text(track.artist)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if custom.wave != .hidden {
                    WaveformView(seed: track.seed, barCount: 30, progress: entry.progress, frame: entry.frame,
                                 isPlaying: track.isPlaying, accent: track.palette.accent)
                        .frame(height: 28)
                } else {
                    LiveProgressBar(track: track, date: entry.date, accent: track.palette.accent)
                        .padding(.bottom, 6)
                }
                HStack(spacing: 0) {
                    if custom.showTime {
                        ElapsedText(track: track, date: entry.date)
                            .frame(width: 34, alignment: .leading)
                    }
                    Spacer(minLength: 0)
                    if custom.showControls {
                        ControlButton(intent: PreviousTrackIntent(source: track.source), symbol: "backward.fill", size: 12)
                        PlayPauseButton(source: track.source, isPlaying: track.isPlaying, size: 13)
                        ControlButton(intent: NextTrackIntent(source: track.source), symbol: "forward.fill", size: 12)
                    }
                    Spacer(minLength: 0)
                    if custom.showTime {
                        RemainingText(track: track, date: entry.date)
                            .frame(width: 38, alignment: .trailing)
                    }
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.top, 4)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

struct LargeNowPlayingView: View {
    let entry: NowPlayingEntry
    let track: TrackInfo
    @Environment(\.widgetCustom) private var custom

    private var chips: [(text: String, symbol: String)] {
        var result: [(text: String, symbol: String)] = []
        if let device = track.deviceName { result.append((device, track.deviceSymbol)) }
        if let genre = track.genre { result.append((genre, "guitars.fill")) }
        if let year = track.year { result.append((String(year), "calendar")) }
        if track.playCount > 0 { result.append(("\(track.playCount)×", "play.circle.fill")) }
        if let popularity = track.popularity, popularity > 0 { result.append(("\(popularity)", "flame.fill")) }
        result.append((TimeFormat.clock(track.duration), "clock.fill"))
        return Array(result.prefix(4))
    }

    var body: some View {
        let accent = track.palette.accent

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                ZStack(alignment: .leading) {
                    VinylView(image: track.artwork, palette: track.palette, size: 104,
                              rotation: Double(entry.frame) * 48)
                        .offset(x: 40)
                    ArtworkView(image: track.artwork, palette: track.palette, size: 104, corner: 14)
                }
                .frame(width: 144, height: 104, alignment: .leading)

                VStack(alignment: .leading, spacing: 3) {
                    EqualizerBadge(frame: entry.frame, isPlaying: track.isPlaying, accent: accent, source: track.source)
                    Text(track.title)
                        .font(.system(size: 20, weight: .heavy))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Text(track.artist)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                    if !track.album.isEmpty {
                        Text(track.album)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                }
            }

            HStack(spacing: 6) {
                ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                    InfoChip(text: chip.text, symbol: chip.symbol)
                }
                Spacer(minLength: 0)
                // the heart lives here so the title keeps its full width
                if custom.showControls, let id = track.trackID, let liked = track.isLiked {
                    LikeButton(trackID: id, isLiked: liked, size: 14)
                        .frame(height: 22)
                }
            }
            .foregroundStyle(.white.opacity(0.9))
            .padding(.top, 12)

            Spacer(minLength: 6)

            if custom.wave != .hidden {
                WaveformView(seed: track.seed, barCount: 42, progress: entry.progress, frame: entry.frame,
                             isPlaying: track.isPlaying, accent: accent, mirrored: true)
                    .frame(height: 70)
            }

            LiveProgressBar(track: track, date: entry.date, accent: accent)
                .padding(.top, 6)

            if custom.showTime {
                HStack {
                    ElapsedText(track: track, date: entry.date)
                    Spacer()
                    RemainingText(track: track, date: entry.date)
                }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.7))
            .padding(.top, 3)
            }

            if custom.showControls {
            HStack {
                ControlButton(intent: ToggleShuffleIntent(source: track.source, isOn: track.shuffleOn), symbol: "shuffle", size: 13,
                              tint: track.shuffleOn ? accent : .white.opacity(0.5))
                Spacer()
                ControlButton(intent: PreviousTrackIntent(source: track.source), symbol: "backward.fill", size: 17)
                Spacer()
                PlayPauseButton(source: track.source, isPlaying: track.isPlaying, size: 19)
                Spacer()
                ControlButton(intent: NextTrackIntent(source: track.source), symbol: "forward.fill", size: 17)
                Spacer()
                ControlButton(intent: CycleRepeatIntent(source: track.source, current: track.repeatState), symbol: track.repeatSymbol, size: 13,
                              tint: track.repeatOn ? accent : .white.opacity(0.5))
            }
            .padding(.top, 2)
            }
        }
        .foregroundStyle(.white)
        .padding(18)
    }
}

// MARK: - Lock screen

struct RectangularNowPlayingView: View {
    let entry: NowPlayingEntry
    let track: TrackInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: track.isPlaying ? "waveform" : "pause.fill")
                    .font(.system(size: 11, weight: .bold))
                Text(track.title)
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
            }
            .widgetAccentable()
            Text(track.artist)
                .font(.system(size: 12, weight: .medium))
                .opacity(0.75)
                .lineLimit(1)
            WaveformView(seed: track.seed, barCount: 26, progress: entry.progress, frame: entry.frame,
                         isPlaying: track.isPlaying, accent: .white, monochrome: true)
                .frame(height: 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CircularNowPlayingView: View {
    let entry: NowPlayingEntry
    let track: TrackInfo

    var body: some View {
        Gauge(value: entry.progress) {
            Image(systemName: "music.note")
        } currentValueLabel: {
            Image(systemName: track.isPlaying ? "waveform" : "pause.fill")
                .font(.system(size: 16, weight: .bold))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
    }
}

/// Lock Screen circle: the cover inside a progress ring.
struct CoverCircleView: View {
    let entry: NowPlayingEntry
    let track: TrackInfo

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.25), lineWidth: 3)
            Circle()
                .trim(from: 0, to: entry.progress)
                .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            PulseArtworkFill(image: track.artwork, palette: track.palette)
                .clipShape(Circle())
                .padding(5)
        }
    }
}

// MARK: - Nothing playing

struct IdleView: View {
    static let connectURL = URL(string: "skytify://spotify/connect")!

    let family: WidgetFamily
    var spotifyConnected = false
    var spotifyError: String? = nil
    var palette: Palette { .idle }

    private var hint: String {
        if let spotifyError { return spotifyError }
        if spotifyConnected { return "Включи трек в Spotify или «Музыке» — виджет оживёт" }
        if !SpotifySessionStore.usesSharedContainer {
            return family == .systemSmall
                ? "Открой SkyTify и скопируй ключ для виджета"
                : "Включи трек в «Музыке» или открой SkyTify и скопируй ключ Spotify для виджета"
        }
        return family == .systemSmall
            ? "Нажми, чтобы подключить Spotify"
            : "Включи трек в «Музыке» или нажми сюда, чтобы подключить Spotify"
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label("Ничего не играет", systemImage: "music.note")
        case .accessoryCircular:
            Image(systemName: "music.note").font(.system(size: 22, weight: .semibold))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Тишина в эфире", systemImage: "music.note").font(.system(size: 14, weight: .bold))
                Text(spotifyConnected ? "Включи трек в Spotify" : "Включи трек в «Музыке»")
                    .font(.system(size: 12)).opacity(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: family == .systemSmall ? .leading : .center, spacing: 6) {
                HStack {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(palette.accent)
                    Spacer()
                    if spotifyConnected {
                        SpotifyTag()
                    } else {
                        PlayPauseButton(source: .appleMusic, isPlaying: false, size: 13)
                    }
                }
                Spacer(minLength: 0)
                Text("Тишина в эфире")
                    .font(.system(size: family == .systemSmall ? 15 : 18, weight: .bold))
                Text(hint)
                    .font(.system(size: family == .systemSmall ? 11 : 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .multilineTextAlignment(family == .systemSmall ? .leading : .center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                WaveformView(seed: 7, barCount: family == .systemSmall ? 20 : 36, progress: 0, frame: 0,
                             isPlaying: false, accent: palette.accent)
                    .frame(height: family == .systemLarge ? 60 : 20)
                    .opacity(0.6)
                    .padding(.top, 4)
            }
            .foregroundStyle(.white)
            .padding(16)
            .widgetURL(spotifyConnected ? nil : Self.connectURL)
        }
    }
}
