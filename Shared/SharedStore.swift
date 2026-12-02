import Foundation

/// The App Group folder shared by SkyTify and its widget.
///
/// Sideloading tools (AltStore, SideStore, Sideloadly) often rename App Groups
/// and bundle IDs when they re-sign the app, so every likely name is tried and
/// the first one the system actually grants is used.
enum SharedStore {
    static let defaultGroup = "group.com.skychikk.skytify"

    static let containerURL: URL? = {
        for group in candidateGroups {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
                return url
            }
        }
        return nil
    }()

    private static var hostAppBundle: Bundle {
        let url = Bundle.main.bundleURL
        guard url.pathExtension == "appex" else { return .main }
        // App.app/PlugIns/Widget.appex -> App.app
        return Bundle(url: url.deletingLastPathComponent().deletingLastPathComponent()) ?? .main
    }

    private static var candidateGroups: [String] {
        var result: [String] = []
        for bundle in [Bundle.main, hostAppBundle] {
            if let groups = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
                result += groups
            }
        }
        if let id = hostAppBundle.bundleIdentifier {
            result.append("group.\(id)")
        }
        result.append(defaultGroup)
        var seen = Set<String>()
        return result.filter { seen.insert($0).inserted }
    }
}

/// Spotify login, shared so the widget can refresh tokens on its own.
struct SpotifySession: Codable {
    var clientID: String
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userName: String?
}

enum SpotifySessionStore {
    private static var fileURL: URL? {
        SharedStore.containerURL?.appendingPathComponent("spotify-session.json")
    }

    static func load() -> SpotifySession? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SpotifySession.self, from: data)
    }

    static func save(_ session: SpotifySession) throws {
        guard let url = fileURL else { throw SpotifyError.noSharedContainer }
        let data = try JSONEncoder().encode(session)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func clear() {
        guard let url = fileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
