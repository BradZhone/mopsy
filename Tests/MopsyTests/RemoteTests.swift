import Foundation
import Testing
@testable import MopsyCore
@testable import MopsyKit

@Suite struct RemoteTests {
    @Test func targetsCantSmuggleSSHOptionsOrShell() {
        #expect(RemoteHost.isValidTarget("gpu-box") && RemoteHost.isValidTarget("me@10.0.0.8") && RemoteHost.isValidTarget("me@[::1]"))
        for bad in ["-oProxyCommand=touch /tmp/x", "a b", "a;b", "$(id)", "a`id`", "a|b", "", "a\nb"] {
            #expect(!RemoteHost.isValidTarget(bad), "\(bad)")
        }
        #expect(RemoteHost.isValidName("gpu-box_2") && !RemoteHost.isValidName("-x") && !RemoteHost.isValidName("a/b"))
    }

    @Test func storeReplacesByName() {
        let store = RemoteHostStore(url: nil)
        store.save(RemoteHost(name: "a", target: "a"))
        store.save(RemoteHost(name: "a", target: "me@a"))
        #expect(store.all == [RemoteHost(name: "a", target: "me@a")])
        #expect(store.remove("a") && !store.remove("a"))
    }

    #if !os(Windows)
    /// A stand-in for ssh: a script that speaks the serve protocol (hello, then echoes each request's id back).
    private func fakeSSH(_ body: String) throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mopsy-fake-ssh-\(UUID().uuidString)")
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
        chmod(url.path, 0o755)
        return url.path
    }

    @Test func talksToTheRemoteSideLineByLine() throws {
        let ssh = try fakeSSH(#"""
        echo '{"mopsy":"9.9","protocol":1,"platform":"linux"}'
        while read line; do
          id=$(echo "$line" | sed -E 's/.*"id":([0-9]+).*/\1/')
          echo '{"note":"noise first"}'
          echo "{\"id\":$id,\"status\":200,\"body\":{\"scanning\":false,\"version\":\"9.9\"}}"
        done
        """#)
        defer { try? FileManager.default.removeItem(atPath: ssh) }
        let s = try RemoteSession(RemoteHost(name: "t", target: "t"), ssh: ssh)
        #expect(s.hello["platform"] as? String == "linux")
        #expect(try s.state()["version"] as? String == "9.9")
        let (status, _) = try s.call("/api/state")
        #expect(status == 200)
        s.close()
    }

    @Test func saysWhenMopsyIsMissingOrTooOld() throws {
        let missing = try fakeSSH("exit 127")
        defer { try? FileManager.default.removeItem(atPath: missing) }
        #expect {
            try RemoteSession(RemoteHost(name: "t", target: "t"), ssh: missing)
        } throws: { ($0 as? RemoteSession.Failure).map { if case .notInstalled = $0 { return true }; return false } ?? false }

        let old = try fakeSSH(#"echo '{"mopsy":"0.1","protocol":0}'"#)
        defer { try? FileManager.default.removeItem(atPath: old) }
        #expect {
            try RemoteSession(RemoteHost(name: "t", target: "t"), ssh: old)
        } throws: { ($0 as? RemoteSession.Failure).map { if case .protocolMismatch = $0 { return true }; return false } ?? false }
    }
    #endif
}
