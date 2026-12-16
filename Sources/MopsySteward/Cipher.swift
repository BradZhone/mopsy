#if canImport(CryptoKit)
import CryptoKit
#elseif os(Linux)
import Crypto
#elseif os(Windows)
import CMopsyWin
#endif
import Foundation

/// The few primitives `KeyStore` needs, from the platform: CryptoKit on Apple platforms, swift-crypto (the same API)
/// on Linux, and Windows CNG (bcrypt) through CMopsyWin on Windows, where swift-crypto's C++ BoringSSL doesn't build
/// with the runner's MSVC STL. All three give the same bytes: HKDF-SHA256 (RFC 5869) and AES-256-GCM with a 12-byte
/// nonce and a 16-byte tag, sealed as nonce + ciphertext + tag (CryptoKit's `combined`). The cross-check test in
/// KeyStoreTests pins them to one known file.
enum Cipher {
    static let nonceSize = 12
    static let tagSize = 16

    /// `count` bytes from the system's secure random generator.
    static func random(_ count: Int) -> Data? {
        #if os(Windows)
        var bytes = [UInt8](repeating: 0, count: count)
        guard mopsy_random(&bytes, UInt32(count)) == 1 else { return nil }
        return Data(bytes)
        #else
        return SymmetricKey(size: SymmetricKeySize(bitCount: count * 8)).withUnsafeBytes { Data($0) }
        #endif
    }

    /// HKDF-SHA256: `secret` as the input key material, then `count` bytes out.
    static func hkdf(_ secret: Data, salt: Data, info: Data, count: Int) -> Data? {
        #if os(Windows)
        let ikm = [UInt8](secret), s = [UInt8](salt), i = [UInt8](info)
        var out = [UInt8](repeating: 0, count: count)
        guard mopsy_hkdf_sha256(ikm, UInt32(ikm.count), s, UInt32(s.count), i, UInt32(i.count), &out, UInt32(count)) == 1 else { return nil }
        return Data(out)
        #else
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), salt: salt, info: info, outputByteCount: count)
            .withUnsafeBytes { Data($0) }
        #endif
    }

    /// AES-256-GCM: nonce + ciphertext + tag. `key` is 32 bytes, `nonce` 12.
    static func seal(_ plain: Data, key: Data, nonce: Data, aad: Data) -> Data? {
        guard key.count == 32, nonce.count == nonceSize else { return nil }
        #if os(Windows)
        let k = [UInt8](key), n = [UInt8](nonce), a = [UInt8](aad), p = [UInt8](plain)
        var cipher = [UInt8](repeating: 0, count: p.count), tag = [UInt8](repeating: 0, count: tagSize)
        guard mopsy_aes_gcm_seal(k, n, a, UInt32(a.count), p, UInt32(p.count), &cipher, &tag) == 1 else { return nil }
        return Data(n) + cipher + tag
        #else
        guard let n = try? AES.GCM.Nonce(data: nonce),
              let box = try? AES.GCM.seal(plain, using: SymmetricKey(data: key), nonce: n, authenticating: aad) else { return nil }
        return box.combined
        #endif
    }

    /// Opens nonce + ciphertext + tag; nil if anything was changed or the key is wrong.
    static func open(_ sealed: Data, key: Data, aad: Data) -> Data? {
        guard key.count == 32, sealed.count >= nonceSize + tagSize else { return nil }
        #if os(Windows)
        let bytes = [UInt8](sealed), k = [UInt8](key), a = [UInt8](aad)
        let n = Array(bytes[0..<nonceSize]), c = Array(bytes[nonceSize..<(bytes.count - tagSize)]), t = Array(bytes.suffix(tagSize))
        var plain = [UInt8](repeating: 0, count: c.count)
        guard mopsy_aes_gcm_open(k, n, a, UInt32(a.count), c, UInt32(c.count), t, &plain) == 1 else { return nil }
        return Data(plain)
        #else
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: aad) else { return nil }
        return plain
        #endif
    }
}
