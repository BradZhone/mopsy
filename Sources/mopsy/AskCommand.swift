import Foundation
import MopsySteward
import SweepCore

/// `mopsy ask "why is my Mac slow?"`: one question to the built-in assistant, with the user's own model.
enum AskCommand {
    static func run(_ args: [String]) -> Int32? {
        guard args.first == "ask" else { return nil }
        let question = args.dropFirst().filter { !$0.hasPrefix("--") }.joined(separator: " ")
        guard !question.isEmpty else { print(tr("用法：mopsy ask \"问题\"", "Usage: mopsy ask \"question\"")); return 2 }
        do {
            let answer = try Steward().ask(question)
            if args.contains("--steps") { for s in answer.steps { print("  · " + s) } }
            print(answer.text)
            return 0
        } catch {
            fputs("\(error)\n", stderr)
            return 1
        }
    }
}
