import SwiftUI

/// Genres ranked by how high their artists are in the top.
enum TopGenres {
    struct Genre: Identifiable {
        let name: String
        let share: Double // 0...1 of the biggest genre
        var id: String { name }
    }

    static func make(_ artists: [SpotifyAPI.TopArtist], limit: Int = 8) -> [Genre] {
        var score: [String: Double] = [:]
        for (index, artist) in artists.enumerated() {
            // The #1 artist counts more than the #50 one
            let weight = Double(artists.count - index)
            for genre in artist.genres ?? [] {
                score[genre, default: 0] += weight
            }
        }
        let sorted = score.sorted { $0.value > $1.value }.prefix(limit)
        guard let top = sorted.first?.value, top > 0 else { return [] }
        return sorted.map { Genre(name: $0.key.capitalized, share: $0.value / top) }
    }
}

struct TopGenresView: View {
    let genres: [TopGenres.Genre]

    var body: some View {
        VStack(spacing: 10) {
            ForEach(Array(genres.enumerated()), id: \.element.id) { index, genre in
                HStack(spacing: 10) {
                    Text("\(index + 1)")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(index < 3 ? Color.yellow : Color.white.opacity(0.5))
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(genre.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        GeometryReader { proxy in
                            Capsule()
                                .fill(LinearGradient(colors: [.orange, .pink], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(8, proxy.size.width * genre.share))
                        }
                        .frame(height: 6)
                    }
                }
            }
        }
    }
}

/// Spotify's own ranking for the chosen period. It works without any history in SkyTify,
/// because Spotify counts everything you played on any device.
struct SpotifyTopCard: View {
    let range: SpotifyAPI.TimeRange
    @EnvironmentObject private var spotify: SpotifyConnection
    @State private var artists: [SpotifyAPI.TopArtist] = []
    @State private var tracks: [SpotifyAPI.PlayerState.Item] = []
    @State private var failed = false

    var body: some View {
        if spotify.hasStatsAccess || ScreenshotMode.isDemo {
            Card(title: "Топ Spotify · \(range.title)", symbol: "crown.fill", tint: SpotifyTag.green) {
                if artists.isEmpty && tracks.isEmpty {
                    if failed {
                        Text("Spotify сейчас не ответил. Потяни экран вниз, чтобы попробовать ещё раз.").cardText()
                    } else {
                        ProgressView().tint(.white).frame(maxWidth: .infinity).padding(20)
                    }
                } else {
                    if artists.count >= 3 {
                        HStack(alignment: .bottom, spacing: 8) {
                            PodiumArtist(artist: artists[1], rank: 2, size: 70)
                            PodiumArtist(artist: artists[0], rank: 1, size: 92)
                            PodiumArtist(artist: artists[2], rank: 3, size: 70)
                        }
                        .padding(.vertical, 4)
                    }
                    let genres = TopGenres.make(artists, limit: 5)
                    if !genres.isEmpty {
                        Text("Жанры").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.6))
                        TopGenresView(genres: genres)
                    }
                    if !tracks.isEmpty {
                        Text("Треки").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.6))
                        ForEach(Array(tracks.prefix(5).enumerated()), id: \.offset) { index, track in
                            SpotifyRow(
                                rank: index + 1,
                                title: track.name,
                                subtitle: track.artists?.map(\.name).joined(separator: ", ") ?? "",
                                imageURL: TopView.image(track.album?.images, min: 120),
                                uri: track.uri,
                                circle: false
                            )
                        }
                    }
                    Text("Рейтинг самого Spotify: считает всё, что ты слушал на любых устройствах, даже без загруженной истории. Полный список — во вкладке «Топ».")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .task(id: range) { await load() }
        }
    }

    private func load() async {
        if ScreenshotMode.isDemo {
            artists = ScreenshotMode.demoArtists
            tracks = ScreenshotMode.demoTracks
            return
        }
        failed = false
        do {
            async let topArtists = SpotifyAPI.topArtists(range)
            async let topTracks = SpotifyAPI.topTracks(range)
            artists = try await topArtists
            tracks = try await topTracks
        } catch {
            failed = true
        }
    }
}
