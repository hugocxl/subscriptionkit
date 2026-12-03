import Foundation
import Security

/// Stores the session token as a generic password, readable only by this app on this device.
struct Keychain: Sendable {
    let service: String

    /// Reads the token off the main thread: a keychain read can block, for example on an access prompt.
    func load() async -> String? {
        await Task.detached(priority: .userInitiated) { read() }.value
    }

    func read() -> String? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(
            query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary,
            &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ token: String) {
        delete()
        let attributes = query.merging([
            kSecValueData: Data(token.utf8),
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        SecItemAdd(attributes as CFDictionary, nil)
    }

    func delete() {
        SecItemDelete(query as CFDictionary)
    }

    private var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: "session",
        ]
    }
}
