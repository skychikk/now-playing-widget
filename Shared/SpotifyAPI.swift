import Foundation

enum SpotifyError: LocalizedError {
    case notConnected
    case noSharedContainer
    case http(Int)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Spotify не подключён"
        case .noSharedContainer:
            return "Нет общей папки App Group: переустанови SkyTify через Sideloadly/AltStore, чтобы виджет и приложение видели друг друга"
        case .http(401):
            return "Spotify: вход устарел, подключи заново"
        case .http(403):
            return "Spotify 403: добавь свой аккаунт в User Management приложения на developer.spotify.com"
        case .http(404):
            return "Spotify: нет активного устройства. Открой Spotify на телефоне или компьютере и попробуй снова"
        case .http(429):
            return "Spotify: слишком много запросов, подожди пару минут"
        case .http(let code):
            return "Spotify: ошибка \(code)"
        case .badResponse:
            return "Spotify прислал непонятный ответ"
        }
    }
}

enum SpotifyAPI {
    static let redirectURI = "skytify-spotify://callback"
    static let callbackScheme = "skytify-spotify"
    static let scopes = "user-read-playback-state user-modify-playback-state user-read-currently-playing user-top-read user-read-recently-played user-library-read user-library-modify playlist-read-private playlist-read-collaborative playlist-modify-private playlist-modify-public"
    /// Scopes needed by the Top and History tabs (added in 1.5).
    static let statsScopes = ["user-top-read", "user-read-recently-played"]
    /// Scopes for the "like" heart (added in 2.0).
    static let libraryScopes = ["user-library-read", "user-library-modify"]
    /// Scopes for playlists (added in 2.1).
    static let playlistScopes = ["playlist-read-private", "playlist-modify-private"]

    // MARK: Tokens

    struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Double
        let refresh_token: String?
        let scope: String?
    }

    static func tokenRequest(_ form: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formEncode(form).data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw SpotifyError.http(status) }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    /// Returns a fresh access token, refreshing it when it is about to expire.
    static func validAccessToken() async throws -> String {
        guard var session = SpotifySessionStore.load() else { throw SpotifyError.notConnected }
        if session.expiresAt.timeIntervalSinceNow > 60 { return session.accessToken }

        do {
            let tokens = try await tokenRequest([
                "grant_type": "refresh_token",
                "refresh_token": session.refreshToken,
                "client_id": session.clientID,
            ])
            session.accessToken = tokens.access_token
            session.refreshToken = tokens.refresh_token ?? session.refreshToken
            session.expiresAt = Date().addingTimeInterval(tokens.expires_in)
            try SpotifySessionStore.save(session)
            return session.accessToken
        } catch SpotifyError.http(400) {
            // The refresh token was revoked: forget it so the widget offers to reconnect.
            SpotifySessionStore.clear()
            throw SpotifyError.http(401)
        }
    }

    private static func formEncode(_ form: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }
        .joined(separator: "&")
    }

    // MARK: Web API

    private static func request(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> Data? {
        let token = try await validAccessToken()
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1" + path)!)
        request.httpMethod = method
        request.timeoutInterval = 12
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } else if method != "GET" {
            request.httpBody = Data()
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 204 { return nil }
        guard (200..<300).contains(status) else { throw SpotifyError.http(status) }
        return data
    }

    struct PlayerState: Decodable {
        let is_playing: Bool
        let progress_ms: Int?
        let shuffle_state: Bool?
        let repeat_state: String?
        let device: Device?
        let item: Item?

        struct Device: Decodable {
            let name: String?
            let type: String?
        }

        struct Item: Decodable {
            let id: String?
            let uri: String?
            let name: String
            let duration_ms: Int
            let explicit: Bool?
            let popularity: Int?
            let artists: [Artist]?
            let album: Album?
            let show: Show?
            let images: [Image]?
        }

        struct Artist: Decodable { let name: String }

        struct Album: Decodable {
            let name: String
            let images: [Image]?
            let release_date: String?
        }

        struct Show: Decodable {
            let name: String
            let images: [Image]?
        }

        struct Image: Decodable {
            let url: String
            let width: Int?
        }
    }

    /// The playback state of the user's account on any device, or nil when nothing is active.
    static func playerState() async throws -> PlayerState? {
        guard let data = try await request("GET", "/me/player?additional_types=episode"), !data.isEmpty else {
            return nil
        }
        do {
            return try JSONDecoder().decode(PlayerState.self, from: data)
        } catch {
            throw SpotifyError.badResponse
        }
    }

    static func currentUserName() async throws -> String? {
        struct Me: Decodable {
            let display_name: String?
            let id: String
        }
        guard let data = try await request("GET", "/me") else { return nil }
        let me = try JSONDecoder().decode(Me.self, from: data)
        return me.display_name ?? me.id
    }

    /// Name and profile picture of the Spotify account.
    static func currentUserProfile() async throws -> (name: String?, imageURL: String?) {
        struct Me: Decodable {
            let display_name: String?
            let id: String
            let images: [PlayerState.Image]?
        }
        guard let data = try await request("GET", "/me") else { return (nil, nil) }
        let me = try JSONDecoder().decode(Me.self, from: data)
        let best = (me.images ?? []).max { ($0.width ?? 0) < ($1.width ?? 0) }
        return (me.display_name ?? me.id, best?.url)
    }

    // MARK: Stats

    enum TimeRange: String, CaseIterable, Identifiable {
        case short = "short_term"
        case medium = "medium_term"
        case long = "long_term"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .short: return "4 недели"
            case .medium: return "Полгода"
            case .long: return "Год"
            }
        }
    }

    struct TopArtist: Decodable, Identifiable {
        let id: String
        let name: String
        let uri: String?
        let images: [PlayerState.Image]?
        let genres: [String]?
        let popularity: Int?
    }

    struct RecentPlay: Decodable {
        let track: PlayerState.Item
        let played_at: String
    }

    private struct Page<T: Decodable>: Decodable {
        let items: [T]
    }

    private static func decodePage<T: Decodable>(_ path: String, as type: T.Type) async throws -> [T] {
        guard let data = try await request("GET", path) else { return [] }
        do {
            return try JSONDecoder().decode(Page<T>.self, from: data).items
        } catch {
            throw SpotifyError.badResponse
        }
    }

    static func topTracks(_ range: TimeRange) async throws -> [PlayerState.Item] {
        try await decodePage("/me/top/tracks?time_range=\(range.rawValue)&limit=30", as: PlayerState.Item.self)
    }

    static func topArtists(_ range: TimeRange) async throws -> [TopArtist] {
        try await decodePage("/me/top/artists?time_range=\(range.rawValue)&limit=30", as: TopArtist.self)
    }

    static func recentlyPlayed() async throws -> [RecentPlay] {
        try await decodePage("/me/player/recently-played?limit=50", as: RecentPlay.self)
    }

    // MARK: Search, playlists, devices

    struct SimpleAlbum: Decodable, Identifiable {
        let id: String
        let name: String
        let uri: String
        let images: [PlayerState.Image]?
        let artists: [PlayerState.Artist]?
    }

    struct SimplePlaylist: Decodable, Identifiable {
        let id: String
        let name: String
        let uri: String
        let images: [PlayerState.Image]?
        let owner: Owner?
        let tracks: Count?

        struct Owner: Decodable { let display_name: String? }
        struct Count: Decodable { let total: Int? }
    }

    struct Device: Decodable {
        let id: String?
        let name: String
        let type: String
        let is_active: Bool
        let volume_percent: Int?
    }

    struct SearchResults {
        var tracks: [PlayerState.Item] = []
        var albums: [SimpleAlbum] = []
        var playlists: [SimplePlaylist] = []
        var isEmpty: Bool { tracks.isEmpty && albums.isEmpty && playlists.isEmpty }
    }

    private struct LoosePage<T: Decodable>: Decodable {
        // Spotify sometimes puts null into playlist lists
        let items: [T?]
    }

    private struct SearchResponse: Decodable {
        let tracks: LoosePage<PlayerState.Item>?
        let albums: LoosePage<SimpleAlbum>?
        let playlists: LoosePage<SimplePlaylist>?
    }

    static func search(_ query: String) async throws -> SearchResults {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let q = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        guard let data = try await request("GET", "/search?q=\(q)&type=track,album,playlist&limit=10") else {
            return SearchResults()
        }
        guard let response = try? JSONDecoder().decode(SearchResponse.self, from: data) else {
            throw SpotifyError.badResponse
        }
        return SearchResults(
            tracks: response.tracks?.items.compactMap { $0 } ?? [],
            albums: response.albums?.items.compactMap { $0 } ?? [],
            playlists: response.playlists?.items.compactMap { $0 } ?? []
        )
    }

    static func myPlaylists(limit: Int = 50) async throws -> [SimplePlaylist] {
        guard let data = try await request("GET", "/me/playlists?limit=\(limit)") else { return [] }
        guard let page = try? JSONDecoder().decode(LoosePage<SimplePlaylist>.self, from: data) else {
            throw SpotifyError.badResponse
        }
        return page.items.compactMap { $0 }
    }

    static func devices() async throws -> [Device] {
        struct Response: Decodable { let devices: [Device] }
        guard let data = try await request("GET", "/me/player/devices") else { return [] }
        return (try? JSONDecoder().decode(Response.self, from: data))?.devices ?? []
    }

    /// Moves playback to another device (and keeps playing).
    static func transfer(to deviceID: String) async throws {
        _ = try await request("PUT", "/me/player", body: ["device_ids": [deviceID], "play": true])
    }

    /// Plays a track, or an album / playlist from its start. Needs Premium.
    static func play(uri: String) async throws {
        let body: [String: Any] = uri.contains(":track:") ? ["uris": [uri]] : ["context_uri": uri]
        _ = try await request("PUT", "/me/player/play", body: body)
    }

    /// Creates a private playlist with these tracks; returns its URI.
    static func createPlaylist(name: String, description: String, uris: [String]) async throws -> String {
        struct Me: Decodable { let id: String }
        struct Created: Decodable { let id: String; let uri: String }
        guard let meData = try await request("GET", "/me"),
              let me = try? JSONDecoder().decode(Me.self, from: meData) else { throw SpotifyError.badResponse }
        guard let data = try await request("POST", "/users/\(me.id)/playlists",
                                           body: ["name": name, "public": false, "description": description]),
              let created = try? JSONDecoder().decode(Created.self, from: data) else { throw SpotifyError.badResponse }
        if !uris.isEmpty {
            _ = try await request("POST", "/playlists/\(created.id)/tracks", body: ["uris": Array(uris.prefix(100))])
        }
        return created.uri
    }

    // MARK: Library and queue

    private struct TracksResponse: Decodable {
        let tracks: [PlayerState.Item?]
    }

    /// Names, artists and covers for track ids (used for Spotify's technical log, which only has ids).
    static func tracks(ids: [String]) async throws -> [PlayerState.Item] {
        var result: [PlayerState.Item] = []
        var batchWorks = true
        var index = 0
        while index < ids.count {
            let chunk = Array(ids[index..<min(index + 50, ids.count)])
            do {
                if batchWorks {
                    do {
                        if let data = try await request("GET", "/tracks?ids=\(chunk.joined(separator: ","))") {
                            result += try JSONDecoder().decode(TracksResponse.self, from: data).tracks.compactMap { $0 }
                        }
                    } catch SpotifyError.http(let status) where status == 403 || status == 404 {
                        // Some apps may only ask for one track at a time
                        batchWorks = false
                        continue
                    }
                } else {
                    for id in chunk {
                        if let data = try? await request("GET", "/tracks/\(id)"),
                           let item = try? JSONDecoder().decode(PlayerState.Item.self, from: data) {
                            result.append(item)
                        }
                    }
                }
                index += 50
            } catch SpotifyError.http(429) {
                // Too many requests: wait and try the same chunk again
                try await Task.sleep(for: .seconds(5))
            } catch {
                // Skip a chunk that failed for another reason instead of losing everything
                index += 50
            }
        }
        return result
    }

    /// Is the track in "Liked Songs"?
    static func isSaved(trackID: String) async throws -> Bool {
        guard let data = try await request("GET", "/me/tracks/contains?ids=\(trackID)") else { return false }
        return (try? JSONDecoder().decode([Bool].self, from: data))?.first ?? false
    }

    static func setSaved(_ saved: Bool, trackID: String) async throws {
        _ = try await request(saved ? "PUT" : "DELETE", "/me/tracks?ids=\(trackID)")
    }

    private struct QueueResponse: Decodable {
        let queue: [PlayerState.Item]
    }

    /// What plays next in Spotify.
    static func queue() async throws -> [PlayerState.Item] {
        guard let data = try await request("GET", "/me/player/queue") else { return [] }
        do {
            return try JSONDecoder().decode(QueueResponse.self, from: data).queue
        } catch {
            throw SpotifyError.badResponse
        }
    }

    enum Command {
        case seek(Int)
        case play, pause, next, previous
        case shuffle(Bool)
        /// "off", "context" (whole album/playlist) or "track"
        case repeatMode(String)
    }

    /// Playback control. Spotify only allows it for Premium accounts.
    static func send(_ command: Command) async throws {
        switch command {
        case .seek(let ms): _ = try await request("PUT", "/me/player/seek?position_ms=\(max(0, ms))")
        case .play: _ = try await request("PUT", "/me/player/play")
        case .pause: _ = try await request("PUT", "/me/player/pause")
        case .next: _ = try await request("POST", "/me/player/next")
        case .previous: _ = try await request("POST", "/me/player/previous")
        case .shuffle(let on): _ = try await request("PUT", "/me/player/shuffle?state=\(on)")
        case .repeatMode(let state): _ = try await request("PUT", "/me/player/repeat?state=\(state)")
        }
    }
}
