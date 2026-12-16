#if canImport(IOKit)
import IOKit
#endif
#if os(Windows)
import WinSDK
#endif
import Foundation
import MopsyCore

/// The assistant's API key, kept by Mopsy itself in `assistant-key` in the support folder, on every system.
///
/// It is sealed with AES-256-GCM under a key derived (HKDF-SHA256) from this machine's id and a random salt, so the file
/// is useless on another computer: a copied file, a backup or a synced folder can't be decrypted elsewhere. Nothing
/// asks for a password, and an update of the ad-hoc signed app changes nothing. It does not protect the key from a
/// program running as the same user on this machine: that one can derive the same key. A file that is damaged, from
/// another machine or from a later format reads as "no key".
///
/// File layout: "MPSK", a version byte (1), a 16-byte salt, then the sealed box (12-byte nonce, ciphertext, 16-byte
/// tag). The first 21 bytes are authenticated too, so the salt and version can't be swapped without notice. The format
/// is the same on every system (`Cipher` has the primitives).
public struct KeyStore {
    /// Where the encrypted key lives.
    public let file: URL
    /// Older versions on Linux kept the key in plaintext here (`~/.config/mopsy/assistant-key`): it is read once,
    /// saved encrypted, then removed.
    let legacyFile: URL?
    /// Older versions on Windows kept it in plaintext at `file` itself: such a file is re-saved encrypted.
    let adoptsPlaintext: Bool
    /// What the encryption key is derived from: the machine id, or the fallback secret.
    let machineSecret: () -> Data?
    /// Where the salt and nonce come from; fixed in the cross-check test.
    var random: (Int) -> Data? = Cipher.random

    public init(file: URL, legacyFile: URL? = nil, adoptsPlaintext: Bool = false, machineSecret: @escaping () -> Data?) {
        self.file = file
        self.legacyFile = legacyFile
        self.adoptsPlaintext = adoptsPlaintext
        self.machineSecret = machineSecret
    }

    static let magic = Data("MPSK".utf8)
    static let version: UInt8 = 1
    static let saltSize = 16
    static let headerSize = 4 + 1 + 16
    static let info = Data("mopsy assistant key v1".utf8)

    // MARK: The app's and the CLI's key

    /// The store in the support folder (`MOPSY_HOME` moves it), keyed to this machine.
    public static var standard: KeyStore {
        let dir = Paths.supportDir
        #if os(Linux)
        // With MOPSY_HOME set (trying things out, tests) the real ~/.config is left alone.
        let legacy: URL? = Paths.isOverridden ? nil : legacyLinuxFile(environment: ProcessInfo.processInfo.environment)
        #else
        let legacy: URL? = nil
        #endif
        #if os(Windows)
        let adopts = true
        #else
        let adopts = false
        #endif
        return KeyStore(file: dir.appendingPathComponent("assistant-key"), legacyFile: legacy, adoptsPlaintext: adopts,
                        machineSecret: { MachineID.secret(fallbackIn: dir) })
    }

    /// `MOPSY_LLM_KEY` in the environment wins, as it always has.
    public static var apiKey: String? { key(environment: ProcessInfo.processInfo.environment, store: standard) }
    /// Whether a key is set. Cheap, never throws and never prompts.
    public static var hasKey: Bool { key(environment: ProcessInfo.processInfo.environment, store: standard) != nil }
    /// Saves (or with an empty key, deletes) the key.
    @discardableResult
    public static func setAPIKey(_ key: String) -> Bool { standard.save(key) }
    /// The file's path, for messages.
    public static var keyFile: String { standard.file.path }

    static func key(environment: [String: String], store: KeyStore) -> String? {
        if let env = environment["MOPSY_LLM_KEY"], !env.isEmpty { return env }
        return store.load()
    }

    /// `$XDG_CONFIG_HOME/mopsy/assistant-key`, by default `~/.config/mopsy/assistant-key`.
    static func legacyLinuxFile(environment: [String: String]) -> URL {
        let config = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory() + "/.config"
        return URL(fileURLWithPath: config).appendingPathComponent("mopsy/assistant-key")
    }

    // MARK: Reading and writing

    /// The saved key, or nil when there is none or the file can't be read here.
    public func load() -> String? {
        let fm = FileManager.default
        guard let data = fm.contents(atPath: file.path) else { return migrateLegacy() }
        if data.starts(with: Self.magic) { return unseal(data) }
        // Not our format: an old Windows plaintext file, or something else, which reads as no key.
        guard adoptsPlaintext, let key = Self.plaintextKey(data) else { return nil }
        _ = save(key)
        return key
    }

    /// Saves the key encrypted, replacing the file atomically; an empty key deletes it. Once the encrypted file is
    /// written, or the key deleted, the old Linux plaintext file goes too, so it can't come back on the next read.
    @discardableResult
    public func save(_ key: String) -> Bool {
        let fm = FileManager.default
        defer { if let legacyFile, fm.fileExists(atPath: file.path) || key.isEmpty { try? fm.removeItem(at: legacyFile) } }
        guard !key.isEmpty else {
            try? fm.removeItem(at: file)
            return !fm.fileExists(atPath: file.path)
        }
        guard let sealed = seal(key) else { return false }
        do {
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try sealed.writeAtomicallyOwnerOnly(to: file)
            return true
        } catch { return false }
    }

    func seal(_ key: String) -> Data? {
        guard let secret = machineSecret(), !secret.isEmpty,
              let salt = random(Self.saltSize), salt.count == Self.saltSize,
              let nonce = random(Cipher.nonceSize), nonce.count == Cipher.nonceSize,
              let derived = Self.derive(secret, salt: salt) else { return nil }
        let header = Self.magic + [Self.version] + salt
        guard let sealed = Cipher.seal(Data(key.utf8), key: derived, nonce: nonce, aad: header) else { return nil }
        return header + sealed
    }

    func unseal(_ data: Data) -> String? {
        let data = Data(data)  // indices from 0
        guard data.count > Self.headerSize + Cipher.nonceSize + Cipher.tagSize, data.starts(with: Self.magic),
              data[4] == Self.version, let secret = machineSecret(), !secret.isEmpty else { return nil }
        let header = Data(data.prefix(Self.headerSize))
        let salt = Data(header.suffix(Self.saltSize))
        guard let derived = Self.derive(secret, salt: salt),
              let plain = Cipher.open(Data(data.dropFirst(Self.headerSize)), key: derived, aad: header),
              let key = String(data: plain, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }

    /// The 256-bit AES key for this salt.
    static func derive(_ secret: Data, salt: Data) -> Data? {
        Cipher.hkdf(secret, salt: salt, info: info, count: 32)
    }

    /// A key saved in plaintext by an older Mopsy: one line of printable text.
    static func plaintextKey(_ data: Data) -> String? {
        guard data.count <= 4096, let text = String(data: data, encoding: .utf8) else { return nil }
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { return nil }
        return key
    }

    /// Linux: no encrypted file yet, but the old plaintext one is there. Saves it encrypted and removes the old one
    /// (`save` does, once the new file is written); if saving fails the old file stays and the key is still used.
    func migrateLegacy() -> String? {
        guard let legacyFile, let data = FileManager.default.contents(atPath: legacyFile.path),
              let key = Self.plaintextKey(data) else { return nil }
        _ = save(key)
        return key
    }
}

/// The machine's own id, which the key file is bound to.
public enum MachineID {
    /// Read once per process: it doesn't change while Mopsy runs.
    static let system: String? = read()

    /// The machine id as key material; if none can be read, a random 32-byte secret kept owner-only in
    /// `machine-secret` in the support folder, created on first use. That fallback still keeps the key out of logs
    /// and settings, but it does not bind the key to the machine: a backup with both files can open it elsewhere.
    static func secret(fallbackIn dir: URL) -> Data? {
        if let id = system { return Data(id.utf8) }
        return fallbackSecret(in: dir)
    }

    static func fallbackSecret(in dir: URL) -> Data? {
        let url = dir.appendingPathComponent("machine-secret")
        if let data = FileManager.default.contents(atPath: url.path), data.count == 32 { return data }
        guard let fresh = Cipher.random(32), fresh.count == 32 else { return nil }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try fresh.writeAtomicallyOwnerOnly(to: url)
        } catch { return nil }
        // Read back: if another Mopsy process created it at the same moment, both use whichever won.
        return FileManager.default.contents(atPath: url.path).flatMap { $0.count == 32 ? $0 : nil }
    }

    /// macOS: IOPlatformUUID. Linux: /etc/machine-id, else /var/lib/dbus/machine-id. Windows: MachineGuid under
    /// HKLM\SOFTWARE\Microsoft\Cryptography (readable without admin rights).
    static func read() -> String? {
        #if canImport(IOKit)
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        return clean(value as? String)
        #elseif os(Linux)
        for path in ["/etc/machine-id", "/var/lib/dbus/machine-id"] {
            if let id = clean(try? String(contentsOfFile: path, encoding: .utf8)) { return id }
        }
        return nil
        #elseif os(Windows)
        return clean(windowsMachineGuid())
        #else
        return nil
        #endif
    }

    static func clean(_ id: String?) -> String? {
        guard let id = id?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty,
              id.contains(where: { $0 != "0" && $0 != "-" }) else { return nil }
        return id
    }

    #if os(Windows)
    private static func windowsMachineGuid() -> String? {
        // HKEY_LOCAL_MACHINE is a cast macro in the headers, which Swift doesn't import.
        guard let hklm = HKEY(bitPattern: Int(Int32(bitPattern: 0x8000_0002))) else { return nil }
        var buffer = [WCHAR](repeating: 0, count: 128)
        var bytes = DWORD(buffer.count * MemoryLayout<WCHAR>.size)
        let status = "SOFTWARE\\Microsoft\\Cryptography".withCString(encodedAs: UTF16.self) { key in
            "MachineGuid".withCString(encodedAs: UTF16.self) { name in
                RegGetValueW(hklm, key, name, DWORD(RRF_RT_REG_SZ), nil, &buffer, &bytes)
            }
        }
        guard status == LSTATUS(ERROR_SUCCESS) else { return nil }
        return String(decodingCString: buffer, as: UTF16.self)
    }
    #endif
}
