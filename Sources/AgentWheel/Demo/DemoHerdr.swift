import Foundation

/// A made-up herdr-core and Herdr app for recording the README's GIF: `AgentWheel --fake-hc ...`
/// answers as `hc` would and `AgentWheel --fake-herdr-app ...` as `herdr-app` would, for a few
/// sample agents. The app is pointed at them with `MOUSEHERDR_HC` and `MOUSEHERDR_HERDR_APP`, so
/// what it shows is real wheel and made-up agents, and no real session ends up in a recording.
///
/// What has happened so far is kept as files in the folder named by `AGENTWHEEL_DEMO`:
/// `answered-<id>` (an answer went in, so the agent is working again), `finished-<id>` (it has
/// finished its turn), `seen-<id>` (it has been looked at in the Herdr app) and `front` (the
/// agent the Herdr app shows). `looked` is touched each time the agents are listed.
enum DemoHerdr {
    static let folderKey = "AGENTWHEEL_DEMO"

    static var folder: URL? {
        ProcessInfo.processInfo.environment[folderKey].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// One sample agent, as it is before anything happens.
    struct Sample {
        let id: String
        let space: String
        let tab: String
        let title: String
        let status: String
        let minutesAgo: Double
        var turn = 3
        /// It has been looked at since its last turn.
        var seen = true
        var parent: String? = nil
    }

    static let samples: [Sample] = [
        Sample(id: "t0", space: "billing-api", tab: "review", title: "Refund approval flow", status: "blocked", minutesAgo: 1),
        Sample(id: "t1", space: "web-app", tab: "tests", title: "Fix the flaky checkout test", status: "working", minutesAgo: 6),
        Sample(id: "t2", space: "docs", tab: "1", title: "Rewrite the install guide", status: "done", minutesAgo: 4, seen: false),
        Sample(id: "t3", space: "search", tab: "bench", title: "Benchmark the new index", status: "working", minutesAgo: 12),
        Sample(id: "t4", space: "billing-api", tab: "migrate", title: "Drop the legacy orders table", status: "working", minutesAgo: 3),
        Sample(id: "t5", space: "infra", tab: "deploy", title: "Roll out the cache change", status: "done", minutesAgo: 35),
        Sample(id: "t6", space: "sandbox", tab: "3", title: "", status: "idle", minutesAgo: 600),
        Sample(id: "t7", space: "notes", tab: "1", title: "", status: "idle", minutesAgo: 900),
        // Two helpers the search agent started with `hc run`: they show as its sub-agents.
        Sample(id: "t8", space: "search", tab: "bench", title: "", status: "working", minutesAgo: 2, parent: "t3"),
        Sample(id: "t9", space: "search", tab: "bench", title: "", status: "working", minutesAgo: 2, parent: "t3"),
    ]

    /// How long after an answer is pressed the agent is working on it.
    static let answerTakes: TimeInterval = 0.5

    static let question = "answer: Should refunds over $500 need a second approver, or keep the single-step flow we have today? (Second approver (Recommended) · Keep single step · Decide per region)"

    static let dialog = """
    ❯ 1. Second approver (Recommended)
         A second person confirms every refund over $500 before it is sent.
      2. Keep single step
         No change. Fastest for customers.
      3. Decide per region
         Each region picks its own rule.
      4. Type something.
    """

    /// One agent as it is now, after whatever has happened to it.
    struct Now {
        var status: String
        var since: Date
        var turn: Int
        var seenTurn: Int?
    }

    static func now(_ s: Sample, in dir: URL, at date: Date = Date()) -> Now {
        func when(_ event: String) -> Date? {
            let path = dir.appendingPathComponent("\(event)-\(s.id)").path
            return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        }
        var n = Now(status: s.status, since: date.addingTimeInterval(-s.minutesAgo * 60), turn: s.turn,
                    seenTurn: s.seen ? s.turn : s.turn - 1)
        // An answer takes effect a moment after it is pressed, so that one look at the agents
        // (a listing, then each agent) never sees it half way: listed as asking, read as not.
        if let at = when("answered"), date >= at.addingTimeInterval(answerTakes) { n.status = "working"; n.since = at }
        if let at = when("finished") {
            n.status = "done"
            n.since = at
            n.turn += 1
        }
        if when("seen") != nil { n.seenTurn = n.turn }
        return n
    }

    /// `hc ls --json`, `hc get <id> --json`, `hc read <id>` and `hc keys <id> <key>`.
    static func hc(_ args: [String]) -> Int32 {
        guard let dir = folder else { return 1 }
        let byID = Dictionary(uniqueKeysWithValues: samples.map { ($0.id, $0) })
        switch args.first {
        case "ls":
            // When the wheel last looked, so that the driver can change things between looks.
            touch(dir.appendingPathComponent("looked"))
            let terminals: [[String: Any]] = samples.map { s in
                let n = now(s, in: dir)
                var t: [String: Any] = ["address": s.id, "agent": "claude-code", "status": n.status,
                                        "where": "\(s.space) / \(s.tab)", "cwd": "~/code/\(s.space)", "turn": n.turn]
                if let p = s.parent { t["parent"] = p }
                return t
            }
            return printJSON(["terminals": terminals])
        case "get":
            guard args.count > 1, let s = byID[args[1]] else { return 1 }
            let n = now(s, in: dir)
            var labels: [String: Any] = ["herdr.tab": "tb-\(s.id)"]
            if let seen = n.seenTurn { labels["herdr.seen"] = String(seen) }
            var status: [String: Any] = ["msg": "", "kind": ""]
            if n.status == "blocked" { status = ["msg": question, "kind": "question"] }
            return printJSON(["title": s.title, "status": status, "labels": labels,
                              "status_ms": n.since.timeIntervalSince1970 * 1000])
        case "read":
            guard args.count > 1, let s = byID[args[1]] else { return 1 }
            print(now(s, in: dir).status == "blocked" ? dialog : "")
            return 0
        case "keys":
            guard args.count > 2, let s = byID[args[1]] else { return 1 }
            let was = now(s, in: dir).status
            if was == "blocked" { touch(dir.appendingPathComponent("answered-\(s.id)")) }
            // herdr-core presses the key once the terminal is quiet; here that is at once.
            Thread.sleep(forTimeInterval: 0.25)
            return printJSON(["status": was])
        default:
            return 1
        }
    }

    /// `herdr-app ls` and `herdr-app do agent.focus {"terminal":"<id>"}`.
    static func app(_ args: [String]) -> Int32 {
        guard let dir = folder else { return 1 }
        let frontFile = dir.appendingPathComponent("front")
        switch args.first {
        case "ls":
            let front = (try? String(contentsOf: frontFile, encoding: .utf8)) ?? "t4"
            return printJSON(["spaces": [["active": true, "tabs": [["active": true, "terminals": [["terminal": front]]]]]]])
        case "do":
            guard args.count > 2, args[1] == "agent.focus",
                  let obj = try? JSONSerialization.jsonObject(with: Data(args[2].utf8)) as? [String: Any],
                  let id = obj["terminal"] as? String, samples.contains(where: { $0.id == id }) else { return 1 }
            try? id.write(to: frontFile, atomically: true, encoding: .utf8)
            touch(dir.appendingPathComponent("seen-\(id)"))
            return printJSON(["ok": true])
        default:
            return 1
        }
    }

    static func touch(_ url: URL) {
        FileManager.default.createFile(atPath: url.path, contents: Data())
    }

    private static func printJSON(_ obj: Any) -> Int32 {
        guard let data = try? JSONSerialization.data(withJSONObject: obj), let text = String(data: data, encoding: .utf8) else { return 1 }
        print(text)
        return 0
    }
}
