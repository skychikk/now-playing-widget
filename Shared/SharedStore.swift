import Foundation

/// The App Group folder shared by SkyTify and its widget.
///
/// Sideloading tools rename App Groups and bundle IDs when they re-sign the
/// app, so the groups this build was really signed with are read from its own
/// code signature and provisioning profile, and every candidate is tried.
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

    /// App Groups in this binary's code signature.
    static let signedGroups: [String] = EntitlementsReader.appGroups(inFileAt: Bundle.main.executableURL)

    /// App Groups the provisioning profile allows.
    static let profileGroups: [String] = EntitlementsReader.appGroups(
        inFileAt: hostAppBundle.url(forResource: "embedded", withExtension: "mobileprovision")
    )

    static var hostAppBundle: Bundle {
        let url = Bundle.main.bundleURL
        guard url.pathExtension == "appex" else { return .main }
        // SkyTify.app/PlugIns/Widget.appex -> SkyTify.app
        return Bundle(url: url.deletingLastPathComponent().deletingLastPathComponent()) ?? .main
    }

    static var candidateGroups: [String] {
        var result = signedGroups + profileGroups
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
        return result.filter { !$0.contains("*") && seen.insert($0).inserted }
    }
}

/// Finds entitlements plists inside a signed binary or a .mobileprovision file.
enum EntitlementsReader {
    private static let key = "com.apple.security.application-groups"

    static func appGroups(inFileAt url: URL?) -> [String] {
        guard let url, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        let open = Data("<?xml".utf8)
        let close = Data("</plist>".utf8)
        var groups: [String] = []
        var cursor = data.startIndex
        while let start = data.range(of: open, in: cursor..<data.endIndex),
              let end = data.range(of: close, in: start.upperBound..<data.endIndex) {
            cursor = end.upperBound
            let chunk = data.subdata(in: start.lowerBound..<end.upperBound)
            guard let plist = try? PropertyListSerialization.propertyList(from: chunk, format: nil) as? [String: Any] else {
                continue
            }
            if let found = plist[key] as? [String] { groups += found }
            if let nested = plist["Entitlements"] as? [String: Any], let found = nested[key] as? [String] {
                groups += found
            }
        }
        return groups
    }
}

enum WidgetDesign: String, Codable, CaseIterable, Identifiable {
    case classic, pulse, cover
    var id: String { rawValue }
    var title: String {
        switch self {
        case .classic: return "Классический"
        case .pulse: return "Pulse"
        case .cover: return "Обложка"
        }
    }
}

/// The design picked in the app's "Дизайн Pulse" tab. The widget can read it
/// only through the App Group; otherwise it's chosen in "Изменить виджет".
enum WidgetSettings {
    private static let key = "widget-design"

    private static var fileURL: URL? {
        SharedStore.containerURL?.appendingPathComponent("widget-design.txt")
    }

    static var design: WidgetDesign {
        get {
            if let url = fileURL, let text = try? String(contentsOf: url, encoding: .utf8),
               let value = WidgetDesign(rawValue: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return value
            }
            return WidgetDesign(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .classic
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
            if let url = fileURL {
                try? newValue.rawValue.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }
}

/// Spotify login, shared so the widget can refresh tokens on its own.
struct SpotifySession: Codable {
    var clientID: String
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userName: String?
    /// Granted scopes (nil for logins made before 1.5).
    var scope: String?

    var hasPlaylistAccess: Bool {
        let granted = Set((scope ?? "").split(separator: " ").map(String.init))
        return SpotifyAPI.playlistScopes.allSatisfy(granted.contains)
    }

    var hasLibraryAccess: Bool {
        let granted = Set((scope ?? "").split(separator: " ").map(String.init))
        return SpotifyAPI.libraryScopes.allSatisfy(granted.contains)
    }

    var hasStatsAccess: Bool {
        let granted = Set((scope ?? "").split(separator: " ").map(String.init))
        return SpotifyAPI.statsScopes.allSatisfy(granted.contains)
    }
}

/// Stores the Spotify login in the App Group when there is one. Without it
/// (some sideloading tools can't create App Groups) the app and the widget
/// each keep their own login: the widget gets its own via a "widget key"
/// pasted into the widget's settings.
enum SpotifySessionStore {
    private static let defaultsKey = "spotify-session"
    private static let widgetKeyHashKey = "spotify-widget-key-hash"
    private static let widgetKeyPrefix = "skytify1."

    static var usesSharedContainer: Bool { SharedStore.containerURL != nil }

    private static var fileURL: URL? {
        SharedStore.containerURL?.appendingPathComponent("spotify-session.json")
    }

    static func load() -> SpotifySession? {
        let data: Data?
        if let url = fileURL {
            data = try? Data(contentsOf: url)
        } else {
            data = UserDefaults.standard.data(forKey: defaultsKey)
        }
        guard let data else { return nil }
        return try? JSONDecoder().decode(SpotifySession.self, from: data)
    }

    static func save(_ session: SpotifySession) throws {
        let data = try JSONEncoder().encode(session)
        if let url = fileURL {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } else {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    static func clear() {
        if let url = fileURL {
            try? FileManager.default.removeItem(at: url)
        } else {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
            UserDefaults.standard.removeObject(forKey: widgetKeyHashKey)
        }
    }

    // MARK: Widget key (mode without an App Group)

    private struct WidgetKey: Codable {
        let c: String // client ID
        let r: String // refresh token
    }

    static func makeWidgetKey(clientID: String, refreshToken: String) -> String? {
        guard let json = try? JSONEncoder().encode(WidgetKey(c: clientID, r: refreshToken)) else { return nil }
        let base64 = json.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return widgetKeyPrefix + base64
    }

    /// Called by the widget: starts its own login from a pasted key, once per key.
    static func adoptWidgetKey(_ rawKey: String?) {
        guard !usesSharedContainer else { return }
        let key = (rawKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.hasPrefix(widgetKeyPrefix) else { return }

        let fingerprint = String(StableHash.of(key))
        guard UserDefaults.standard.string(forKey: widgetKeyHashKey) != fingerprint else { return }

        var base64 = String(key.dropFirst(widgetKeyPrefix.count))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64),
              let decoded = try? JSONDecoder().decode(WidgetKey.self, from: data) else { return }

        let session = SpotifySession(clientID: decoded.c, accessToken: "", refreshToken: decoded.r,
                                     expiresAt: .distantPast, userName: nil)
        if (try? save(session)) != nil {
            UserDefaults.standard.set(fingerprint, forKey: widgetKeyHashKey)
        }
    }
}
