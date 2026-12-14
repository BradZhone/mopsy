import Foundation

/// Runs a developer tool's CLI (colima, brew, limactl…) and returns its exit status and standard output.
/// Gives up after `timeout` seconds and terminates the tool, so a hung CLI never stalls a scan. Nil if it could not run.
public func runCommand(_ path: String, _ args: [String], timeout: TimeInterval = 4) -> (status: Int32, out: String)? {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    #if !os(Windows)
    // Tools started from a GUI app don't get the user's shell PATH; Homebrew tools call each other through it.
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = (toolDirectories + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
    p.environment = env
    #endif
    do { try p.run() } catch { return nil }
    var data = Data()
    let reader = DispatchQueue(label: "mopsy.command.read")
    let done = DispatchSemaphore(value: 0)
    reader.async {
        data = out.fileHandleForReading.readDataToEndOfFile()
        done.signal()
    }
    if done.wait(timeout: .now() + timeout) == .timedOut {
        p.terminate()
        _ = done.wait(timeout: .now() + 1)
        return nil
    }
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// Where developer CLIs live on a Mac, before the inherited PATH. Windows has only the PATH.
public let toolDirectories: [String] = {
    #if os(Windows)
    return []
    #else
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return ["/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin", home + "/.orbstack/bin", home + "/.rd/bin",
            "/Applications/UTM.app/Contents/MacOS", "/usr/local/bin", "/usr/bin"]
    #endif
}()

/// The full path of a CLI, or nil when it isn't installed.
public func which(_ name: String) -> String? {
    #if os(Windows)
    // The variable is usually spelled "Path" there, and programs need an extension: npm is npm.cmd.
    let env = ProcessInfo.processInfo.environment
    let path = env.first { $0.key.uppercased() == "PATH" }?.value ?? ""
    for d in path.split(separator: ";") where !d.isEmpty {
        for ext in [".exe", ".cmd", ".bat", ".com"] {
            let candidate = String(d) + "\\" + name + ext
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate, isDirectory: &isDir), !isDir.boolValue { return candidate }
        }
    }
    return nil
    #else
    let dirs = toolDirectories + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
    for d in dirs {
        let candidate = d + "/" + name
        if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
    }
    return nil
    #endif
}
