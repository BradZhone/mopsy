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
}
