import Foundation
import PanelSections

/// `--self-test DIR`, for CI with `--demo`: goes through what a user would do, through the same model methods the
/// buttons call, printing `STEP <name>` after each and waiting for `DIR/ack-<name>` (the workflow takes a screenshot
/// and samples the process meanwhile). The last step takes the focus away; the window must then close itself.
@MainActor enum SelfTest {
    private static var started = false

    static func start(_ dir: String, model: PanelModel) {
        guard !started else { return }
        started = true
        Task { @MainActor in await run(dir, model) }
    }

    private static func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    /// Waits up to `timeout` seconds for `ok`.
    private static func until(_ timeout: Double = 30, _ ok: () -> Bool) async -> Bool {
        for _ in 0..<Int(timeout * 10) {
            if ok() { return true }
            await sleep(0.1)
        }
        return ok()
    }

    /// `idle`: sit still that long instead of polling for the ack, so the workflow measures an idle window.
    private static func step(_ name: String, _ dir: String, idle: Double? = nil) async {
        Log.line("STEP \(name) epoch_ms=\(Int(Date().timeIntervalSince1970 * 1000))")
        if let idle { await sleep(idle); return }
        let ack = dir + "/ack-" + name
        _ = await until(120) { FileManager.default.fileExists(atPath: ack) }
    }

    private static func fail(_ why: String) -> Never {
        Log.line("SELFTEST FAILED: \(why)")
        exit(1)
    }

    private static func run(_ dir: String, _ model: PanelModel) async {
        guard await until(30, { !model.sections.isEmpty && model.header != nil && Popup.painted }) else { fail("no sections") }
        _ = await until(20) { model.servers.contains { $0.status == "ok" } && model.servers.allSatisfy { $0.status != "connecting" } }
        await sleep(0.5)
        await step("shown", dir)

        // A server opened in place, with its requests and leftovers.
        if let s = model.servers.first(where: { $0.status == "ok" && $0.leftovers > 0 }) {
            model.toggle(server: s.name)
            guard await until(30, { !model.details.isEmpty }) else { fail("server \(s.name) showed nothing") }
            // The window redraws on the next frame.
            await sleep(0.8)
            await step("server", dir)
            model.toggle(server: s.name)
        }

        // Ending a leftover asks first; confirming ends it through the broker (the demo only pretends).
        guard let leftovers = model.sections.first(where: { $0.id == "leftovers" }), let row = leftovers.rows.first,
              let end = row.actions.first(where: { $0.id == "end" }) else { fail("no leftover to end") }
        model.tap(end, on: row)
        guard model.asking == .action(row: row, action: end) else { fail("ending a leftover didn't ask first") }
        await sleep(0.3)
        await step("confirming", dir)
        model.confirm()
        guard await until(30, { model.busy.isEmpty && model.message != nil }) else { fail("the action never finished") }
        if let r = model.requests.first {
            model.answer(r, approve: true)
            guard await until(30, { model.busy.isEmpty && !model.requests.contains { $0.id == r.id } }) else { fail("approving didn't answer the request") }
        }
        await sleep(0.5)
        await step("acted", dir)

        await step("idle", dir, idle: 15)

        Log.line("FOCUS_LOSS taking the focus away")
        Popup.loseFocus()
        await sleep(5)
        fail("the window didn't close when it lost the focus")
    }
}
