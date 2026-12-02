import Foundation
import Security

/// Keeps the Spotify login and Client ID in the iOS Keychain. Unlike the
/// app's files, Keychain items stay on the iPhone when SkyTify is deleted,
/// so after reinstalling (signed with the same Apple ID) you're still in.
enum SpotifyKeychain {
    private static let service = "com.skychikk.skytify.spotify"
    private static let sessionAccount = "session"
    private static let clientIDAccount = "client-id"

    // MARK: Session

    static func saveSession(_ session: SpotifySession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        write(data, account: sessionAccount)
    }

    static func loadSession() -> SpotifySession? {
        guard let data = read(account: sessionAccount) else { return nil }
        return try? JSONDecoder().decode(SpotifySession.self, from: data)
    }

    static func forgetSession() {
        erase(account: sessionAccount)
    }

    // MARK: Client ID

    static func saveClientID(_ clientID: String) {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 16 else { return }
        write(Data(trimmed.utf8), account: clientIDAccount)
    }

    static func loadClientID() -> String? {
        read(account: clientIDAccount).flatMap { String(data: $0, encoding: .utf8) }
    }

    // MARK: Keychain

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func write(_ data: Data, account: String) {
        let query = baseQuery(account)
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item.merge(update) { _, new in new }
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    private static func read(account: String) -> Data? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    private static func erase(account: String) {
        SecItemDelete(baseQuery(account) as CFDictionary)
    }
}
