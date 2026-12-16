import Foundation
import Testing
@testable import MopsySteward
@testable import MopsyCore

/// Each test gets a folder of its own and a made-up machine id, so nothing touches the real support folder or depends
/// on this machine (and tests can run in parallel).
private func scratch() -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mopsy-keystore-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func store(_ dir: URL, machine: String = "machine-a", legacy: URL? = nil, adopts: Bool = false) -> KeyStore {
    KeyStore(file: dir.appendingPathComponent("assistant-key"), legacyFile: legacy, adoptsPlaintext: adopts,
             machineSecret: { Data(machine.utf8) })
}

@Suite struct KeyStoreTests {
    @Test func savesEncryptedAndReadsItBack() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = store(dir)
        #expect(s.load() == nil)
        #expect(s.save("sk-test-1234567890"))
        #expect(s.load() == "sk-test-1234567890")
        let data = try Data(contentsOf: s.file)
        #expect(data.starts(with: Data("MPSK".utf8)) && data[4] == 1)
        #expect(data.range(of: Data("sk-test".utf8)) == nil)
        // A fresh salt and nonce every time: the same key never gives the same file.
        #expect(s.save("sk-test-1234567890"))
        #expect(try Data(contentsOf: s.file) != data)
        // Replacing it.
        #expect(s.save("sk-other"))
        #expect(s.load() == "sk-other")
        // Nothing left behind by the atomic write.
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["assistant-key"])
    }

    @Test func anotherMachineCantOpenIt() {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(store(dir, machine: "machine-a").save("sk-secret"))
        #expect(store(dir, machine: "machine-b").load() == nil)
        #expect(store(dir, machine: "machine-a").load() == "sk-secret")
        // No machine secret at all: nothing is saved, nothing is read.
        let blind = KeyStore(file: dir.appendingPathComponent("assistant-key"), machineSecret: { nil })
        #expect(blind.load() == nil)
        #expect(!blind.save("sk-new"))
    }

    @Test func damagedTruncatedOrNewerFilesReadAsNoKey() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = store(dir)
        #expect(s.save("sk-secret"))
        let good = try Data(contentsOf: s.file)
        var flipped = good; flipped[good.count - 1] ^= 0x01          // the tag
        var salted = good; salted[8] ^= 0x01                          // the salt (authenticated)
        var newer = good; newer[4] = 2                                // a later format
        var body = good; body[KeyStore.headerSize + 13] ^= 0x01       // the ciphertext
        let broken: [Data] = [Data(), Data("MPSK".utf8), good.prefix(30), good.prefix(good.count - 1),
                              flipped, salted, newer, body, Data(repeating: 0xFF, count: 80)]
        for data in broken {
            try data.write(to: s.file)
            #expect(s.load() == nil)
            #expect(KeyStore.key(environment: [:], store: s) == nil)
        }
        // Not this format and not adopted (macOS, Linux): no key, and the file is left as it was.
        try Data("sk-plain".utf8).write(to: s.file)
        #expect(s.load() == nil)
        #expect(try Data(contentsOf: s.file) == Data("sk-plain".utf8))
    }

    @Test func anEmptyKeyDeletesTheFile() {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = store(dir)
        #expect(s.save("sk-secret"))
        #expect(FileManager.default.fileExists(atPath: s.file.path))
        #expect(s.save(""))
        #expect(!FileManager.default.fileExists(atPath: s.file.path))
        #expect(s.load() == nil)
        #expect(s.save(""))  // nothing to delete is fine too
    }

    #if !os(Windows)
    @Test func theFilesAreOwnerOnly() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = store(dir)
        #expect(s.save("sk-secret"))
        let mode = try FileManager.default.attributesOfItem(atPath: s.file.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
        #expect(s.save("sk-replaced"))
        let again = try FileManager.default.attributesOfItem(atPath: s.file.path)[.posixPermissions] as? NSNumber
        #expect(again?.intValue == 0o600)

        // The fallback secret, when the machine has no readable id: created once, owner-only, then the same.
        let secret = try #require(MachineID.fallbackSecret(in: dir))
        #expect(secret.count == 32)
        #expect(MachineID.fallbackSecret(in: dir) == secret)
        let file = dir.appendingPathComponent("machine-secret")
        let secretMode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        #expect(secretMode?.intValue == 0o600)
    }
    #endif

    @Test func theEnvironmentKeyWins() {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = store(dir)
        #expect(KeyStore.key(environment: ["MOPSY_LLM_KEY": "sk-env"], store: s) == "sk-env")
        #expect(s.save("sk-file"))
        #expect(KeyStore.key(environment: ["MOPSY_LLM_KEY": "sk-env"], store: s) == "sk-env")
        #expect(KeyStore.key(environment: ["MOPSY_LLM_KEY": ""], store: s) == "sk-file")
        #expect(KeyStore.key(environment: [:], store: s) == "sk-file")
    }

    @Test func theOldLinuxPlaintextFileIsMovedOnce() throws {
        let dir = scratch(), config = scratch()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: config) }
        let legacy = config.appendingPathComponent("mopsy/assistant-key")
        try FileManager.default.createDirectory(at: legacy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("sk-old-plaintext\n".utf8).write(to: legacy)
        let s = store(dir, legacy: legacy)
        #expect(s.load() == "sk-old-plaintext")
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        let data = try Data(contentsOf: s.file)
        #expect(data.starts(with: Data("MPSK".utf8)) && data.range(of: Data("sk-old".utf8)) == nil)
        #expect(s.load() == "sk-old-plaintext")

        // When the new file exists, the old one is never read; deleting the key removes a leftover old file too.
        try Data("sk-stale".utf8).write(to: legacy)
        #expect(s.load() == "sk-old-plaintext")
        #expect(s.save(""))
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        #expect(s.load() == nil)

        // If it can't be saved encrypted, the old file stays and the key still works.
        try Data("sk-kept".utf8).write(to: legacy)
        let blind = KeyStore(file: s.file, legacyFile: legacy, machineSecret: { nil })
        #expect(blind.load() == "sk-kept")
        #expect(FileManager.default.fileExists(atPath: legacy.path))
    }

    #if !os(Windows)  // a Linux path; Windows would add a drive letter
    @Test func legacyLinuxPathFollowsXDG() {
        #expect(KeyStore.legacyLinuxFile(environment: ["XDG_CONFIG_HOME": "/x/cfg"]).path == "/x/cfg/mopsy/assistant-key")
        #expect(KeyStore.legacyLinuxFile(environment: ["XDG_CONFIG_HOME": ""]).path == NSHomeDirectory() + "/.config/mopsy/assistant-key")
        #expect(KeyStore.legacyLinuxFile(environment: [:]).path == NSHomeDirectory() + "/.config/mopsy/assistant-key")
    }
    #endif

    @Test func anOldWindowsPlaintextFileIsReSavedEncrypted() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = store(dir, adopts: true)
        try Data("sk-windows-plain".utf8).write(to: s.file)
        #expect(s.load() == "sk-windows-plain")
        let data = try Data(contentsOf: s.file)
        #expect(data.starts(with: Data("MPSK".utf8)) && data.range(of: Data("sk-windows".utf8)) == nil)
        #expect(s.load() == "sk-windows-plain")
        // Binary junk isn't mistaken for a key.
        try Data([0x00, 0x01, 0xFF, 0x10]).write(to: s.file)
        #expect(s.load() == nil)
        // Our own file from another machine stays ours: no key, never "plaintext".
        #expect(s.save("sk-a"))
        #expect(store(dir, machine: "machine-b", adopts: true).load() == nil)
        #expect(s.load() == "sk-a")
    }

    @Test func blankMachineIdsAreIgnored() {
        #expect(MachineID.clean(nil) == nil)
        #expect(MachineID.clean(" \n") == nil)
        #expect(MachineID.clean("00000000-0000-0000-0000-000000000000") == nil)
        #expect(MachineID.clean("4c4c4544-0042-3510\n") == "4c4c4544-0042-3510")
    }

    /// One file, byte for byte, on every system: CryptoKit (Apple), swift-crypto (Linux) and CNG (Windows) must all
    /// write exactly this for a fixed machine secret, salt and nonce, and read it back. Computed with CryptoKit.
    @Test func theFileIsTheSameOnEverySystem() throws {
        let dir = scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let expected = "4d50534b01000102030405060708090a0b0c0d0e0fa0a1a2a3a4a5a6a7a8a9aaab9818be79d69200f3f8fee0175c52"
            + "bea09c4c251d542b932cef8a92d56ec48e314193bb8cd74ca133f8"
        let salt = Data((0..<16).map { UInt8($0) }), nonce = Data((0..<12).map { UInt8(0xA0 + $0) })
        var s = store(dir, machine: "mopsy cross-check machine")
        s.random = { $0 == 16 ? salt : $0 == 12 ? nonce : nil }
        #expect(s.save("sk-cross-check-0123456789"))
        #expect(hex(try Data(contentsOf: s.file)) == expected)

        let reader = store(dir, machine: "mopsy cross-check machine")  // normal random source
        try unhex(expected).write(to: s.file)
        #expect(reader.load() == "sk-cross-check-0123456789")
        #expect(store(dir, machine: "another machine").load() == nil)
    }

    /// RFC 5869 test cases 1 and 3 (the second with no salt and no info), for the HKDF Windows builds out of HMAC.
    @Test func hkdfMatchesTheRFC() throws {
        let a1 = try #require(Cipher.hkdf(Data(repeating: 0x0B, count: 22), salt: Data((0x00...0x0C).map { UInt8($0) }),
                                          info: Data((0xF0...0xF9).map { UInt8($0) }), count: 42))
        #expect(hex(a1) == "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865")
        let a3 = try #require(Cipher.hkdf(Data(repeating: 0x0B, count: 22), salt: Data(), info: Data(), count: 42))
        #expect(hex(a3) == "8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d9d201395faa4b61a96c8")
    }

    @Test func gcmRejectsAnyChange() throws {
        let key = Data(repeating: 7, count: 32), nonce = Data(repeating: 9, count: 12), aad = Data("header".utf8)
        let sealed = try #require(Cipher.seal(Data("secret".utf8), key: key, nonce: nonce, aad: aad))
        #expect(sealed.count == 12 + 6 + 16 && sealed.prefix(12) == nonce)
        #expect(Cipher.open(sealed, key: key, aad: aad) == Data("secret".utf8))
        #expect(Cipher.open(sealed, key: Data(repeating: 8, count: 32), aad: aad) == nil)
        #expect(Cipher.open(sealed, key: key, aad: Data("Header".utf8)) == nil)
        var changed = sealed; changed[14] ^= 1
        #expect(Cipher.open(changed, key: key, aad: aad) == nil)
        #expect(Cipher.random(16)?.count == 16 && Cipher.random(16) != Cipher.random(16))
    }
}

private func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }
private func unhex(_ s: String) -> Data {
    var out = Data(), chars = Array(s)
    for i in stride(from: 0, to: chars.count, by: 2) { out.append(UInt8(String(chars[i...i + 1]), radix: 16)!) }
    return out
}
