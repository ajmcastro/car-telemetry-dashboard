import Foundation
import PositionLink
import Security

/// The pairing code lives in the system's protected store, not in a file.
enum Keychain {
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "canopy-link", kSecAttrAccount: "code"]
    }

    static func load() -> PairingCode? {
        var out: CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return PairingCode(String(decoding: d, as: UTF8.self))
    }

    static func save(_ code: PairingCode) {
        SecItemDelete(query as CFDictionary)
        let item: [CFString: Any] = [kSecValueData: Data(code.text.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(query.merging(item) { $1 } as CFDictionary, nil)
    }

    static func code() -> PairingCode {
        if let c = load() { return c }
        let c = PairingCode.random()
        save(c)
        return c
    }
}
