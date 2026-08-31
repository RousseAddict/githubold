import Foundation
import Security

/// Personal Access Token storage. The token is the only real secret this app holds,
/// so it lives in the Keychain rather than UserDefaults (a plain plist on disk).
///
/// IMPORTANT: keychain access requires the app to be signed with an
/// `application-identifier` / `keychain-access-groups` entitlement. An ad-hoc
/// signature with no entitlements has no access group, and every call fails with
/// errSecMissingEntitlement (-34018). build.sh embeds those entitlements at the
/// codesign step — if that regresses, sign-in breaks with "Not signed in".
enum Keychain {
    private static let service = "com.githubold.credentials"
    private static let account = "pat"

    private static var baseQuery: [String: Any] {
        return [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    /// Returns the raw OSStatus so callers can report *why* a save failed. Returning
    /// Bool here previously meant an entitlement failure was indistinguishable from
    /// any other error, and the discarded result made it silent.
    static func saveToken(_ token: String) -> OSStatus {
        guard let data = token.data(using: .utf8) else { return errSecParam }
        SecItemDelete(baseQuery as CFDictionary)   // no upsert primitive; delete then add
        var q = baseQuery
        q[kSecValueData as String] = data
        // AfterFirstUnlock rather than WhenUnlocked, so a background refresh isn't locked out.
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(q as CFDictionary, nil)
    }

    static func loadToken() -> String? {
        var q = baseQuery
        q[kSecReturnData as String] = kCFBooleanTrue
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data,
              let token = String(data: data, encoding: .utf8), !token.isEmpty
        else { return nil }
        return token
    }

    @discardableResult
    static func deleteToken() -> Bool {
        let s = SecItemDelete(baseQuery as CFDictionary)
        return s == errSecSuccess || s == errSecItemNotFound
    }

    static var hasToken: Bool { return loadToken() != nil }

    /// SecCopyErrorMessageString is macOS-only, so map the cases we actually hit.
    static func describe(_ status: OSStatus) -> String {
        switch status {
        case errSecSuccess:            return "OK"
        case errSecDuplicateItem:      return "Item already exists (-25299)"
        case errSecItemNotFound:       return "Item not found (-25300)"
        case errSecInteractionNotAllowed:
            return "Keychain locked (-25308) - unlock the device and retry"
        case -34018:
            return "Missing keychain entitlement (-34018) - the app signature has no "
                 + "keychain access group. Rebuild with entitlements."
        case errSecParam:              return "Bad parameter (-50)"
        default:                       return "Keychain error \(status)"
        }
    }
}
