import SwiftUI
import WidgetKit

/// Demo / screenshot mode, switched on only by launch arguments
/// (`-SKYTIFY_DEMO 1`). Used to check every screen in the iOS Simulator
/// without a real Spotify account. Nothing is saved in this mode.
enum ScreenshotMode {
    private static let arguments = ProcessInfo.processInfo.arguments

    static func value(_ key: String) -> String? {
        guard let index = arguments.firstIndex(of: "-\(key)"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static let isDemo = value("SKYTIFY_DEMO") == "1"
    static let tab = value("SKYTIFY_TAB")
    static let screen = value("SKYTIFY_SCREEN")
    static let page = Int(value("SKYTIFY_PAGE") ?? "") ?? 0

    static var anchor: UnitPoint? {
        switch value("SKYTIFY_ANCHOR") {
        case "bottom": return .bottom
        case "center": return .center
        default: return nil
        }
    }

    private static let launch = Date()

    /// The demo track, playing, with Spotify extras.
    static func demoTrack(now: Date = Date()) -> TrackInfo {
        var track = DemoTrack.all[0].track(elapsed: 84 + now.timeIntervalSince(launch), playing: true, now: now, source: .spotify)
        track.trackID = "demo"
        track.isLiked = true
        return track
    }

    static let demoSongs: [(String, String)] = [
        ("Midnight Drive", "Neon Coast"), ("Ocean Eyes", "Blue Hour"), ("Golden Hour", "Sunset Club"),
        ("Velvet Static", "Neon Coast"), ("Low Tide", "Blue Hour"), ("Paper Planes", "Mira Vale"),
        ("Afterglow", "Sunset Club"), ("Signal Lost", "Echo Park"), ("Northern Lights", "Mira Vale"),
        ("Glass Hearts", "Echo Park"), ("Slow Motion", "Kairo"), ("City Rain", "Kairo"),
    ]

    /// Three weeks of plausible listening.
    static func demoPlays() -> [Play] {
        var rng = SplitMix64(state: 2026)
        var plays: [Play] = []
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        for dayOffset in 0..<21 {
            guard let day = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { continue }
            let count = 6 + Int(rng.nextDouble() * 18)
            for _ in 0..<count {
                let favourite = rng.nextDouble() < 0.45
                let song = demoSongs[favourite ? Int(rng.nextDouble() * 3) : Int(rng.nextDouble() * Double(demoSongs.count))]
                let hour = [8, 9, 13, 18, 19, 20, 21, 22, 23, 0][Int(rng.nextDouble() * 10)]
                let start = day.addingTimeInterval(Double(hour) * 3600 + rng.nextDouble() * 3400)
                guard start < Date() else { continue }
                let duration = 150 + rng.nextDouble() * 110
                plays.append(Play(
                    source: rng.nextDouble() < 0.75 ? TrackSource.spotify.rawValue : TrackSource.appleMusic.rawValue,
                    title: song.0, artist: song.1, album: "", duration: duration,
                    startedAt: start, listened: duration * (0.7 + rng.nextDouble() * 0.3),
                    artworkURL: nil, uri: nil
                ))
            }
        }
        return plays.sorted { $0.startedAt > $1.startedAt }
    }

    static var demoArtists: [SpotifyAPI.TopArtist] {
        ["Neon Coast", "Blue Hour", "Sunset Club", "Mira Vale", "Echo Park", "Kairo", "Nova", "Polar"].enumerated().map {
            SpotifyAPI.TopArtist(id: "\($0.offset)", name: $0.element, uri: nil, images: nil,
                                 genres: ["synthwave", "indie pop"], popularity: 70)
        }
    }

    static var demoTracks: [SpotifyAPI.PlayerState.Item] {
        demoSongs.map {
            SpotifyAPI.PlayerState.Item(id: nil, uri: nil, name: $0.0, duration_ms: 210_000, explicit: false, popularity: 70,
                                        artists: [SpotifyAPI.PlayerState.Artist(name: $0.1)], album: nil, show: nil, images: nil)
        }
    }
}

// MARK: - Widget gallery (simulator screenshots)

/// All widgets side by side, as they appear on the Home and Lock Screen.
struct WidgetGalleryView: View {
    let page: Int

    private var track: TrackInfo { ScreenshotMode.demoTrack() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                switch page {
                case 1: pulsePage
                case 2: extrasPage
                case 3: lockPage
                default: classicPage
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(
            LinearGradient(colors: [Color(hex: 0x2E1065), Color(hex: 0x0B0B1F), Color(hex: 0x0E7490)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        )
        .foregroundStyle(.white)
    }

    private func entry(_ design: WidgetDesign, _ custom: WidgetCustomization = WidgetCustomization()) -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), track: track, frame: 3, spotifyConnected: true, design: design, custom: custom)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.caption.weight(.bold)).opacity(0.7)
    }

    /// One widget in its real size, with the same background as on the Home Screen.
    private func widget<Content: View>(_ size: CGSize, entry: NowPlayingEntry, @ViewBuilder content: () -> Content) -> some View {
        ZStack {
            if entry.design == .pulse {
                PulseBackground(artwork: entry.track?.artwork, palette: entry.track?.palette ?? .idle)
            } else {
                ArtworkBackground(artwork: entry.track?.artwork, palette: entry.track?.palette ?? .idle)
            }
            content()
        }
        .environment(\.widgetCustom, entry.custom)
        .fontDesign(entry.custom.fontDesign(for: entry.design))
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var small: CGSize { CGSize(width: 170, height: 170) }
    private var medium: CGSize { CGSize(width: 364, height: 170) }
    private var large: CGSize { CGSize(width: 364, height: 382) }

    @ViewBuilder
    private var classicPage: some View {
        label("Классический · средний")
        widget(medium, entry: entry(.classic)) { MediumNowPlayingView(entry: entry(.classic), track: track) }
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                label("Маленький")
                widget(small, entry: entry(.classic)) { SmallNowPlayingView(entry: entry(.classic), track: track) }
            }
            VStack(alignment: .leading, spacing: 6) {
                label("Только обложка")
                widget(small, entry: entry(.cover)) {
                    PulseArtworkFill(image: track.artwork, palette: track.palette)
                        .frame(width: small.width, height: small.height)
                        .clipped()
                }
            }
        }
        label("Классический · большой")
        widget(large, entry: entry(.classic)) { LargeNowPlayingView(entry: entry(.classic), track: track) }
    }

    @ViewBuilder
    private var pulsePage: some View {
        label("Pulse · средний")
        widget(medium, entry: entry(.pulse)) { PulseMediumView(entry: entry(.pulse), track: track) }
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                label("Pulse · маленький")
                widget(small, entry: entry(.pulse)) { PulseSmallView(entry: entry(.pulse), track: track) }
            }
            VStack(alignment: .leading, spacing: 6) {
                label("Точки, круг, мятный")
                let custom = WidgetCustomization(wave: .dots, accent: .mint, background: .black, cover: .circle)
                widget(small, entry: entry(.classic, custom)) { SmallNowPlayingView(entry: entry(.classic, custom), track: track) }
            }
        }
        label("Pulse · большой")
        widget(large, entry: entry(.pulse)) { PulseLargeView(entry: entry(.pulse), track: track) }
    }

    @ViewBuilder
    private var extrasPage: some View {
        let items = ScreenshotMode.demoSongs.prefix(6).map {
            ListItem(title: $0.0, artist: $0.1, image: nil, uri: nil)
        }
        label("Списки · далее в очереди")
        listWidget(ListsEntry(date: Date(), kind: .upNext, items: Array(items.prefix(3)), message: nil, palette: track.palette), size: medium)
        label("Списки · мои плейлисты")
        listWidget(ListsEntry(date: Date(), kind: .playlists, items: ScreenshotMode.demoSongs.prefix(4).map {
            ListItem(title: $0.1, artist: "", image: nil, uri: "spotify:playlist:demo")
        }, message: nil, palette: track.palette), size: medium)
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                label("Сегодня")
                TodayStatsView(entry: TodayStatsEntry(date: Date(), minutes: 47, tracks: 14, topArtist: "Neon Coast",
                                                      goal: 60, source: "Spotify", palette: track.palette))
                    .frame(width: small.width, height: small.height)
                    .background(ArtworkBackground(artwork: nil, palette: track.palette))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        label("Топ‑артисты")
        TopArtistsView(entry: TopArtistsEntry(date: Date(), period: .short, artists: ScreenshotMode.demoArtists.prefix(3).map {
            TopArtistItem(name: $0.name, image: nil, uri: nil)
        }, message: nil, palette: track.palette))
            .frame(width: medium.width, height: medium.height)
            .background(ArtworkBackground(artwork: nil, palette: track.palette))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func listWidget(_ entry: ListsEntry, size: CGSize) -> some View {
        ListsWidgetView(entry: entry)
            .frame(width: size.width, height: size.height)
            .background(ArtworkBackground(artwork: nil, palette: entry.palette))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder
    private var lockPage: some View {
        label("Экран блокировки · Live Activity")
        LiveActivityLockView(state: NowPlayingAttributes.ContentState(track: track))
            .background(Color.black.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        label("Dynamic Island (развёрнутый)")
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ActivityArt(state: NowPlayingAttributes.ContentState(track: track), size: 54, corner: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.system(size: 16, weight: .semibold))
                    Text(track.artist).font(.system(size: 13)).opacity(0.65)
                }
                Spacer()
                ActivityBars(state: NowPlayingAttributes.ContentState(track: track)).frame(width: 36, height: 28)
            }
            ActivityProgress(state: NowPlayingAttributes.ContentState(track: track))
            ActivityControls(state: NowPlayingAttributes.ContentState(track: track), size: 18)
        }
        .padding(16)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
        label("Экран блокировки · виджеты")
        HStack(spacing: 14) {
            CoverCircleView(entry: entry(.cover), track: track)
                .frame(width: 72, height: 72)
            RectangularNowPlayingView(entry: entry(.classic), track: track)
                .frame(width: 170, height: 72)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        label("Нет музыки")
        widget(medium, entry: NowPlayingEntry(date: Date(), track: nil, frame: 0)) {
            IdleView(family: .systemMedium, spotifyConnected: true)
        }
    }
}

// MARK: - Lock Screen mock (simulator screenshots)

/// The Lock Screen with SkyTify's widgets: the line above the clock, the
/// row under it and the Live Activity at the bottom. Lock Screen widgets
/// are drawn by iOS in one translucent color, imitated here.
struct LockScreenMockView: View {
    private var track: TrackInfo { ScreenshotMode.demoTrack() }

    var body: some View {
        let track = self.track
        let entry = NowPlayingEntry(date: Date(), track: track, frame: 3, spotifyConnected: true, design: .cover)
        let classic = NowPlayingEntry(date: Date(), track: track, frame: 3, spotifyConnected: true)
        ZStack {
            CoverWallpaper(track: track, withCover: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Inline widget: the line above the clock
                Label("\(track.title) · \(track.artist)", systemImage: "music.note")
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .opacity(0.85)
                    .padding(.top, 70)
                Text("9:41")
                    .font(.system(size: 104, weight: .semibold, design: .rounded))
                    .padding(.top, -6)

                // Widget row under the clock: two circles + one rectangle
                HStack(spacing: 12) {
                    CoverCircleView(entry: entry, track: track)
                        .frame(width: 68, height: 68)
                        .saturation(0)
                    CircularNowPlayingView(entry: classic, track: track)
                        .frame(width: 68, height: 68)
                    RectangularNowPlayingView(entry: classic, track: track)
                        .frame(width: 158, height: 68)
                }
                .opacity(0.9)
                .padding(.top, 4)

                Spacer()

                LiveActivityLockView(state: NowPlayingAttributes.ContentState(track: track))
                    .background(Color.black.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 34)
            }
            .foregroundStyle(.white)
        }
    }
}
