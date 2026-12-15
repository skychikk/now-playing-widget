import AuthenticationServices
import CryptoKit
import MediaPlayer
import SwiftUI
import UIKit
import WidgetKit

struct AppMessage: Identifiable {
    let id = UUID()
    let title: String
    let text: String
}

/// Spotify login for the widget: Authorization Code + PKCE, so only the
/// public Client ID is needed and no secret ships in the app. Tokens go to
/// the App Group, where the widget refreshes them on its own.
@MainActor
final class SpotifyConnection: ObservableObject {
    @Published private(set) var isConnected = false
    @Published private(set) var userName: String?
    @Published private(set) var isWorking = false
    @Published var clientID: String {
        didSet {
            UserDefaults.standard.set(clientID, forKey: Self.clientIDKey)
            SpotifyKeychain.saveClientID(clientID)
        }
    }
    @Published var message: AppMessage?
    /// Set when the widget's "connect" tile opened the app.
    @Published var connectRequested = false
    @Published private(set) var widgetKeyCopied = false

    private static let clientIDKey = "SpotifyClientID"

    init() {
        // After a reinstall UserDefaults is empty, but the Keychain still has it.
        let saved = UserDefaults.standard.string(forKey: Self.clientIDKey).flatMap { $0.isEmpty ? nil : $0 }
            ?? SpotifyKeychain.loadClientID() ?? ""
        let built = (Bundle.main.object(forInfoDictionaryKey: Self.clientIDKey) as? String) ?? ""
        clientID = saved.isEmpty && built.count >= 16 && !built.contains("$(") ? built : saved
        reload()
    }

    var hasValidClientID: Bool { trimmedClientID.count >= 16 }

    private var trimmedClientID: String {
        clientID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @Published private(set) var hasStatsAccess = false
    @Published private(set) var hasLibraryAccess = false
    @Published private(set) var hasPlaylistAccess = false

    func reload() {
        if ScreenshotMode.isDemo {
            isConnected = true
            userName = "Demo"
            hasStatsAccess = true
            hasLibraryAccess = true
            hasPlaylistAccess = true
            return
        }
        var session = SpotifySessionStore.load()
        if let session {
            // Keep the Keychain copy up to date (tokens get refreshed).
            SpotifyKeychain.saveSession(session)
        } else if let saved = SpotifyKeychain.loadSession() {
            // Reinstalled: bring the Spotify login back from the Keychain.
            try? SpotifySessionStore.save(saved)
            session = saved
        }
        isConnected = session != nil
        userName = session?.userName
        hasStatsAccess = session?.hasStatsAccess ?? false
        hasLibraryAccess = session?.hasLibraryAccess ?? false
        hasPlaylistAccess = session?.hasPlaylistAccess ?? false
    }

    /// skytify://spotify/connect, opened by tapping the widget.
    func handle(_ url: URL) {
        guard url.scheme == "skytify", url.host == "spotify" else { return }
        connectRequested = true
    }

    func connect(using auth: WebAuthenticationSession) async {
        guard let result = await authorize(using: auth) else { return }
        let (clientID, tokens) = result

        do {
            guard let refreshToken = tokens.refresh_token else { throw SpotifyError.badResponse }
            var session = SpotifySession(
                clientID: clientID,
                accessToken: tokens.access_token,
                refreshToken: refreshToken,
                expiresAt: Date().addingTimeInterval(tokens.expires_in),
                userName: nil,
                scope: tokens.scope
            )
            try SpotifySessionStore.save(session)

            do {
                session.userName = try await SpotifyAPI.currentUserName()
                try SpotifySessionStore.save(session)
            } catch SpotifyError.http(403) {
                reload()
                message = AppMessage(
                    title: "Почти готово",
                    text: "Вход прошёл, но Spotify не пускает этот аккаунт. На developer.spotify.com → твоё приложение → User Management добавь email своего Spotify‑аккаунта, и виджет заработает."
                )
                return
            }

            reload()
            WidgetCenter.shared.reloadAllTimelines()
            let name = session.userName.map { ", \($0)" } ?? ""
            if SpotifySessionStore.usesSharedContainer {
                message = AppMessage(title: "Spotify подключён 🎧",
                                     text: "Привет\(name)! Включи трек в Spotify на любом устройстве, и виджет его покажет.")
            } else {
                message = AppMessage(title: "Spotify подключён 🎧",
                                     text: "Привет\(name)! Остался один шаг: нажми «Скопировать ключ для виджета» и вставь его в настройки виджета.")
            }
        } catch {
            message = AppMessage(title: "Не получилось подключить Spotify", text: error.localizedDescription)
        }
    }

    /// For installs without an App Group: a separate Spotify login just for
    /// the widget, handed over as a key pasted into the widget's settings.
    func copyWidgetKey(using auth: WebAuthenticationSession) async {
        guard let result = await authorize(using: auth) else { return }
        let (clientID, tokens) = result
        guard let refreshToken = tokens.refresh_token,
              let key = SpotifySessionStore.makeWidgetKey(clientID: clientID, refreshToken: refreshToken) else {
            message = AppMessage(title: "Не получилось создать ключ", text: SpotifyError.badResponse.localizedDescription)
            return
        }
        UIPasteboard.general.string = key
        widgetKeyCopied = true
        message = AppMessage(
            title: "Ключ скопирован 🔑",
            text: "Зажми виджет SkyTify на экране «Домой» → «Изменить виджет» → нажми на поле «Ключ Spotify» → «Вставить». Через минуту виджет покажет Spotify."
        )
    }

    /// Spotify sign-in page → authorization code → tokens.
    /// A separate Spotify login for the cloud collector (its own refresh token).
    func freshGrant(using auth: WebAuthenticationSession) async -> (clientID: String, refreshToken: String)? {
        guard let result = await authorize(using: auth), let refresh = result.1.refresh_token else { return nil }
        return (result.0, refresh)
    }

    private func authorize(using auth: WebAuthenticationSession) async -> (String, SpotifyAPI.TokenResponse)? {
        let clientID = trimmedClientID
        guard clientID.count >= 16 else {
            message = AppMessage(title: "Нужен Client ID",
                                 text: "Скопируй его со страницы своего приложения на developer.spotify.com (32 символа).")
            return nil
        }

        isWorking = true
        defer { isWorking = false }

        let verifier = PKCE.makeVerifier()
        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: SpotifyAPI.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: PKCE.challenge(for: verifier)),
            URLQueryItem(name: "scope", value: SpotifyAPI.scopes),
        ]
        guard let url = components.url else { return nil }

        let callback: URL
        do {
            callback = try await auth.authenticate(
                using: url,
                callbackURLScheme: SpotifyAPI.callbackScheme,
                preferredBrowserSession: .shared
            )
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return nil
        } catch {
            message = AppMessage(title: "Не получилось открыть вход в Spotify", text: error.localizedDescription)
            return nil
        }

        let query = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = query.first(where: { $0.name == "code" })?.value else {
            let reason = query.first(where: { $0.name == "error" })?.value ?? "неизвестная ошибка"
            message = AppMessage(title: "Не получилось войти в Spotify", text: explain(reason))
            return nil
        }

        do {
            let tokens = try await SpotifyAPI.tokenRequest([
                "grant_type": "authorization_code",
                "code": code,
                "redirect_uri": SpotifyAPI.redirectURI,
                "client_id": clientID,
                "code_verifier": verifier,
            ])
            return (clientID, tokens)
        } catch {
            message = AppMessage(title: "Не получилось войти в Spotify", text: error.localizedDescription)
            return nil
        }
    }

    func disconnect() {
        SpotifySessionStore.clear()
        SpotifyKeychain.forgetSession()
        widgetKeyCopied = false
        reload()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func explain(_ reason: String) -> String {
        switch reason {
        case "access_denied":
            return "Ты отменил доступ на странице Spotify."
        case "invalid_client":
            return "Spotify не узнал Client ID. Проверь его и попробуй снова."
        default:
            if reason.lowercased().contains("redirect") {
                return "Добавь в Redirect URIs своего приложения на developer.spotify.com ровно это: \(SpotifyAPI.redirectURI)"
            }
            return reason
        }
    }
}

enum PKCE {
    static func makeVerifier() -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var generator = SystemRandomNumberGenerator()
        return String((0..<64).map { _ in alphabet.randomElement(using: &generator)! })
    }

    static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8)))
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Apple Music access: the widget can't ask for it, so the app does.
@MainActor
final class MusicAccess: ObservableObject {
    @Published private(set) var status = MPMediaLibrary.authorizationStatus()

    func refresh() {
        status = MPMediaLibrary.authorizationStatus()
    }

    func request() {
        MPMediaLibrary.requestAuthorization { newStatus in
            Task { @MainActor [weak self] in
                self?.status = newStatus
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }
}
