import MediaPlayer
import SwiftUI

struct TopView: View {
    enum Kind: String, CaseIterable, Identifiable {
        case artists = "Артисты"
        case tracks = "Треки"
        var id: String { rawValue }
    }

    @EnvironmentObject private var spotify: SpotifyConnection
    @EnvironmentObject private var music: MusicAccess
    @AppStorage("topRange") private var rangeRaw = SpotifyAPI.TimeRange.short.rawValue
    @State private var kind: Kind = .artists
    @State private var artists: [SpotifyAPI.TopArtist] = []
    @State private var tracks: [SpotifyAPI.PlayerState.Item] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var library: LibraryStats?
    @State private var savingPlaylist = false
    @State private var playlistMessage: AppMessage?
    @Environment(\.openURL) private var openURL

    private var range: SpotifyAPI.TimeRange { SpotifyAPI.TimeRange(rawValue: rangeRaw) ?? .short }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    spotifySection
                    if music.status == .authorized {
                        librarySection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(ScreenshotMode.anchor)
            .background(AppBackground())
            .navigationTitle("Топ")
            .alert(item: $playlistMessage) { message in
                Alert(title: Text(message.title), message: Text(message.text), dismissButton: .default(Text("OK")))
            }
            .refreshable { await loadSpotify() }
        }
        .foregroundStyle(.white)
        .task(id: "\(rangeRaw)|\(spotify.hasStatsAccess)") { await loadSpotify() }
        .task(id: music.status == .authorized) {
            guard music.status == .authorized else { return }
            library = await LibraryStats.load()
        }
    }

    private func loadSpotify() async {
        if ScreenshotMode.isDemo {
            artists = ScreenshotMode.demoArtists
            tracks = ScreenshotMode.demoTracks
            return
        }
        guard spotify.hasStatsAccess else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            async let topArtists = SpotifyAPI.topArtists(range)
            async let topTracks = SpotifyAPI.topTracks(range)
            artists = try await topArtists
            tracks = try await topTracks
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: Spotify

    @ViewBuilder
    private var spotifySection: some View {
        if !spotify.hasStatsAccess {
            SpotifyAccessCard(reason: "твоим топ‑артистам и трекам")
        } else {
            VStack(spacing: 12) {
                Picker("Период", selection: $rangeRaw.animation()) {
                    ForEach(SpotifyAPI.TimeRange.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Picker("Что", selection: $kind.animation()) {
                    ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Text("Это рейтинг самого Spotify: он учитывает всё, что ты слушал в Spotify на любых устройствах, поэтому отличается от «Статистики» SkyTify.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, alignment: .leading)

            if let errorText {
                Card(title: "Не загрузилось", symbol: "exclamationmark.triangle.fill", tint: .orange) {
                    Text(errorText).cardText()
                }
            } else if isLoading && artists.isEmpty && tracks.isEmpty {
                ProgressView().tint(.white).padding(40)
            } else if kind == .artists {
                artistsView
            } else {
                tracksView
            }
        }
    }

    private var artistsView: some View {
        VStack(spacing: 16) {
            if artists.count >= 3 {
                HStack(alignment: .bottom, spacing: 12) {
                    PodiumArtist(artist: artists[1], rank: 2, size: 84)
                    PodiumArtist(artist: artists[0], rank: 1, size: 110)
                    PodiumArtist(artist: artists[2], rank: 3, size: 84)
                }
                .padding(.vertical, 8)
            }
            let genres = TopGenres.make(artists)
            if !genres.isEmpty {
                Card(title: "Твои жанры · \(range.title)", symbol: "guitars.fill", tint: .orange) {
                    TopGenresView(genres: genres)
                }
            }
            Card(title: "Твои артисты · \(range.title)", symbol: "music.mic", tint: .purple) {
                ForEach(Array(artists.enumerated()).dropFirst(artists.count >= 3 ? 3 : 0), id: \.element.id) { index, artist in
                    SpotifyRow(
                        rank: index + 1,
                        title: artist.name,
                        subtitle: artist.genres?.prefix(2).joined(separator: ", ") ?? "",
                        imageURL: Self.image(artist.images, min: 120),
                        uri: artist.uri,
                        circle: true
                    )
                }
                if artists.isEmpty {
                    Text("Spotify пока не знает твоих любимых артистов за этот период. Послушай побольше 🎧").cardText()
                }
            }
        }
    }

    private var tracksView: some View {
        Card(title: "Твои треки · \(range.title)", symbol: "music.note", tint: Color(red: 0.24, green: 0.89, blue: 1.0)) {
            if !tracks.isEmpty {
                Button {
                    Task { await saveAsPlaylist() }
                } label: {
                    HStack {
                        if savingPlaylist { ProgressView().tint(.black) }
                        Label("Сохранить как плейлист в Spotify", systemImage: "plus.rectangle.on.rectangle")
                            .fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(SpotifyTag.green)
                .foregroundStyle(.black)
                .disabled(savingPlaylist || !spotify.hasPlaylistAccess)
                if !spotify.hasPlaylistAccess {
                    Text("Чтобы сохранять плейлисты, переподключи Spotify во вкладке «Плеер» → «Плейлисты».")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                SpotifyRow(
                    rank: index + 1,
                    title: track.name,
                    subtitle: track.artists?.map(\.name).joined(separator: ", ") ?? "",
                    imageURL: Self.image(track.album?.images, min: 120),
                    uri: track.uri,
                    circle: false
                )
            }
            if tracks.isEmpty {
                Text("Spotify пока не знает твоих любимых треков за этот период. Послушай побольше 🎧").cardText()
            }
        }
    }

    private func saveAsPlaylist() async {
        savingPlaylist = true
        defer { savingPlaylist = false }
        let date = Date().formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "ru_RU")))
        do {
            let uri = try await SpotifyAPI.createPlaylist(
                name: "Мой топ · \(range.title)",
                description: "Собрано в SkyTify, \(date)",
                uris: tracks.compactMap(\.uri)
            )
            playlistMessage = AppMessage(title: "Плейлист готов 🎉", text: "«Мой топ · \(range.title)» уже в твоём Spotify.")
            if let url = URL(string: uri) { openURL(url) }
        } catch {
            playlistMessage = AppMessage(title: "Не получилось сохранить", text: error.localizedDescription)
        }
    }

    static func image(_ images: [SpotifyAPI.PlayerState.Image]?, min width: Int) -> String? {
        let sorted = (images ?? []).sorted { ($0.width ?? 0) < ($1.width ?? 0) }
        return (sorted.first { ($0.width ?? 0) >= width } ?? sorted.last)?.url
    }

    // MARK: Apple Music library

    @ViewBuilder
    private var librarySection: some View {
        if let library {
            Card(title: "Медиатека «Музыки»", symbol: "music.note.house.fill", tint: Color(red: 0.98, green: 0.24, blue: 0.35)) {
                Text("Счётчики прослушиваний, которые ведёт сама iOS, за всё время").font(.caption).foregroundStyle(.white.opacity(0.5))
                HStack {
                    LibraryNumber(value: library.songCount.formatted(), label: "песен")
                    LibraryNumber(value: library.totalPlays.formatted(), label: "прослушиваний")
                    LibraryNumber(value: Int(library.totalHours.rounded()).formatted(), label: "часов музыки")
                }
                if !library.topGenres.isEmpty {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(library.topGenres, id: \.self) { genre in
                                InfoChip(text: genre, symbol: "guitars.fill")
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            if !library.topSongs.isEmpty {
                Card(title: "Больше всего в «Музыке»", symbol: "play.circle.fill", tint: Color(red: 0.98, green: 0.24, blue: 0.35)) {
                    ForEach(Array(library.topSongs.enumerated()), id: \.offset) { index, song in
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.system(size: 15, weight: .heavy, design: .rounded))
                                .foregroundStyle(index < 3 ? Color.yellow : Color.white.opacity(0.5))
                                .frame(width: 22)
                            ArtworkView(image: song.artwork, palette: Palette.preset(seed: StableHash.of(song.title)), size: 44, corner: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(song.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(song.artist).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                            }
                            Spacer()
                            Text("\(song.plays) ×").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
            }
            if !library.topArtists.isEmpty {
                Card(title: "Артисты медиатеки", symbol: "music.mic", tint: Color(red: 0.98, green: 0.24, blue: 0.35)) {
                    ForEach(Array(library.topArtists.enumerated()), id: \.offset) { index, artist in
                        HStack {
                            Text("\(index + 1)").font(.system(size: 15, weight: .heavy, design: .rounded))
                                .foregroundStyle(index < 3 ? Color.yellow : Color.white.opacity(0.5))
                                .frame(width: 22)
                            Text(artist.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer()
                            Text("\(artist.plays.formatted()) ×").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
            }
        } else {
            ProgressView().tint(.white).padding(20)
        }
    }
}

// MARK: - Pieces

struct PodiumArtist: View {
    let artist: SpotifyAPI.TopArtist
    let rank: Int
    let size: CGFloat
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if let url = URL.spotify(artist.uri) { openURL(url) }
        } label: {
            VStack(spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    ArtworkThumb(url: TopView.image(artist.images, min: 300), seedText: artist.name, size: size, circle: true)
                        .overlay(Circle().strokeBorder(rank == 1 ? Color.yellow : Color.white.opacity(0.3), lineWidth: rank == 1 ? 3 : 1.5))
                        .shadow(color: rank == 1 ? .yellow.opacity(0.4) : .clear, radius: 14)
                    Text("\(rank)")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(.black)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(rank == 1 ? Color.yellow : Color.white))
                }
                Text(artist.name)
                    .font(.system(size: rank == 1 ? 15 : 13, weight: .bold))
                    .lineLimit(1)
                    .frame(width: size + 12)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

struct SpotifyRow: View {
    let rank: Int
    let title: String
    let subtitle: String
    let imageURL: String?
    let uri: String?
    let circle: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if let url = URL.spotify(uri) { openURL(url) }
        } label: {
            HStack(spacing: 12) {
                Text("\(rank)")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(rank <= 3 ? Color.yellow : Color.white.opacity(0.5))
                    .frame(width: 26)
                ArtworkThumb(url: imageURL, seedText: title, size: 46, circle: circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct LibraryNumber: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label).font(.caption2).foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
    }
}

/// Numbers from the Music app's library (play counts are kept by iOS).
struct LibraryStats {
    struct Song {
        let title: String
        let artist: String
        let plays: Int
        let artwork: UIImage?
    }

    struct Artist {
        let name: String
        let plays: Int
    }

    let songCount: Int
    let totalPlays: Int
    let totalHours: Double
    let topSongs: [Song]
    let topArtists: [Artist]
    let topGenres: [String]

    static func load() async -> LibraryStats {
        await Task.detached(priority: .userInitiated) {
            let items = MPMediaQuery.songs().items ?? []
            var totalPlays = 0
            var seconds = 0.0
            var byArtist: [String: Int] = [:]
            var byGenre: [String: Int] = [:]
            for item in items {
                totalPlays += item.playCount
                seconds += Double(item.playCount) * item.playbackDuration
                if let artist = item.artist, item.playCount > 0 { byArtist[artist, default: 0] += item.playCount }
                if let genre = item.genre, !genre.isEmpty { byGenre[genre, default: 0] += max(item.playCount, 1) }
            }
            let topSongs = items
                .filter { $0.playCount > 0 }
                .sorted { $0.playCount > $1.playCount }
                .prefix(10)
                .map { item in
                    Song(title: item.title ?? "Без названия",
                         artist: item.artist ?? "",
                         plays: item.playCount,
                         artwork: item.artwork?.image(at: CGSize(width: 120, height: 120))?.downscaled(maxSide: 120))
                }
            return LibraryStats(
                songCount: items.count,
                totalPlays: totalPlays,
                totalHours: seconds / 3600,
                topSongs: Array(topSongs),
                topArtists: byArtist.sorted { $0.value > $1.value }.prefix(10).map { Artist(name: $0.key, plays: $0.value) },
                topGenres: byGenre.sorted { $0.value > $1.value }.prefix(6).map(\.key)
            )
        }.value
    }
}
