import AuthenticationServices
import CryptoKit
import MediaPlayer
import SwiftUI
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
        didSet { UserDefaults.standard.set(clientID, forKey: Self.clientIDKey) }
    }
    @Published var message: AppMessage?
    /// Set when the widget's "connect" tile opened the app.
    @Published var connectRequested = false

    private static let clientIDKey = "SpotifyClientID"

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.clientIDKey) ?? ""
        let built = (Bundle.main.object(forInfoDictionaryKey: Self.clientIDKey) as? String) ?? ""
        clientID = saved.isEmpty && built.count >= 16 && !built.contains("$(") ? built : saved
        reload()
    }

    var hasValidClientID: Bool { trimmedClientID.count >= 16 }

    private var trimmedClientID: String {
        clientID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func reload() {
        let session = SpotifySessionStore.load()
        isConnected = session != nil
        userName = session?.userName
    }

    /// skytify://spotify/connect, opened by tapping the widget.
    func handle(_ url: URL) {
        guard url.scheme == "skytify", url.host == "spotify" else { return }
        connectRequested = true
    }

    func connect(using auth: WebAuthenticationSession) async {
        let clientID = trimmedClientID
        guard clientID.count >= 16 else {
            message = AppMessage(title: "Нужен Client ID",
                                 text: "Скопируй его со страницы своего приложения на developer.spotify.com (32 символа).")
            return
        }
        guard SharedStore.containerURL != nil else {
            message = AppMessage(title: "Виджет не видит приложение",
                                 text: SpotifyError.noSharedContainer.localizedDescription)
            return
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
        guard let url = components.url else { return }

        let callback: URL
        do {
            callback = try await auth.authenticate(
                using: url,
                callbackURLScheme: SpotifyAPI.callbackScheme,
                preferredBrowserSession: .shared
            )
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            message = AppMessage(title: "Не получилось открыть вход в Spotify", text: error.localizedDescription)
            return
        }

        let query = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = query.first(where: { $0.name == "code" })?.value else {
            let reason = query.first(where: { $0.name == "error" })?.value ?? "неизвестная ошибка"
            message = AppMessage(title: "Не получилось войти в Spotify", text: explain(reason))
            return
        }

        do {
            let tokens = try await SpotifyAPI.tokenRequest([
                "grant_type": "authorization_code",
                "code": code,
                "redirect_uri": SpotifyAPI.redirectURI,
                "client_id": clientID,
                "code_verifier": verifier,
            ])
            guard let refreshToken = tokens.refresh_token else { throw SpotifyError.badResponse }
            var session = SpotifySession(
                clientID: clientID,
                accessToken: tokens.access_token,
                refreshToken: refreshToken,
                expiresAt: Date().addingTimeInterval(tokens.expires_in),
                userName: nil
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
            message = AppMessage(title: "Spotify подключён 🎧",
                                 text: "Привет\(name)! Включи трек в Spotify на любом устройстве, и виджет его покажет.")
        } catch {
            message = AppMessage(title: "Не получилось подключить Spotify", text: error.localizedDescription)
        }
    }

    func disconnect() {
        SpotifySessionStore.clear()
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
