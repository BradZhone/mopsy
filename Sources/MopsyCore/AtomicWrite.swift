#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

extension Data {
    /// Writes through a temporary file and a rename, so readers never see half a file. On Windows the rename fails
    /// with "access denied" while another program (an antivirus scanner, the search indexer) briefly has the file
    /// open, so it is retried a few times there.
    public func writeAtomically(to url: URL) throws {
        #if os(Windows)
        var attempt = 0
        while true {
            do { try write(to: url, options: .atomic); return } catch {
                attempt += 1
                if attempt >= 6 { throw error }
                Thread.sleep(forTimeInterval: 0.05 * Double(attempt))
            }
        }
        #else
        try write(to: url, options: .atomic)
        #endif
    }

    /// Like `writeAtomically`, for secrets: on macOS and Linux the temporary file is created owner-only (0600) before
    /// any byte is written, so the data is never readable by others, not even for a moment. On Windows the file gets
    /// the folder's permissions (%APPDATA% is the user's own).
    public func writeAtomicallyOwnerOnly(to url: URL) throws {
        #if os(Windows)
        try writeAtomically(to: url)
        #else
        try writeOwnerOnly(self, to: url)
        #endif
    }
}

#if !os(Windows)
/// Outside the extension, where `write` would mean `Data.write(to:)`.
private func writeOwnerOnly(_ data: Data, to url: URL) throws {
    let temp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
    let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: url.path]) }
    var ok = true
    data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
        var offset = 0
        while ok, offset < buffer.count {
            let n = write(fd, buffer.baseAddress! + offset, buffer.count - offset)
            if n > 0 { offset += n } else if n < 0, errno == EINTR { continue } else { ok = false }
        }
    }
    ok = fsync(fd) == 0 && ok
    close(fd)
    guard ok, rename(temp.path, url.path) == 0 else {
        unlink(temp.path)
        throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
    }
}
#endif
