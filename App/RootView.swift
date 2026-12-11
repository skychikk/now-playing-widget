import SwiftUI
import WidgetKit

/// What is playing, refreshed every few seconds while the app is open.
/// Lives above the tabs so the listening diary keeps recording on any tab.
@MainActor
final class NowPlayingStore: ObservableObject {
    @Published private(set) var result: NowPlayingSource.Result?

    func refresh() async {
        if ScreenshotMode.isDemo {
            result = NowPlayingSource.Result(track: ScreenshotMode.demoTrack(), spotifyConnected: true, spotifyError: nil)
            LiveActivityManager.shared.update(with: result?.track)
            return
        }
        result = await NowPlayingSource.current()
        let observation = result?.track.map { PlaybackObservation($0) }
        ListeningLog.shared.observe(observation?.isPlaying == true ? observation : nil)
        LiveActivityManager.shared.update(with: result?.track)
    }
}

struct RootView: View {
    enum Tab: Hashable {
        case widget, player, stats, top, history
    }

    @EnvironmentObject private var spotify: SpotifyConnection
    @EnvironmentObject private var music: MusicAccess
    @EnvironmentObject private var store: NowPlayingStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: Tab = {
        switch ScreenshotMode.tab {
        case "player": return .player
        case "stats": return .stats
        case "top": return .top
        case "history": return .history
        default: return .widget
        }
    }()
    @AppStorage("appTheme") private var themeRaw = AppTheme.neon.rawValue

    var body: some View {
        if ScreenshotMode.screen == "crop" {
            AvatarCropper(image: DemoTrack.all[1].image, onDone: { _ in }, onCancel: {})
        } else if ScreenshotMode.screen == "profile" {
            ProfileSheet()
        } else if ScreenshotMode.screen == "lockscreen" {
            LockScreenMockView()
        } else if ScreenshotMode.screen == "gallery" {
            WidgetGalleryView(page: ScreenshotMode.page)
                .task { await store.refresh() }
        } else {
            tabs
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            ContentView()
                .tabItem { Label("Виджет", systemImage: "waveform") }
                .tag(Tab.widget)
            PlayerView()
                .tabItem { Label("Плеер", systemImage: "play.circle.fill") }
                .tag(Tab.player)
            StatsView()
                .tabItem { Label("Статистика", systemImage: "chart.bar.xaxis") }
                .tag(Tab.stats)
            TopView()
                .tabItem { Label("Топ", systemImage: "crown.fill") }
                .tag(Tab.top)
            HistoryView()
                .tabItem { Label("История", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.history)
        }
        .tint((AppTheme(rawValue: themeRaw) ?? .neon).palette.accent)
        .onChange(of: spotify.connectRequested) { _, requested in
            if requested { tab = .widget }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            spotify.reload()
            music.refresh()
            WeeklyReport.reschedule()
            WidgetCenter.shared.reloadAllTimelines()
            while !Task.isCancelled {
                await store.refresh()
                await CloudAccount.shared.syncIfNeeded()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
}

// MARK: - Shared pieces for the music tabs

struct AppBackground: View {
    @AppStorage("appTheme") private var themeRaw = AppTheme.neon.rawValue

    var body: some View {
        ArtworkBackground(artwork: nil, palette: (AppTheme(rawValue: themeRaw) ?? .neon).palette).ignoresSafeArea()
    }
}

/// Cover from a URL, or a colored placeholder that is stable per track.
struct ArtworkThumb: View {
    let url: String?
    let seedText: String
    var size: CGFloat = 48
    var circle = false

    var body: some View {
        let palette = Palette.preset(seed: StableHash.of(seedText))
        AsyncImage(url: url.flatMap { URL(string: $0) }) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [palette.accent, palette.top], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: circle ? "person.fill" : "music.note")
                        .font(.system(size: size * 0.38, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)))
    }
}

/// Shown when Spotify needs to be (re)connected for Top and History.
struct SpotifyAccessCard: View {
    @EnvironmentObject private var spotify: SpotifyConnection
    @Environment(\.webAuthenticationSession) private var webAuth
    let reason: String

    var body: some View {
        Card(title: "Spotify", symbol: "lock.open.fill", tint: SpotifyTag.green) {
            if spotify.isConnected {
                Text("Нужно переподключить Spotify, чтобы дать SkyTify доступ к \(reason). Это один раз.")
                    .cardText()
                Button {
                    Task { await spotify.connect(using: webAuth) }
                } label: {
                    HStack {
                        if spotify.isWorking { ProgressView().tint(.black) }
                        Text("Переподключить Spotify").fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(SpotifyTag.green)
                .foregroundStyle(.black)
                .disabled(spotify.isWorking)
            } else {
                Text("Подключи Spotify на вкладке «Виджет», чтобы видеть \(reason).").cardText()
            }
        }
    }
}

enum RussianPlural {
    /// 1 минута, 2 минуты, 5 минут
    static func word(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let mod10 = n % 10, mod100 = n % 100
        if mod10 == 1 && mod100 != 11 { return one }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return few }
        return many
    }

    static func minutes(_ n: Int) -> String { "\(n.formatted()) \(word(n, "минута", "минуты", "минут"))" }
}

extension URL {
    /// Spotify URIs (spotify:track:…) open the Spotify app.
    static func spotify(_ uri: String?) -> URL? {
        uri.flatMap { URL(string: $0) }
    }
}
