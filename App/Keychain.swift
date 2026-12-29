import Foundation
import Security

enum Keychain {
    struct Failure: LocalizedError {
        let status: OSStatus
        var requiresInteraction: Bool {
            status == errSecInteractionNotAllowed || status == errSecAuthFailed || status == errSecUserCanceled
        }
        var errorDescription: String? {
            if requiresInteraction {
                return "Сохранённый ключ недоступен. Восстановите доступ в настройках Wellflow."
            }
            return "Не удалось открыть «Связку ключей» (\(status))."
        }
    }

    private static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dev.wellflow.desktop-widget",
        kSecAttrAccount as String: "Wellflow API key"
    ]

    static func read(allowPrompt: Bool) throws -> String? {
        // File-based Keychain uses a process-wide flag for UI. Restore it after the read.
        var previousInteraction: DarwinBoolean = true
        if !allowPrompt {
            let current = SecKeychainGetUserInteractionAllowed(&previousInteraction)
            guard current == errSecSuccess else { throw Failure(status: current) }
            let status = SecKeychainSetUserInteractionAllowed(false)
            guard status == errSecSuccess else { throw Failure(status: status) }
        }
        defer { if !allowPrompt { SecKeychainSetUserInteractionAllowed(previousInteraction.boolValue) } }
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else {
            throw Failure(status: status == errSecSuccess ? errSecDecode : status)
        }
        return key
    }

    static func save(_ key: String) throws {
        let data = Data(key.utf8)
        let update = [kSecValueData as String: data]
        var status = SecItemUpdate(item as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var newItem = item
            newItem[kSecValueData as String] = data
            newItem[kSecAttrLabel as String] = "Wellflow"
            status = SecItemAdd(newItem as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    static func remove() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
