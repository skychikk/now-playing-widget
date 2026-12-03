import AppIntents
import MediaPlayer
import SwiftUI
import WidgetKit

// MARK: - Today's listening

struct TodayStatsConfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "SkyTify: сегодня"
    static let description = IntentDescription("Сколько музыки ты послушал сегодня и цель на день.")

    @Parameter(title: "Цель, минут", default: 60)
    var goal: Int

    @Parameter(title: "Ключ Spotify")
    var spotifyKey: String?

    init() {}
}

struct TodayStatsEntry: TimelineEntry {
    let date: Date
    let minutes: Double
    let tracks: Int
    let topArtist: String?
    let goal: Int
    let source: String
    let palette: Palette
}

struct TodayStatsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TodayStatsEntry {
        TodayStatsEntry(date: Date(), minutes: 42, tracks: 12, topArtist: "Neon Coast", goal: 60, source: "Spotify", palette: .idle)
    }

    func snapshot(for configuration: TodayStatsConfig, in context: Context) async -> TodayStatsEntry {
        if context.isPreview { return placeholder(in: context) }
        return await load(configuration)
    }

    func timeline(for configuration: TodayStatsConfig, in context: Context) async -> Timeline<TodayStatsEntry> {
        let entry = await load(configuration)
        return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(20 * 60)))
    }

    private func load(_ configuration: TodayStatsConfig) async -> TodayStatsEntry {
        SpotifySessionStore.adoptWidgetKey(configuration.spotifyKey)
        let today = Calendar.current.startOfDay(for: Date())
        var minutes = 0.0
        var tracks = 0
        var artists: [String: Int] = [:]
        var source = "«Музыка»"

        if SpotifySessionStore.load() != nil, let recent = try? await SpotifyAPI.recentlyPlayed() {
            source = "Spotify"
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let isoPlain = ISO8601DateFormatter()
            for play in recent {
                guard let date = iso.date(from: play.played_at) ?? isoPlain.date(from: play.played_at), date >= today else { continue }
                minutes += Double(play.track.duration_ms) / 60_000
                tracks += 1
                if let artist = play.track.artists?.first?.name { artists[artist, default: 0] += 1 }
            }
        } else {
            let items = await MainActor.run { MPMediaQuery.songs().items ?? [] }
            for item in items where (item.lastPlayedDate ?? .distantPast) >= today {
                minutes += item.playbackDuration / 60
                tracks += 1
                if let artist = item.artist { artists[artist, default: 0] += 1 }
            }
        }

        let top = artists.max { $0.value < $1.value }?.key
        let palette = Palette.preset(seed: StableHash.of(top ?? "SkyTify"))
        return TodayStatsEntry(date: Date(), minutes: minutes, tracks: tracks, topArtist: top,
                               goal: max(configuration.goal, 1), source: source, palette: palette)
    }
}

struct TodayStatsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "SkyTifyToday", intent: TodayStatsConfig.self, provider: TodayStatsProvider()) { entry in
            TodayStatsView(entry: entry)
                .containerBackground(for: .widget) { ArtworkBackground(artwork: nil, palette: entry.palette) }
        }
        .configurationDisplayName("SkyTify: сегодня")
        .description("Минуты музыки за сегодня, цель на день и главный артист.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct TodayStatsView: View {
    let entry: TodayStatsEntry
    @Environment(\.widgetFamily) private var family

    private var progress: Double { min(1, entry.minutes / Double(entry.goal)) }

    var body: some View {
        HStack(spacing: 16) {
            ring
            if family == .systemMedium {
                VStack(alignment: .leading, spacing: 6) {
                    Text(progress >= 1 ? "Цель выполнена 🎉" : "Сегодня")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(entry.palette.accent)
                        .widgetAccentable()
                    Label("\(entry.tracks) \(RussianWord.tracks(entry.tracks))", systemImage: "music.note")
                        .font(.system(size: 14, weight: .semibold))
                    if let artist = entry.topArtist {
                        Label(artist, systemImage: "music.mic")
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                    }
                    Text("по данным: \(entry.source)")
                        .font(.system(size: 11))
                        .opacity(0.55)
                }
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.15), lineWidth: 11)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(LinearGradient(colors: [entry.palette.accent, entry.palette.accent2], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            VStack(spacing: 0) {
                Text("\(Int(entry.minutes.rounded()))")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                Text("из \(entry.goal) мин")
                    .font(.system(size: 10, weight: .semibold))
                    .opacity(0.6)
            }
        }
        .frame(width: 112, height: 112)
    }
}

// MARK: - Top artists

enum TopRangeOption: String, AppEnum {
    case short, medium, long

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Период"
    static let caseDisplayRepresentations: [TopRangeOption: DisplayRepresentation] = [
        .short: "4 недели",
        .medium: "6 месяцев",
        .long: "Всё время",
    ]

    var range: SpotifyAPI.TimeRange {
        switch self {
        case .short: return .short
        case .medium: return .medium
        case .long: return .long
        }
    }
}

struct TopArtistsConfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "SkyTify: топ‑артисты"
    static let description = IntentDescription("Твои главные артисты в Spotify.")

    @Parameter(title: "Период", default: .short)
    var period: TopRangeOption

    @Parameter(title: "Ключ Spotify")
    var spotifyKey: String?

    init() {}
}

struct TopArtistItem: Identifiable {
    let id = UUID()
    let name: String
    let image: UIImage?
    let uri: String?
}

struct TopArtistsEntry: TimelineEntry {
    let date: Date
    let period: TopRangeOption
    let artists: [TopArtistItem]
    let message: String?
    let palette: Palette
}

struct TopArtistsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TopArtistsEntry {
        TopArtistsEntry(date: Date(), period: .short, artists: [
            TopArtistItem(name: "Neon Coast", image: nil, uri: nil),
            TopArtistItem(name: "Blue Hour", image: nil, uri: nil),
            TopArtistItem(name: "Sunset Club", image: nil, uri: nil),
        ], message: nil, palette: .idle)
    }

    func snapshot(for configuration: TopArtistsConfig, in context: Context) async -> TopArtistsEntry {
        if context.isPreview { return placeholder(in: context) }
        return await load(configuration, count: 6)
    }

    func timeline(for configuration: TopArtistsConfig, in context: Context) async -> Timeline<TopArtistsEntry> {
        let entry = await load(configuration, count: context.family == .systemLarge ? 6 : 3)
        return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(6 * 3600)))
    }

    private func load(_ configuration: TopArtistsConfig, count: Int) async -> TopArtistsEntry {
        SpotifySessionStore.adoptWidgetKey(configuration.spotifyKey)
        guard SpotifySessionStore.load() != nil else {
            return TopArtistsEntry(date: Date(), period: configuration.period, artists: [],
                                   message: "Подключи Spotify в SkyTify.", palette: .idle)
        }
        do {
            let top = try await SpotifyAPI.topArtists(configuration.period.range).prefix(count)
            var items: [TopArtistItem] = []
            for artist in top {
                var image: UIImage?
                if let link = TopArtistsProvider.imageURL(artist.images), let url = URL(string: link),
                   let download = try? await URLSession.shared.data(from: url) {
                    image = UIImage(data: download.0)?.downscaled(maxSide: 160)
                }
                items.append(TopArtistItem(name: artist.name, image: image, uri: artist.uri))
            }
            let palette = items.first?.image.flatMap { Palette(image: $0) } ?? .idle
            return TopArtistsEntry(date: Date(), period: configuration.period, artists: items,
                                   message: items.isEmpty ? "Spotify пока не знает твоих любимых артистов." : nil, palette: palette)
        } catch SpotifyError.http(403) {
            return TopArtistsEntry(date: Date(), period: configuration.period, artists: [],
                                   message: "Переподключи Spotify в SkyTify и обнови ключ виджета.", palette: .idle)
        } catch {
            return TopArtistsEntry(date: Date(), period: configuration.period, artists: [],
                                   message: (error as? LocalizedError)?.errorDescription ?? "Spotify не ответил", palette: .idle)
        }
    }

    static func imageURL(_ images: [SpotifyAPI.PlayerState.Image]?) -> String? {
        let sorted = (images ?? []).sorted { ($0.width ?? 0) < ($1.width ?? 0) }
        return (sorted.first { ($0.width ?? 0) >= 150 } ?? sorted.last)?.url
    }
}

struct TopArtistsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "SkyTifyTopArtists", intent: TopArtistsConfig.self, provider: TopArtistsProvider()) { entry in
            TopArtistsView(entry: entry)
                .containerBackground(for: .widget) {
                    ArtworkBackground(artwork: entry.artists.first?.image, palette: entry.palette)
                }
        }
        .configurationDisplayName("SkyTify: топ‑артисты")
        .description("Пьедестал твоих любимых артистов в Spotify.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct TopArtistsView: View {
    let entry: TopArtistsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label("ТОП‑АРТИСТЫ", systemImage: "crown.fill")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                Spacer()
                Text(TopRangeOption.caseDisplayRepresentations[entry.period]?.title ?? "")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(0.6)
            }
            .foregroundStyle(entry.palette.accent)
            .widgetAccentable()

            if let message = entry.message, entry.artists.isEmpty {
                Spacer()
                Text(message).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.center).opacity(0.8)
                Spacer()
            } else {
                HStack(alignment: .bottom, spacing: 10) {
                    if entry.artists.count > 1 { podium(entry.artists[1], rank: 2, size: 62) }
                    if let first = entry.artists.first { podium(first, rank: 1, size: 80) }
                    if entry.artists.count > 2 { podium(entry.artists[2], rank: 3, size: 62) }
                }
                .frame(maxHeight: .infinity)
                if family == .systemLarge, entry.artists.count > 3 {
                    VStack(spacing: 8) {
                        ForEach(Array(entry.artists.dropFirst(3).enumerated()), id: \.element.id) { index, artist in
                            HStack(spacing: 10) {
                                Text("\(index + 4)").font(.system(size: 13, weight: .heavy)).opacity(0.5).frame(width: 16)
                                avatar(artist, size: 32)
                                Text(artist.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                Spacer()
                            }
                        }
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }

    private func podium(_ artist: TopArtistItem, rank: Int, size: CGFloat) -> some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                avatar(artist, size: size)
                    .overlay(Circle().strokeBorder(rank == 1 ? Color.yellow : .white.opacity(0.4), lineWidth: rank == 1 ? 2.5 : 1.5))
                Text("\(rank)")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.black)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(rank == 1 ? Color.yellow : .white))
            }
            Text(artist.name)
                .font(.system(size: rank == 1 ? 13 : 11, weight: .bold))
                .lineLimit(1)
                .frame(maxWidth: size + 20)
        }
        .frame(maxWidth: .infinity)
    }

    private func avatar(_ artist: TopArtistItem, size: CGFloat) -> some View {
        Group {
            if let image = artist.image {
                Image(uiImage: image).resizable().clearModeArtwork().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [entry.palette.accent, entry.palette.accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "person.fill").font(.system(size: size * 0.4)).foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}
