import Foundation
import Security

struct GoogleAuthSession: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    let email: String
    let displayName: String?
}

enum KeychainStore {
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "PdfShelf") + ".google",
         kSecAttrAccount as String: key]
    }

    static func read<T: Decodable>(_ key: String) throws -> T? {
        guard PDFStorageManager.demoRoot == nil else { return nil }
        var request = query(key)
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw CocoaError(.fileReadUnknown) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, key: String) throws {
        guard PDFStorageManager.demoRoot == nil else { return }
        let request = query(key)
        let fields: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(value),
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(request as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(request.merging(fields) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw CocoaError(.fileWriteUnknown) }
    }

    static func remove(_ key: String) throws {
        guard PDFStorageManager.demoRoot == nil else { return }
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw CocoaError(.fileWriteUnknown) }
    }
}
