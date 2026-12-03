import AppIntents
import MediaPlayer
import SwiftUI
import WidgetKit

// A second widget: "Далее в очереди" (Spotify queue) or "Недавно слушал"
// (Spotify history, or the Music app library when Spotify isn't connected).

enum ListKind: String, AppEnum {
    case upNext, recent

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Список"
    static let caseDisplayRepresentations: [ListKind: DisplayRepresentation] = [
        .upNext: "Далее в очереди",
        .recent: "Недавно слушал",
    ]
}

struct ListsWidgetConfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "SkyTify: списки"
    static let description = IntentDescription("Очередь Spotify или недавно прослушанные треки.")

    @Parameter(title: "Что показывать", default: .upNext)
    var kind: ListKind

    @Parameter(title: "Ключ Spotify")
    var spotifyKey: String?

    init() {}
}

struct ListItem: Identifiable {
    let id = UUID()
    let title: String
    let artist: String
    let image: UIImage?
    let uri: String?
}

struct ListsEntry: TimelineEntry {
    let date: Date
    let kind: ListKind
    let items: [ListItem]
    let message: String?
    let palette: Palette
}

struct ListsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ListsEntry {
        ListsEntry(date: Date(), kind: .upNext, items: Self.samples, message: nil, palette: .idle)
    }

    func snapshot(for configuration: ListsWidgetConfig, in context: Context) async -> ListsEntry {
        if context.isPreview {
            return ListsEntry(date: Date(), kind: configuration.kind, items: Self.samples, message: nil, palette: .idle)
        }
        return await load(configuration, limit: 6)
    }

    func timeline(for configuration: ListsWidgetConfig, in context: Context) async -> Timeline<ListsEntry> {
        let limit = context.family == .systemLarge ? 6 : 3
        let entry = await load(configuration, limit: limit)
        // The queue changes with every track, history a bit slower.
        let minutes: Double = configuration.kind == .upNext ? 5 : 15
        return Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(minutes * 60)))
    }

    private func load(_ configuration: ListsWidgetConfig, limit: Int) async -> ListsEntry {
        SpotifySessionStore.adoptWidgetKey(configuration.spotifyKey)
        let connected = SpotifySessionStore.load() != nil
        var items: [ListItem] = []
        var message: String?

        do {
            switch configuration.kind {
            case .upNext:
                if connected {
                    let queue = try await SpotifyAPI.queue()
                    items = await Self.items(from: Array(queue.prefix(limit)))
                    if items.isEmpty { message = "Очередь пуста. Включи плейлист или альбом в Spotify." }
                } else {
                    message = "Очередь доступна для Spotify. Открой SkyTify, чтобы подключить."
                }
            case .recent:
                if connected {
                    var seen = Set<String>()
                    let recent = try await SpotifyAPI.recentlyPlayed()
                    let tracks = recent.map(\.track).filter { seen.insert($0.name).inserted }
                    items = await Self.items(from: Array(tracks.prefix(limit)))
                } else {
                    items = await MainActor.run { Self.musicRecent(limit: limit) }
                }
                if items.isEmpty { message = "Пока пусто. Послушай что-нибудь 🎧" }
            }
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "Spotify не ответил"
        }

        let palette = items.first?.image.flatMap { Palette(image: $0) } ?? .idle
        return ListsEntry(date: Date(), kind: configuration.kind, items: items, message: message, palette: palette)
    }

    private static func items(from tracks: [SpotifyAPI.PlayerState.Item]) async -> [ListItem] {
        var result: [ListItem] = []
        for track in tracks {
            let images = (track.album?.images ?? track.show?.images ?? []).sorted { ($0.width ?? 0) < ($1.width ?? 0) }
            var image: UIImage?
            if let link = images.first?.url, let url = URL(string: link),
               let download = try? await URLSession.shared.data(from: url) {
                image = UIImage(data: download.0)?.downscaled(maxSide: 96)
            }
            result.append(ListItem(
                title: track.name,
                artist: (track.artists?.map(\.name).joined(separator: ", ")).nonEmpty ?? track.show?.name ?? "",
                image: image,
                uri: track.uri
            ))
        }
        return result
    }

    @MainActor
    private static func musicRecent(limit: Int) -> [ListItem] {
        let items = (MPMediaQuery.songs().items ?? [])
            .filter { $0.lastPlayedDate != nil }
            .sorted { ($0.lastPlayedDate ?? .distantPast) > ($1.lastPlayedDate ?? .distantPast) }
            .prefix(limit)
        return items.map {
            ListItem(title: $0.title ?? "Без названия", artist: $0.artist ?? "",
                     image: $0.artwork?.image(at: CGSize(width: 96, height: 96))?.downscaled(maxSide: 96), uri: nil)
        }
    }

    static let samples: [ListItem] = [
        ListItem(title: "Midnight Drive", artist: "Neon Coast", image: nil, uri: nil),
        ListItem(title: "Ocean Eyes", artist: "Blue Hour", image: nil, uri: nil),
        ListItem(title: "Golden Hour", artist: "Sunset Club", image: nil, uri: nil),
    ]
}

struct ListsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "SkyTifyLists", intent: ListsWidgetConfig.self, provider: ListsProvider()) { entry in
            ListsWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    ArtworkBackground(artwork: entry.items.first?.image, palette: entry.palette)
                }
        }
        .configurationDisplayName("SkyTify: списки")
        .description("Далее в очереди или недавно прослушанные треки.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct ListsWidgetView: View {
    let entry: ListsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemLarge ? 10 : 7) {
            HStack(spacing: 6) {
                Image(systemName: entry.kind == .upNext ? "text.line.first.and.arrowtriangle.forward" : "clock.arrow.circlepath")
                    .font(.system(size: 12, weight: .bold))
                Text(entry.kind == .upNext ? "ДАЛЕЕ В ОЧЕРЕДИ" : "НЕДАВНО СЛУШАЛ")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1.2)
                Spacer()
                Text("SkyTify")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .opacity(0.5)
            }
            .foregroundStyle(entry.palette.accent)
            .widgetAccentable()

            if let message = entry.message, entry.items.isEmpty {
                Spacer(minLength: 0)
                Text(message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(3)
                Spacer(minLength: 0)
            } else {
                ForEach(Array(entry.items.enumerated()), id: \.element.id) { index, item in
                    row(item, index: index)
                }
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }

    @ViewBuilder
    private func row(_ item: ListItem, index: Int) -> some View {
        let content = HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 14)
            ArtworkView(image: item.image, palette: Palette.preset(seed: StableHash.of(item.title)),
                        size: family == .systemLarge ? 40 : 30, corner: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Text(item.artist)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        if let uri = item.uri, let url = URL(string: uri) {
            Link(destination: url) { content }
        } else {
            content
        }
    }
}
