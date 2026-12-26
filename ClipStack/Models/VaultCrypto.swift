import CryptoKit
import Foundation
import LocalAuthentication
import Security

enum VaultError: LocalizedError {
    case authenticationFailed(String)
    case encryptionFailed
    case decryptionFailed

    var errorDescription: String? {
        switch self {
        case .authenticationFailed(let msg):
            return L10n.text("身份验证未通过：\(msg)", en: "Authentication failed: \(msg)")
        case .encryptionFailed:
            return L10n.text("加密失败。", en: "Encryption failed.")
        case .decryptionFailed:
            return L10n.text("解密失败，密钥不匹配或数据已损坏。", en: "Decryption failed.")
        }
    }
}

/// Zero-dependency AES-256-GCM vault encryption paired with macOS LocalAuthentication (Touch ID / password).
final class VaultCrypto {
    static let shared = VaultCrypto()

    private let overrideKey: SymmetricKey?
    private let keychainService = "com.local.ClipStack.vault"
    private let keychainAccount = "master-key-v1"
    private var cachedKey: SymmetricKey?

    init(key: SymmetricKey? = nil) {
        self.overrideKey = key
    }

    func encrypt(_ plaintext: String) throws -> Data {
        guard let raw = plaintext.data(using: .utf8) else { throw VaultError.encryptionFailed }
        let key = try resolveMasterKey()
        guard let sealed = try? AES.GCM.seal(raw, using: key),
              let combined = sealed.combined else {
            throw VaultError.encryptionFailed
        }
        return combined
    }

    func decrypt(_ combined: Data) throws -> String {
        let key = try resolveMasterKey()
        guard let box = try? AES.GCM.SealedBox(combined: combined),
              let raw = try? AES.GCM.open(box, using: key),
              let text = String(data: raw, encoding: .utf8) else {
            throw VaultError.decryptionFailed
        }
        return text
    }

    static func authenticate(reason: String) async -> Result<Void, VaultError> {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return .failure(.authenticationFailed(error?.localizedDescription ?? "Unavailable"))
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return ok ? .success(()) : .failure(.authenticationFailed("Cancelled"))
        } catch {
            return .failure(.authenticationFailed(error.localizedDescription))
        }
    }

    private func resolveMasterKey() throws -> SymmetricKey {
        if let overrideKey { return overrideKey }
        if let cachedKey { return cachedKey }

        switch readKeychainKey() {
        case .found(let existing):
            cachedKey = existing
            return existing
        case .notFound:
            break
        case .error:
            // Do not overwrite an existing Keychain master key on transient/denied Keychain errors.
            if let fileKey = readFallbackKeyFile() {
                cachedKey = fileKey
                return fileKey
            }
            throw VaultError.decryptionFailed
        }

        if let fileKey = readFallbackKeyFile() {
            cachedKey = fileKey
            return fileKey
        }

        let newKey = SymmetricKey(size: .bits256)
        if !saveKeychainKey(newKey) {
            try saveFallbackKeyFile(newKey)
        }
        cachedKey = newKey
        return newKey
    }

    private enum KeychainReadResult {
        case found(SymmetricKey)
        case notFound
        case error(OSStatus)
    }

    private func readKeychainKey() -> KeychainReadResult {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data, data.count == 32 {
            return .found(SymmetricKey(data: data))
        }
        if status == errSecItemNotFound {
            return .notFound
        }
        return .error(status)
    }

    private func saveKeychainKey(_ key: SymmetricKey) -> Bool {
        let data = key.withUnsafeBytes { Data($0) }
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(deleteQuery as CFDictionary)
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    private var fallbackKeyURL: URL {
        ClipboardStorage.shared.baseDirectory.appendingPathComponent(".vault.key")
    }

    private func readFallbackKeyFile() -> SymmetricKey? {
        guard let data = try? Data(contentsOf: fallbackKeyURL), data.count == 32 else { return nil }
        return SymmetricKey(data: data)
    }

    private func saveFallbackKeyFile(_ key: SymmetricKey) throws {
        let data = key.withUnsafeBytes { Data($0) }
        try data.write(to: fallbackKeyURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fallbackKeyURL.path)
    }
}
