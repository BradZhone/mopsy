import Foundation
import PanelState
import SwiftCrossUI

#if os(Linux)
    import Glibc
    import GtkBackend
#elseif os(Windows)
    import WinSDK
    import WinUIBackend
#elseif os(macOS)
    import AppKitBackend
#endif

@MainActor enum Shared {
    static let model = PanelModel()
}

/// The panel window. On Windows and Linux the window is restyled into a popup (`Popup.attach`) as soon as it exists,
/// and opened from the tray icon; on macOS (local type-checking only) it stays an ordinary window.
@main
struct NativePanelApp: App {
    @State var model = Shared.model

    init() {
        SelfTest.log("MAIN since_process_start_ms=\(SelfTest.sinceProcessStartMs())")
    }

    var body: some Scene {
        WindowGroup("Mopsy") {
            PanelRoot(model: model)
                .inspectWindow { window in Popup.attach(window) }
                .onAppear { Shared.model.refresh() }
        }
        .defaultSize(width: 400, height: 600)
        .windowResizability(.contentSize)
    }
}

/// `MOPSY_SPIKE_DIR=<dir>`: a scripted run for CI. Prints `STEP <name>` lines and waits for `<dir>/ack-<name>`
/// before going on, so the workflow can take a screenshot and measure the process at each step.
@MainActor enum SelfTest {
    static let dir = ProcessInfo.processInfo.environment["MOPSY_SPIKE_DIR"]
    static var started = false

    nonisolated static func log(_ s: String) {
        print("[spike] " + s)
        fflush(stdout)
    }

    /// Milliseconds since the OS created this process, so the number includes loading the binary and its libraries.
    nonisolated static func sinceProcessStartMs() -> Int {
        #if os(Linux)
            guard let stat = try? String(contentsOfFile: "/proc/self/stat", encoding: .utf8),
                  let up = try? String(contentsOfFile: "/proc/uptime", encoding: .utf8),
                  let close = stat.lastIndex(of: ")") else { return -1 }
            let fields = stat[stat.index(after: close)...].split(separator: " ")
            // Field 22 overall is starttime; fields here start at field 3.
            guard fields.count > 19, let ticks = Double(fields[19]), let uptime = Double(up.split(separator: " ")[0]) else { return -1 }
            return Int((uptime - ticks / Double(sysconf(Int32(_SC_CLK_TCK)))) * 1000)
        #elseif os(Windows)
            var created = FILETIME(), exited = FILETIME(), kernel = FILETIME(), user = FILETIME(), now = FILETIME()
            GetProcessTimes(GetCurrentProcess(), &created, &exited, &kernel, &user)
            GetSystemTimePreciseAsFileTime(&now)
            func v(_ f: FILETIME) -> Int64 { Int64(f.dwHighDateTime) << 32 | Int64(f.dwLowDateTime) }
            return Int((v(now) - v(created)) / 10_000)
        #else
            return -1
        #endif
    }

    static func start() {
        guard let dir, !started else { return }
        started = true
        Task { @MainActor in await run(dir) }
    }

    /// `idle`: sit still for that long instead of polling for the ack, so the workflow can measure idle CPU.
    static func checkpoint(_ name: String, _ dir: String, idle: Double? = nil) async {
        log("STEP \(name) epoch_ms=\(Int(Date().timeIntervalSince1970 * 1000)) visible=\(Popup.isVisible)")
        if let idle { await sleep(idle); return }
        let ack = dir + "/ack-" + name
        for _ in 0..<1200 where !FileManager.default.fileExists(atPath: ack) { await sleep(0.1) }
    }

    static func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    static func run(_ dir: String) async {
        Popup.selfChecks()
        let model = Shared.model
        while model.snap.groups.isEmpty { model.refresh(); await sleep(0.2) }
        await Popup.openFromTray()
        for _ in 0..<100 where !Popup.painted { await sleep(0.05) }
        await sleep(0.5)
        await checkpoint("shown", dir)

        // Click the buttons' code paths: approve the agent's request, then End a leftover (two clicks: confirm).
        if let r = model.snap.pending.first { model.answer(r, approve: true) }
        await sleep(0.5)
        if let row = model.snap.groups.first(where: { $0.id == "leftovers" })?.rows.first, let a = row.actions.first {
            model.act(row, a)
            await sleep(0.3)
            await checkpoint("confirming", dir)
            model.act(row, a)
        }
        await sleep(1)
        await checkpoint("acted", dir)

        // Idle with the window shown (the workflow samples memory and CPU across this step).
        await checkpoint("idle-shown", dir, idle: 15)

        Popup.clickElsewhere()
        await sleep(1.5)
        log("FOCUS_LOSS hidden=\(!Popup.isVisible)")
        await checkpoint("hidden", dir, idle: 15)

        await Popup.openFromTray()
        await sleep(1)
        await checkpoint("reopened", dir)
        log("DONE")
        exit(0)
    }
}
