import AuthenticationServices
import Security
import SwiftUI
import WidgetKit

// MARK: - Config

/// SkyTify's Supabase project. The publishable key is meant to ship inside
/// apps; every table is protected so each person sees only their own data.
enum SupabaseConfig {
    static let url = URL(string: "https://bzrbxzxxvessxwhticgr.supabase.co")!
    static let key = "sb_publishable_QGg7WxBmpzed0uOp09TBCQ_o-Q5n_K8"
    static let redirect = "skytify://auth-callback"
}

struct CloudSession: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userID: String
    var email: String?
}

enum CloudError: LocalizedError {
    case http(Int, String?)
    case badResponse
    case notSignedIn

    var errorDescription: String? {
        switch self {
        case .http(429, _):
            return "Слишком много писем подряд. Подожди немного и попробуй снова."
        case .http(_, let message?) where message.localizedCaseInsensitiveContains("provider is not enabled"):
            return "Вход через Google ещё не включён в настройках SkyTify. Пока войди по коду на почту."
        case .http(_, let message?) where message.localizedCaseInsensitiveContains("expired") || message.localizedCaseInsensitiveContains("invalid"):
            return "Код неверный или устарел. Запроси новое письмо."
        case .http(let code, let message):
            return "Облако ответило ошибкой \(code)" + (message.map { ": \($0)" } ?? "")
        case .badResponse:
            return "Облако прислало непонятный ответ."
        case .notSignedIn:
            return "Сначала войди в аккаунт."
        }
    }
}

/// Small Keychain wrapper: the login survives reinstalling the app.
enum CloudKeychain {
    private static let service = "com.skychikk.skytify.cloud"

    static func save(_ session: CloudSession?) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: "session"]
        SecItemDelete(query as CFDictionary)
        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }

    static func load() -> CloudSession? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: "session",
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(CloudSession.self, from: data)
    }
}

// MARK: - Account and sync

/// Sign in with an emailed code / link or with Google, and keep the
/// listening diary, notes and profile in sync through the cloud.
@MainActor
final class CloudAccount: ObservableObject {
    static let shared = CloudAccount()

    @Published private(set) var session: CloudSession?
    @Published private(set) var isWorking = false
    @Published private(set) var isSyncing = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var codeSentTo: String?
    @Published var errorText: String?
    /// The cloud collector for Spotify (nil = not connected).
    @Published private(set) var collector: CollectorStatus?

    struct CollectorStatus: Decodable {
        let enabled: Bool
        let last_run: String?
        let last_error: String?
        let collected_total: Int

        var lastRun: Date? { last_run.flatMap(parseSupabaseDate) }
    }

    private var verifier: String? {
        get { UserDefaults.standard.string(forKey: "cloud.pkce") }
        set { UserDefaults.standard.set(newValue, forKey: "cloud.pkce") }
    }
    private var syncedIDs: Set<String>
    private var lastPull: String? {
        get { UserDefaults.standard.string(forKey: "cloud.lastPull") }
        set { UserDefaults.standard.set(newValue, forKey: "cloud.lastPull") }
    }
    private var avatarUploaded: String? {
        get { UserDefaults.standard.string(forKey: "cloud.avatarHash") }
        set { UserDefaults.standard.set(newValue, forKey: "cloud.avatarHash") }
    }

    private init() {
        session = ScreenshotMode.isDemo ? nil : CloudKeychain.load()
        syncedIDs = Set(UserDefaults.standard.stringArray(forKey: "cloud.synced") ?? [])
        lastSync = UserDefaults.standard.object(forKey: "cloud.lastSync") as? Date
    }

    var isSignedIn: Bool { session != nil }

    // MARK: Email

    func sendCode(to rawEmail: String) async {
        let email = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard email.contains("@"), email.contains(".") else {
            errorText = "Проверь адрес почты."
            return
        }
        isWorking = true
        defer { isWorking = false }
        let verifier = PKCE.makeVerifier()
        self.verifier = verifier
        do {
            let redirect = SupabaseConfig.redirect.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            _ = try await auth("POST", "/auth/v1/otp?redirect_to=\(redirect)", body: [
                "email": email,
                "create_user": true,
                "code_challenge": PKCE.challenge(for: verifier),
                "code_challenge_method": "s256",
            ])
            codeSentTo = email
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// The 6-digit code from the email.
    func verify(code: String) async {
        guard let email = codeSentTo else { return }
        let token = code.filter(\.isNumber)
        guard token.count >= 6 else {
            errorText = "В коде должно быть 6 цифр."
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let data = try await auth("POST", "/auth/v1/verify", body: ["type": "email", "email": email, "token": token])
            try await finishSignIn(data)
        } catch {
            errorText = error.localizedDescription
        }
    }

    func cancelCode() {
        codeSentTo = nil
        errorText = nil
    }

    // MARK: Google

    func signInWithGoogle(using webAuth: WebAuthenticationSession) async {
        isWorking = true
        defer { isWorking = false }
        let verifier = PKCE.makeVerifier()
        self.verifier = verifier
        var components = URLComponents(url: SupabaseConfig.url.appendingPathComponent("auth/v1/authorize"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "provider", value: "google"),
            URLQueryItem(name: "redirect_to", value: SupabaseConfig.redirect),
            URLQueryItem(name: "code_challenge", value: PKCE.challenge(for: verifier)),
            URLQueryItem(name: "code_challenge_method", value: "s256"),
        ]
        do {
            let callback = try await webAuth.authenticate(using: components.url!, callbackURLScheme: "skytify",
                                                          preferredBrowserSession: .shared)
            try await handleCallback(callback)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: Links

    /// skytify://auth-callback?code=… from the email link or Google.
    func handle(_ url: URL) -> Bool {
        guard url.scheme == "skytify", url.host == "auth-callback" else { return false }
        Task {
            isWorking = true
            defer { isWorking = false }
            do {
                try await handleCallback(url)
            } catch {
                errorText = error.localizedDescription
            }
        }
        return true
    }

    private func handleCallback(_ url: URL) async throws {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let description = items.first(where: { $0.name == "error_description" })?.value {
            throw CloudError.http(400, description)
        }
        guard let code = items.first(where: { $0.name == "code" })?.value, let verifier else {
            throw CloudError.badResponse
        }
        let data = try await auth("POST", "/auth/v1/token?grant_type=pkce", body: ["auth_code": code, "code_verifier": verifier])
        try await finishSignIn(data)
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String
        let expires_in: Double
        let user: User
        struct User: Decodable {
            let id: String
            let email: String?
        }
    }

    private func finishSignIn(_ data: Data) async throws {
        guard let token = try? JSONDecoder().decode(TokenResponse.self, from: data) else { throw CloudError.badResponse }
        let session = CloudSession(accessToken: token.access_token, refreshToken: token.refresh_token,
                                   expiresAt: Date().addingTimeInterval(token.expires_in),
                                   userID: token.user.id, email: token.user.email)
        // A different account must not inherit what was synced for another one
        if self.session?.userID != session.userID {
            syncedIDs = []
            lastPull = nil
            avatarUploaded = nil
            saveSynced()
        }
        self.session = session
        CloudKeychain.save(session)
        verifier = nil
        codeSentTo = nil
        errorText = nil
        await sync()
    }

    // MARK: Cloud collector

    private func loadCollector(_ token: String) async throws {
        let data = try await Self.send("GET", "/rest/v1/spotify_links?select=enabled,last_run,last_error,collected_total",
                                       body: nil, token: token)
        collector = (try? JSONDecoder().decode([CollectorStatus].self, from: data))?.first
    }

    /// Gives the server its own Spotify permission and collects right away.
    func enableCollector(clientID: String, refreshToken: String) async {
        guard let userID = session?.userID else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let token = try await validToken()
            let row: [String: Any] = ["user_id": userID, "client_id": clientID, "refresh_token": refreshToken,
                                      "enabled": true, "last_error": NSNull()]
            _ = try await Self.send("POST", "/rest/v1/spotify_links?on_conflict=user_id", body: [row], token: token,
                                    headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
            _ = try await Self.send("POST", "/functions/v1/collect-spotify", body: [String: Any](), token: token)
            errorText = nil
            await sync()
            try? await loadCollector(try await validToken())
        } catch {
            errorText = "Не получилось включить сбор: \(error.localizedDescription)"
        }
    }

    func disableCollector() async {
        guard let userID = session?.userID else { return }
        do {
            let token = try await validToken()
            _ = try await Self.send("DELETE", "/rest/v1/spotify_links?user_id=eq.\(userID)", body: nil, token: token)
            collector = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    func signOut() {
        if let token = session?.accessToken {
            Task { _ = try? await Self.send("POST", "/auth/v1/logout", body: nil, token: token) }
        }
        session = nil
        collector = nil
        CloudKeychain.save(nil)
        syncedIDs = []
        lastPull = nil
        avatarUploaded = nil
        saveSynced()
        lastSync = nil
        UserDefaults.standard.removeObject(forKey: "cloud.lastSync")
    }

    // MARK: Requests

    private func auth(_ method: String, _ path: String, body: [String: Any]?) async throws -> Data {
        try await Self.send(method, path, body: body, token: nil)
    }

    private func validToken() async throws -> String {
        guard var session else { throw CloudError.notSignedIn }
        if session.expiresAt.timeIntervalSinceNow > 60 { return session.accessToken }
        let data = try await auth("POST", "/auth/v1/token?grant_type=refresh_token", body: ["refresh_token": session.refreshToken])
        guard let token = try? JSONDecoder().decode(TokenResponse.self, from: data) else { throw CloudError.badResponse }
        session.accessToken = token.access_token
        session.refreshToken = token.refresh_token
        session.expiresAt = Date().addingTimeInterval(token.expires_in)
        self.session = session
        CloudKeychain.save(session)
        return session.accessToken
    }

    private static func send(_ method: String, _ path: String, body: Any?, token: String?,
                             headers: [String: String] = [:], rawBody: Data? = nil) async throws -> Data {
        var request = URLRequest(url: URL(string: SupabaseConfig.url.absoluteString + path)!)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue(SupabaseConfig.key, forHTTPHeaderField: "apikey")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if let rawBody {
            request.httpBody = rawBody
        } else if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let message = (json?["msg"] ?? json?["message"] ?? json?["error_description"] ?? json?["error"]) as? String
            throw CloudError.http(status, message)
        }
        return data
    }

    // MARK: Sync

    private var lastAutoSync = Date.distantPast

    /// Called every few seconds while the app is open; syncs every 5 minutes.
    func syncIfNeeded() async {
        guard isSignedIn, !isSyncing, Date().timeIntervalSince(lastAutoSync) > 300 else { return }
        await sync()
    }

    func sync() async {
        guard isSignedIn, !isSyncing else { return }
        isSyncing = true
        lastAutoSync = Date()
        defer { isSyncing = false }
        do {
            let token = try await validToken()
            try await pushPlays(token)
            try await pullPlays(token)
            try await syncNotes(token)
            try await syncProfile(token)
            try? await loadCollector(token)
            lastSync = Date()
            UserDefaults.standard.set(lastSync, forKey: "cloud.lastSync")
            errorText = nil
        } catch {
            errorText = "Синхронизация не удалась: \(error.localizedDescription)"
        }
    }

    private static let iso: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    /// Postgres sends microseconds; the formatter wants at most milliseconds.
    private static func parseDate(_ text: String) -> Date? {
        var value = text
        if let dot = value.firstIndex(of: "."),
           let end = value[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            let digits = value[value.index(after: dot)..<end]
            if digits.count > 3 {
                value.replaceSubrange(value.index(after: dot)..<end, with: digits.prefix(3))
            }
        }
        return iso.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    private func pushPlays(_ token: String) async throws {
        let pending = ListeningLog.shared.plays.filter { !syncedIDs.contains($0.id.uuidString) }
        for start in stride(from: 0, to: pending.count, by: 500) {
            let batch = pending[start..<min(start + 500, pending.count)]
            let rows: [[String: Any]] = batch.map { play in
                var row: [String: Any] = [
                    "id": play.id.uuidString,
                    "source": play.source,
                    "title": play.title,
                    "artist": play.artist,
                    "album": play.album,
                    "duration": play.duration,
                    "started_at": Self.iso.string(from: play.startedAt),
                    "listened": play.listened,
                ]
                if let artwork = play.artworkURL { row["artwork_url"] = artwork }
                if let uri = play.uri { row["uri"] = uri }
                return row
            }
            _ = try await Self.send("POST", "/rest/v1/plays", body: rows, token: token,
                                    headers: ["Prefer": "resolution=ignore-duplicates,return=minimal"])
            for play in batch { syncedIDs.insert(play.id.uuidString) }
            saveSynced()
        }
    }

    private struct PlayRow: Decodable {
        let id: String
        let source: String
        let title: String
        let artist: String
        let album: String
        let duration: Double
        let started_at: String
        let listened: Double
        let artwork_url: String?
        let uri: String?
        let created_at: String
    }

    private func pullPlays(_ token: String) async throws {
        while true {
            var path = "/rest/v1/plays?select=id,source,title,artist,album,duration,started_at,listened,artwork_url,uri,created_at&order=created_at.asc&limit=1000"
            if let lastPull, let encoded = lastPull.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
                path += "&created_at=gt.\(encoded)"
            }
            let data = try await Self.send("GET", path, body: nil, token: token)
            guard let rows = try? JSONDecoder().decode([PlayRow].self, from: data) else { throw CloudError.badResponse }
            let local = Set(ListeningLog.shared.plays.map(\.id.uuidString))
            let incoming: [Play] = rows.compactMap { row in
                guard !local.contains(row.id), let id = UUID(uuidString: row.id),
                      let started = Self.parseDate(row.started_at) else { return nil }
                return Play(id: id, source: row.source, title: row.title, artist: row.artist, album: row.album,
                            duration: row.duration, startedAt: started, listened: row.listened,
                            artworkURL: row.artwork_url, uri: row.uri)
            }
            if !incoming.isEmpty { _ = ListeningLog.shared.merge(incoming) }
            for row in rows { syncedIDs.insert(row.id) }
            saveSynced()
            if let last = rows.last { lastPull = last.created_at }
            if rows.count < 1000 { break }
        }
    }

    private struct NoteRow: Codable {
        let key: String
        let tags: [String]
        let text: String
    }

    private func syncNotes(_ token: String) async throws {
        let data = try await Self.send("GET", "/rest/v1/notes?select=key,tags,text", body: nil, token: token)
        if let rows = try? JSONDecoder().decode([NoteRow].self, from: data) {
            var incoming: [String: TrackNote] = [:]
            for row in rows { incoming[row.key] = TrackNote(tags: row.tags, text: row.text) }
            _ = NotesStore.shared.merge(incoming)
        }
        let rows: [[String: Any]] = NotesStore.shared.notes.map { ["key": $0.key, "tags": $0.value.tags, "text": $0.value.text] }
        guard !rows.isEmpty else { return }
        _ = try await Self.send("POST", "/rest/v1/notes?on_conflict=user_id,key", body: rows, token: token,
                                headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
    }

    private func syncProfile(_ token: String) async throws {
        guard let userID = session?.userID else { return }
        let profile = ProfileStore.shared
        let avatarPath = "\(userID)/avatar.jpg"

        // New device: take name and photo from the cloud
        if !profile.hasProfile {
            let data = try await Self.send("GET", "/rest/v1/profiles?select=name,avatar_path&id=eq.\(userID)", body: nil, token: token)
            struct Row: Decodable { let name: String?; let avatar_path: String? }
            if let row = (try? JSONDecoder().decode([Row].self, from: data))?.first {
                var photo: Data?
                if row.avatar_path != nil {
                    photo = try? await Self.send("GET", "/storage/v1/object/authenticated/avatars/\(avatarPath)", body: nil, token: token)
                }
                profile.restore(name: row.name, avatarJPEG: photo)
            }
        }

        // Upload the photo when it changed
        var hasAvatar = false
        if let jpeg = profile.avatarJPEG {
            hasAvatar = true
            let hash = String(StableHash.of(jpeg.base64EncodedString()))
            if hash != avatarUploaded {
                _ = try await Self.send("POST", "/storage/v1/object/avatars/\(avatarPath)", body: nil, token: token,
                                        headers: ["x-upsert": "true", "Content-Type": "image/jpeg"], rawBody: jpeg)
                avatarUploaded = hash
            }
        }
        var row: [String: Any] = ["id": userID, "updated_at": Self.iso.string(from: Date())]
        row["name"] = profile.trimmedName.isEmpty ? NSNull() : profile.trimmedName
        row["avatar_path"] = hasAvatar ? avatarPath : NSNull()
        _ = try await Self.send("POST", "/rest/v1/profiles?on_conflict=id", body: [row], token: token,
                                headers: ["Prefer": "resolution=merge-duplicates,return=minimal"])
    }

    private func saveSynced() {
        UserDefaults.standard.set(Array(syncedIDs), forKey: "cloud.synced")
    }
}

// MARK: - UI

struct CloudAccountCard: View {
    @ObservedObject private var cloud = CloudAccount.shared
    @EnvironmentObject private var spotify: SpotifyConnection
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var email = ""
    @State private var code = ""

    var body: some View {
        Card(title: "Аккаунт и облако", symbol: "icloud.fill", tint: Color(hex: 0x60A5FA)) {
            if let session = cloud.session {
                StatusRow(ok: true, text: "Вход выполнен" + (session.email.map { ": \($0)" } ?? ""))
                Text("Статистика, история, заметки и профиль хранятся в облаке и не пропадут при переустановке. На другом устройстве войди в тот же аккаунт — и всё подтянется.")
                    .cardText()
                HStack(spacing: 8) {
                    if cloud.isSyncing {
                        ProgressView().tint(.white)
                        Text("Синхронизация…").font(.caption)
                    } else if let lastSync = cloud.lastSync {
                        Image(systemName: "checkmark.icloud.fill").foregroundStyle(Color(hex: 0x34D399))
                        Text("Синхронизировано \(lastSync.formatted(date: .abbreviated, time: .shortened))").font(.caption)
                    }
                }
                .foregroundStyle(.white.opacity(0.7))
                collectorSection
                HStack(spacing: 10) {
                    Button {
                        Task { await cloud.sync() }
                    } label: {
                        Label("Синхронизировать", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .disabled(cloud.isSyncing)
                    Button(role: .destructive) {
                        cloud.signOut()
                    } label: {
                        Text("Выйти").frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }
            } else if let sentTo = cloud.codeSentTo {
                Text("Письмо отправлено на \(sentTo).")
                    .font(.subheadline.weight(.semibold))
                Text("Открой его на этом iPhone и нажми ссылку — или введи код из письма.")
                    .cardText()
                TextField("Код из письма", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.3)))
                primaryButton(cloud.isWorking ? nil : "Войти", disabled: code.filter(\.isNumber).count < 6) {
                    Task { await cloud.verify(code: code) }
                }
                HStack {
                    Button("Другая почта") { cloud.cancelCode() }
                    Spacer()
                    Button("Отправить ещё раз") { Task { await cloud.sendCode(to: sentTo) } }
                }
                .font(.footnote.weight(.semibold))
                .tint(.white)
            } else {
                Text("Войди, чтобы статистика и история хранились в облаке: не пропадут при переустановке и будут одинаковыми на всех устройствах.")
                    .cardText()
                TextField("Почта", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.3)))
                primaryButton(cloud.isWorking ? nil : "Получить письмо со входом", disabled: !email.contains("@")) {
                    Task { await cloud.sendCode(to: email) }
                }
                HStack {
                    Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
                    Text("или").font(.caption).foregroundStyle(.white.opacity(0.5))
                    Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
                }
                Button {
                    Task { await cloud.signInWithGoogle(using: webAuth) }
                } label: {
                    HStack(spacing: 10) {
                        Text("G")
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundStyle(LinearGradient(colors: [Color(hex: 0x4285F4), Color(hex: 0xEA4335), Color(hex: 0xFBBC05), Color(hex: 0x34A853)],
                                                            startPoint: .topLeading, endPoint: .bottomTrailing))
                        Text("Войти через Google").fontWeight(.semibold)
                    }
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Capsule().fill(.white))
                }
                .buttonStyle(.plain)
                .disabled(cloud.isWorking)
            }
            if let error = cloud.errorText {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
        }
    }

    /// The server collects Spotify plays every 30 minutes, even with the phone off.
    @ViewBuilder
    private var collectorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().overlay(.white.opacity(0.15))
            Label("Сбор истории Spotify в облаке", systemImage: "antenna.radiowaves.left.and.right")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(SpotifyTag.green)
            if let collector = cloud.collector, collector.enabled {
                StatusRow(ok: collector.last_error == nil, text: collector.last_error == nil ? "Работает" : "Есть ошибка")
                Text("Каждые 30 минут сервер забирает из Spotify то, что ты слушал, даже если телефон выключен. Собрано: \(collector.collected_total.formatted()) \(RussianPlural.word(collector.collected_total, "трек", "трека", "треков")).")
                    .cardText()
                if let lastRun = collector.lastRun {
                    Text("Последний сбор: \(lastRun.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                }
                if let error = collector.last_error {
                    Text(error).font(.caption2).foregroundStyle(.orange).lineLimit(3)
                }
                Button(role: .destructive) {
                    Task { await cloud.disableCollector() }
                } label: {
                    Text("Отключить сбор").frame(maxWidth: .infinity).padding(.vertical, 2)
                }
                .buttonStyle(.bordered)
                .tint(.red)
            } else {
                if cloud.collector?.enabled == false {
                    Text("Сбор остановился: Spotify отозвал разрешение. Включи его снова.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Text("Как на сайтах со статистикой Spotify: сервер каждые 30 минут сам забирает твои треки, и история не прерывается, даже когда SkyTify закрыт.")
                    .cardText()
                Button {
                    Task {
                        if let grant = await spotify.freshGrant(using: webAuth) {
                            await cloud.enableCollector(clientID: grant.clientID, refreshToken: grant.refreshToken)
                        }
                    }
                } label: {
                    Text(spotify.hasValidClientID ? "Собирать историю в облаке" : "Сначала подключи Spotify")
                        .fontWeight(.bold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().fill(SpotifyTag.green))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .disabled(!spotify.hasValidClientID || cloud.isWorking)
                .opacity(spotify.hasValidClientID ? 1 : 0.5)
            }
        }
    }

    private func primaryButton(_ title: String?, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let title {
                    Text(title).fontWeight(.bold)
                } else {
                    ProgressView().tint(.black)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(Capsule().fill(Color(hex: 0x60A5FA)))
            .foregroundStyle(.black)
        }
        .buttonStyle(.plain)
        .disabled(disabled || title == nil)
        .opacity(disabled ? 0.5 : 1)
    }
}

/// Dates from Postgres ("2026-12-15T07:34:34.078123+00:00"), microseconds included.
func parseSupabaseDate(_ text: String) -> Date? {
    var value = text
    if let dot = value.firstIndex(of: "."),
       let end = value[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
        let digits = value[value.index(after: dot)..<end]
        if digits.count > 3 {
            value.replaceSubrange(value.index(after: dot)..<end, with: digits.prefix(3))
        }
    }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
}
