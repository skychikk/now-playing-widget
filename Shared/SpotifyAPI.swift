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
    static let scopes = "user-read-playback-state user-modify-playback-state user-read-currently-playing user-top-read user-read-recently-played user-library-read user-library-modify"
    /// Scopes needed by the Top and History tabs (added in 1.5).
    static let statsScopes = ["user-top-read", "user-read-recently-played"]
    /// Scopes for the "like" heart (added in 2.0).
    static let libraryScopes = ["user-library-read", "user-library-modify"]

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

    private static func request(_ method: String, _ path: String) async throws -> Data? {
        let token = try await validAccessToken()
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1" + path)!)
        request.httpMethod = method
        request.timeoutInterval = 12
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if method != "GET" { request.httpBody = Data() }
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

    // MARK: Stats

    enum TimeRange: String, CaseIterable, Identifiable {
        case short = "short_term"
        case medium = "medium_term"
        case long = "long_term"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .short: return "4 недели"
            case .medium: return "6 месяцев"
            case .long: return "Всё время"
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

    // MARK: Library and queue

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
