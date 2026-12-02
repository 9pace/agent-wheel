import AppKit
import SwiftUI

/// Whether herdr-core, the thing that knows about the agents, can be reached.
/// Herdr is optional, so every state here is a normal one to be in.
/// Which agent is in front in the Herdr app, and which was in front before it: the one to go back to.
struct FrontHistory {
    private(set) var front: String?
    private(set) var back: String?

    /// This agent is in front now. The one that was becomes the one to go back to. Hearing the
    /// same one again, or that it is not known, changes nothing.
    mutating func note(_ id: String?) {
        guard let id, id != front else { return }
        if let was = front { back = was }
        front = id
    }
}

enum HerdrStatus: Equatable {
    case unknown                // not asked yet
    case notInstalled           // no `hc` command on this Mac
    case notRunning             // `hc` is there, but it failed, timed out or made no sense
    case running(agents: Int)   // answered; the count may be zero

    /// A short description for the settings window and the log.
    var summary: String {
        switch self {
        case .unknown: return "checking…"
        case .notInstalled: return "not installed"
        case .notRunning: return "installed, but not running"
        case .running(let n): return n == 0 ? "running, no agents" : "running, \(n) agent\(n == 1 ? "" : "s")"
        }
    }

    var isRunning: Bool { if case .running = self { return true }; return false }

    /// Developer aid: the names the snapshot modes accept after `--state`.
    init?(flag: String) {
        switch flag {
        case "not-installed": self = .notInstalled
        case "not-running": self = .notRunning
        case "empty": self = .running(agents: 0)
        case "unknown": self = .unknown
        default: return nil
        }
    }
}

/// Reads agent state from herdr-core (`hc`) and asks the Herdr app to show one.
final class AgentWatcher {
    private let queue = DispatchQueue(label: "mm.agents", qos: .userInitiated)
    /// Answers and jumps go on their own queue so a slow listing can't hold them up. It runs them
    /// side by side: herdr-core can hold an answer back for a long time (see `sendTimeout`), and
    /// a jump, or an answer to another agent, must not wait behind it.
    private let actions = DispatchQueue(label: "mm.agents.actions", qos: .userInitiated, attributes: .concurrent)
    private static let shells: Set<String> = ["zsh", "bash", "fish", "sh", "nu", "pwsh", "powershell", "dash", "ksh", "tcsh"]
    private(set) var latest: [AgentInfo] = []
    /// What the last fetch found out about Herdr itself. Read on the main thread.
    private(set) var status = HerdrStatus.unknown
    /// Jumping to an agent needs the Herdr app; viewing and answering do not.
    private(set) var appInstalled = true
    /// Developer aid: snapshots pin the state so a real fetch can't change the picture.
    var pinned: (status: HerdrStatus, app: Bool)? {
        didSet { if let pinned { status = pinned.status; appInstalled = pinned.app } }
    }

    static let appBundleID = "dev.herdr.app"
    /// False in a demo: jumping to an agent then leaves the real Herdr app where it is.
    static var bringsHerdrForward = true
    /// How long any one `hc` or `herdr-app` call may take before it is given up on.
    static let timeout: TimeInterval = 4
    /// An answer is waited for far longer than a look, because herdr-core holds it back on
    /// purpose: it presses keys only once the terminal has had about 3 seconds with no input from
    /// a person. Pointer movement over the agent's pane is such input when the agent has asked its
    /// terminal to report it, as Claude Code does, so a key can be held for as long as the pointer
    /// keeps moving there.
    ///
    /// Giving up does not take the answer back. herdr-core keeps the key and presses it once the
    /// terminal goes quiet, whether or not whoever asked is still there. So this is only how long
    /// MouseHerdr waits to hear what became of an answer, and it waits as long as it sensibly can:
    /// until it hears, it must not say the answer was sent, nor that it was not, nor send another.
    static let keysTimeout: TimeInterval = 120
    /// Typed text waits for a person to send or clear a draft they left in that terminal, for up
    /// to 60 seconds after their last key.
    static let sendTimeout: TimeInterval = 70

    /// What became of an answer.
    enum Delivery: Equatable {
        /// herdr-core pressed the key. `late` is true when the agent had stopped waiting by then,
        /// so the key went to whatever it was showing instead of to the question.
        case delivered(late: Bool)
        /// It did not go: `hc` is missing, or herdr-core said no.
        case failed
        /// MouseHerdr stopped waiting. herdr-core still has the key, and presses it once the
        /// terminal has been left alone.
        case stillHeld
        /// Not sent, because the answer before it is still on its way to this agent.
        case refused
    }

    /// How a command went.
    enum Ran: Equatable {
        /// It finished, and printed this.
        case output(Data)
        /// It could not be started, or finished saying that it had failed.
        case failed
        /// It was still going when its time ran out.
        case gaveUp
    }

    /// Paths from the config file for `hc` and `herdr-app`, by name. Looks run on other threads, so it is locked.
    static var paths: [String: String] {
        get { pathsLock.lock(); defer { pathsLock.unlock() }; return chosenPaths }
        set { pathsLock.lock(); chosenPaths = newValue; pathsLock.unlock() }
    }
    private static var chosenPaths: [String: String] = [:]
    private static let pathsLock = NSLock()

    static func tool(_ name: String) -> String? {
        // Developer aid: MOUSEHERDR_HC / MOUSEHERDR_HERDR_APP name the exact file to use
        // (or one that doesn't exist), to try out the "not installed" and "not running" cases.
        let key = "MOUSEHERDR_" + name.uppercased().replacingOccurrences(of: "-", with: "_")
        if let forced = ProcessInfo.processInfo.environment[key] {
            return FileManager.default.isExecutableFile(atPath: forced) ? forced : nil
        }
        // Where the config file says it is, for a setup that keeps it somewhere else.
        if let chosen = paths[name] {
            let path = (chosen as NSString).expandingTildeInPath
            return FileManager.default.isExecutableFile(atPath: path) ? path : nil
        }
        let home = NSHomeDirectory()
        for dir in ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.cargo/bin"] {
            let p = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    /// True when the Herdr app can be asked to show an agent: its command or the app itself is here.
    static func herdrAppInstalled() -> Bool {
        if tool("herdr-app") != nil { return true }
        // The override above also hides the app, so "no Herdr app" can be tried on a Mac that has it.
        if ProcessInfo.processInfo.environment["MOUSEHERDR_HERDR_APP"] != nil { return false }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: appBundleID) != nil
    }

    /// Run a command and return what it printed, or nil if it failed or took too long.
    /// Never call this on the main thread.
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = AgentWatcher.timeout) -> Data? {
        if case .output(let data) = launch(path, args, timeout: timeout) { return data }
        return nil
    }

    /// Run a command and say how it went: what it printed, that it failed, or that it was given
    /// up on. Never call this on the main thread.
    static func launch(_ path: String, _ args: [String], timeout: TimeInterval = AgentWatcher.timeout) -> Ran {
        final class Box { var data = Data() }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch {
            Log.write("agents: could not start \(path): \(error.localizedDescription)")
            return .failed
        }
        // Read on another thread so a command that never finishes can't keep us waiting.
        let box = Box(), finished = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            box.data = out.fileHandleForReading.readDataToEndOfFile()
            finished.signal()
        }
        let deadline = Date().addingTimeInterval(timeout)
        var ended = finished.wait(timeout: .now() + timeout) == .success
        // It may have closed its output and still be going.
        while ended && p.isRunning { if Date() > deadline { ended = false } else { usleep(20_000) } }
        guard ended else {
            p.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) {
                if p.isRunning { kill(p.processIdentifier, SIGKILL) }
            }
            let name = ([(path as NSString).lastPathComponent] + args.prefix(2)).joined(separator: " ")
            Log.write("agents: \(name) did not answer within \(Int(timeout)) seconds; gave up")
            return .gaveUp
        }
        return p.terminationStatus == 0 ? .output(box.data) : .failed
    }

    static func parse(_ data: Data) -> [AgentInfo] { parseList(data) ?? [] }

    /// The agents in `hc ls --json` output, or nil when that isn't what the data is.
    static func parseList(_ data: Data) -> [AgentInfo]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let terms = root["terminals"] as? [[String: Any]] else { return nil }
        var found: [(agent: AgentInfo, parent: String?)] = []
        for t in terms {
            guard let id = t["address"] as? String else { continue }
            let agent = t["agent"] as? String ?? ""
            let status = t["status"] as? String ?? ""
            // Plain shells aren't agents unless they report a status.
            if status.isEmpty && (agent.isEmpty || shells.contains(agent)) { continue }
            let place = (t["where"] as? String ?? "").components(separatedBy: " / ")
            var info = AgentInfo(id: id, agent: agent, status: status,
                                 space: place.first ?? agent, tab: place.count > 1 ? place[1] : "")
            info.folder = t["cwd"] as? String ?? ""
            info.turn = (t["turn"] as? NSNumber)?.intValue ?? 0
            found.append((info, t["parent"] as? String))
        }
        // A sub-agent is a terminal an agent started with `hc run`; herdr-core names the starter as
        // its parent. It belongs to that agent, so it is counted there while it is busy and gets
        // no wedge of its own, unless it is waiting on you, which has to be seen.
        let ids = Set(found.map { $0.agent.id })
        var helpers: [String: Int] = [:]
        var out: [AgentInfo] = []
        for (agent, parent) in found {
            guard let parent, ids.contains(parent) else { out.append(agent); continue }
            if agent.status != "done", agent.status != "idle" { helpers[parent, default: 0] += 1 }
            if agent.needsYou { out.append(agent) }
        }
        for i in out.indices { out[i].helpers = helpers[out[i].id] ?? 0 }
        return out.sorted { ($0.rank, $0.space, $0.tab) < ($1.rank, $1.space, $1.tab) }
    }

    /// Read a dialog off the agent's screen: its numbered choices, the explanation under each,
    /// its own question line, and the number of its "Type something" choice if it has one.
    static func parseDialog(_ screen: String) -> (hints: [Int: String], typeOption: Int?, options: [String], prompt: String) {
        func trimmed(_ l: String) -> String { l.trimmingCharacters(in: .whitespaces) }
        func isRule(_ t: String) -> Bool { t.hasPrefix("─") || t.hasPrefix("╌") }
        func isFooter(_ t: String) -> Bool { t.hasPrefix("Enter to") || t.hasPrefix("Esc to") || t.hasPrefix("[hc]") }
        var lines = screen.components(separatedBy: "\n")
        // The conversation above the dialog can contain numbered lists of its own. The selection
        // marker ("❯ 1.") is only in the dialog, so keep just the block of lines around it.
        if let marker = lines.lastIndex(where: { $0.range(of: #"❯\s*\d{1,2}\.\s"#, options: .regularExpression) != nil }) {
            var first = marker, last = marker
            while first > 0 {
                let t = trimmed(lines[first - 1])
                if t.isEmpty || isRule(t) { break }
                first -= 1
            }
            while last < lines.count - 1 {
                let t = trimmed(lines[last + 1])
                if t.isEmpty || isRule(t) || isFooter(t) { break }
                last += 1
            }
            lines = Array(lines[first...last])
        }

        var hints: [Int: String] = [:]
        var labels: [Int: String] = [:]
        var typeOption: Int?
        var current: Int?
        var promptLines: [String] = []
        for raw in lines {
            let line = trimmed(raw)
            if isRule(line) || isFooter(line) { current = nil; continue }
            var body = line
            if body.hasPrefix("❯") { body = trimmed(String(body.dropFirst())) }
            let digits = body.prefix { $0.isNumber }
            if !digits.isEmpty, digits.count <= 2, body.dropFirst(digits.count).hasPrefix(". "), let n = Int(digits) {
                let label = String(body.dropFirst(digits.count + 2))
                if label.lowercased().hasPrefix("type something") { typeOption = n; current = nil }
                else { labels[n] = label; current = n }
                continue
            }
            if labels.isEmpty, typeOption == nil, !line.isEmpty { promptLines.append(line) }
            guard let n = current, !line.isEmpty, raw.hasPrefix("   ") else {
                if line.isEmpty { current = nil }
                continue
            }
            hints[n] = (hints[n].map { $0 + " " } ?? "") + line
        }
        // Choices are numbered 1, 2, 3… with no gaps; stop at the first gap.
        var options: [String] = []
        while let label = labels[options.count + 1] { options.append(label) }
        return (hints, typeOption, options, promptLines.last ?? "")
    }

    /// When a terminal last changed what it is doing, from its `hc get` answer.
    static func lastActive(_ obj: [String: Any]) -> Date? {
        guard let ms = (obj["status_ms"] as? NSNumber)?.doubleValue, ms > 0 else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }

    /// The turn an agent was last looked at in, from its `hc get` answer. The Herdr app keeps it
    /// in a label; an agent the app has never shown has none.
    static func seenTurn(_ obj: [String: Any]) -> Int? {
        ((obj["labels"] as? [String: Any])?["herdr.seen"] as? String).flatMap(Int.init)
    }

    /// Whether the agent has a tab in the Herdr app, from its `hc get` answer.
    static func inApp(_ obj: [String: Any]) -> Bool {
        (obj["labels"] as? [String: Any])?["herdr.tab"] != nil
    }

    /// The terminal that is in front in the Herdr app, from `herdr-app ls`: the first terminal of
    /// the active tab of the active space. One on another machine is named "machine/t7", as `hc` names it.
    static func frontTerminal(in listing: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: listing) as? [String: Any],
              let spaces = root["spaces"] as? [[String: Any]],
              let space = spaces.first(where: { $0["active"] as? Bool == true }),
              let tab = (space["tabs"] as? [[String: Any]])?.first(where: { $0["active"] as? Bool == true }),
              let terminal = (tab["terminals"] as? [[String: Any]])?.first?["terminal"] as? String else { return nil }
        if let machine = space["machine"] as? String, !machine.isEmpty { return "\(machine)/\(terminal)" }
        return terminal
    }

    /// Ask the Herdr app which terminal is in front. Quick, and given up on quickly.
    static func frontTerminal() -> String? {
        tool("herdr-app").flatMap { run($0, ["ls"], timeout: 0.2) }.flatMap(frontTerminal(in:))
    }

    /// How many sub-agents the agent runs inside itself are busy, from its `hc get` answer.
    /// herdr-core lists those under "records", each with its own state; they are not terminals.
    static func busyRecords(_ obj: [String: Any]) -> Int {
        guard let records = obj["records"] as? [String: Any] else { return 0 }
        return records.values.filter {
            let state = ($0 as? [String: Any])?["state"] as? String
            return state == "working" || state == "blocked"
        }.count
    }

    /// A plain listing doesn't say what a session is about or when it was last active, so keep
    /// what the last full look found. A status that has changed since then changed just now.
    ///
    /// An agent that is still waiting keeps the question it was last seen asking, so that the
    /// wheel can show it the moment it opens. It may have moved on to another question without
    /// its status changing, which is why the wheel looks again before it lets one be answered.
    /// `fresh` names the agents this look has just read in full; they are left as they are.
    static func carry(from old: [AgentInfo], into new: [AgentInfo], fresh: Set<String> = [], now: Date = Date()) -> [AgentInfo] {
        let known = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return new.map { a in
            guard !fresh.contains(a.id), let before = known[a.id] else { return a }
            var a = a
            a.title = before.title
            a.inner = before.inner
            a.seenTurn = before.seenTurn
            a.seenKnown = before.seenKnown
            a.inApp = before.inApp
            a.lastActive = before.status == a.status ? before.lastActive : now
            if before.status == a.status {
                a.message = before.message
                a.kind = before.kind
                a.prompt = before.prompt
                a.screenOptions = before.screenOptions
                a.hints = before.hints
                a.typeOption = before.typeOption
            }
            return a
        }
    }

    /// How much to find out about each agent beyond the plain listing.
    enum Detail {
        /// The listing only: who is there and in what state.
        case none
        /// Also what the agents that are waiting on you are asking, read no more often than `questionAge`.
        case waiting
        /// Also what every agent is about and saying.
        case all
    }

    /// How old a waiting agent's question may be before the background look reads it again.
    static let questionAge: TimeInterval = 12

    /// Fill in what the agents picked by `wanted` are saying (title and question) from `hc get`.
    /// `read` comes back with the agents that answered. One that did not is left as the listing
    /// has it, and whoever asked keeps what was known about it rather than showing it blank.
    private static func addDetails(_ list: [AgentInfo], hc: String, wanted: (AgentInfo) -> Bool = { _ in true })
        -> (agents: [AgentInfo], read: Set<String>) {
        var out = list
        var read: Set<String> = []
        let lock = NSLock()
        let picked = list.map(wanted)
        DispatchQueue.concurrentPerform(iterations: list.count) { i in
            guard picked[i] else { return }
            guard let data = run(hc, ["get", list[i].id, "--json"]),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let status = obj["status"] as? [String: Any]
            // A waiting agent's dialog may also offer a free-text choice; find its number on the screen.
            var dialog = parseDialog("")
            if list[i].needsYou, let screen = run(hc, ["read", list[i].id]), let text = String(data: screen, encoding: .utf8) {
                dialog = parseDialog(text)
                // A choice too long for its button is shown in full when it is pointed at.
                for (n, label) in dialog.options.enumerated() where label.count > 44 && dialog.hints[n + 1] == nil {
                    dialog.hints[n + 1] = label
                }
            }
            lock.lock()
            out[i].typeOption = dialog.typeOption
            out[i].hints = dialog.hints
            out[i].screenOptions = dialog.options
            out[i].prompt = dialog.prompt
            out[i].title = obj["title"] as? String ?? ""
            out[i].message = status?["msg"] as? String ?? ""
            out[i].kind = status?["kind"] as? String ?? ""
            out[i].lastActive = lastActive(obj)
            out[i].seenTurn = seenTurn(obj)
            out[i].seenKnown = true
            out[i].inApp = inApp(obj)
            out[i].inner = busyRecords(obj)
            read.insert(list[i].id)
            lock.unlock()
        }
        return (out, read)
    }

    /// Ask herdr-core what is running. Works out the state of Herdr from how the call went,
    /// so a missing, stopped or stuck herdr-core each come back as an answer rather than a failure.
    /// `stale` says, for an agent that is waiting, whether its question is due to be read again;
    /// it only matters for `.waiting`. `read` comes back with the agents that were read in full.
    static func look(details: Detail, stale: (AgentInfo) -> Bool = { _ in true })
        -> (status: HerdrStatus, agents: [AgentInfo], read: Set<String>) {
        guard let hc = tool("hc") else { return (.notInstalled, [], []) }
        // A failed, slow or garbled listing all mean the same to the person: it isn't answering.
        guard let data = run(hc, ["ls", "--json"]), var list = parseList(data) else { return (.notRunning, [], []) }
        var read: Set<String> = []
        switch details {
        case .none: break
        case .waiting:
            let due = Set(list.filter { $0.needsYou && stale($0) }.map(\.id))
            if !due.isEmpty { (list, read) = addDetails(list, hc: hc) { due.contains($0.id) } }
        case .all:
            (list, read) = addDetails(list, hc: hc)
        }
        return (.running(agents: list.count), list, read)
    }

    /// When each waiting agent's question was last read, so that the background look reads it
    /// again only now and then. Used on the main thread.
    private var questionRead: [String: Date] = [:]

    /// Fetch the current agents; the result arrives on the main thread, with `status` and
    /// `appInstalled` brought up to date first. Call it on the main thread.
    func fetch(details: Detail = .none, _ done: @escaping ([AgentInfo]) -> Void) {
        let lastRead = questionRead, asked = Date()
        queue.async {
            let found = Self.look(details: details) { agent in
                lastRead[agent.id].map { asked.timeIntervalSince($0) >= Self.questionAge } ?? true
            }
            let app = Self.herdrAppInstalled()
            DispatchQueue.main.async {
                if self.pinned == nil {
                    if found.status.summary != self.status.summary, !(found.status.isRunning && self.status.isRunning) {
                        Log.write("agents: herdr-core \(found.status.summary)")
                    }
                    if app != self.appInstalled { Log.write("agents: Herdr app \(app ? "found" : "not installed")") }
                    self.status = found.status
                    self.appInstalled = app
                    self.latest = Self.carry(from: self.latest, into: found.agents, fresh: found.read)
                    // Note whose question was just read, and forget those who are no longer waiting:
                    // the next time they ask, it is read at once.
                    for id in found.read { self.questionRead[id] = asked }
                    let waiting = Set(found.agents.filter(\.needsYou).map(\.id))
                    self.questionRead = self.questionRead.filter { waiting.contains($0.key) }
                }
                done(self.latest)
            }
        }
    }

    /// The agents with an answer on its way, and which of their choices it is (counted from 0),
    /// by id. Main thread only.
    private(set) var answering: [String: Int] = [:]

    /// True if an answer to this agent may go now. While herdr-core is still holding the last
    /// one, another would be delivered right after it and land on whatever the agent asks next.
    private func beginAnswer(_ agent: AgentInfo, option: Int) -> Bool {
        guard answering[agent.id] == nil else {
            Log.write("agents: the last answer to \(agent.id) is still on its way; this one was not sent")
            return false
        }
        answering[agent.id] = option
        return true
    }

    /// The answer is no longer on its way; tell whoever sent it what became of it.
    private func endAnswer(_ agent: AgentInfo, _ outcome: Delivery, _ done: ((Delivery) -> Void)?) {
        DispatchQueue.main.async {
            self.answering[agent.id] = nil
            done?(outcome)
        }
    }

    /// What became of a key, going by how `hc keys` went.
    ///
    /// When it finishes, herdr-core has pressed the key, and it names the agent's status at that
    /// moment: an agent that was no longer waiting on a person by then did not get the key as an
    /// answer to its question. When it is given up on, the key has not been pressed and has not
    /// been dropped either: herdr-core presses it once the terminal goes quiet.
    static func delivery(of ran: Ran) -> Delivery {
        switch ran {
        case .output(let data):
            let status = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["status"] as? String
            return .delivered(late: status != "blocked" && status != "error")
        case .failed:
            return .failed
        case .gaveUp:
            return .stillHeld
        }
    }

    /// Press one key in the agent's terminal and wait to hear what became of it.
    /// Never call this on the main thread.
    static func press(_ key: String, in agent: AgentInfo, timeout: TimeInterval = AgentWatcher.keysTimeout) -> Delivery {
        guard let hc = tool("hc") else {
            Log.write("agents: can't answer, hc is not installed")
            return .failed
        }
        let asked = Date()
        let outcome = delivery(of: launch(hc, ["keys", agent.id, key], timeout: timeout))
        switch outcome {
        case .delivered(let late):
            let waited = Date().timeIntervalSince(asked)
            if waited >= 1 {
                Log.write(String(format: "agents: herdr-core held the answer to \(agent.id) for %.1f seconds before pressing it", waited))
            }
            if late { Log.write("agents: the answer to \(agent.id) went in after it had stopped asking") }
        case .failed:
            Log.write("agents: hc keys failed; the answer was not sent")
        case .stillHeld:
            // Not "not sent": it will still be pressed, and may land on whatever is asked by then.
            Log.write("agents: herdr-core still holds the answer to \(agent.id), and presses it once that terminal has been left alone")
        case .refused:
            break
        }
        return outcome
    }

    /// Answer the agent's question by pressing the number of the chosen option in its terminal.
    /// `done` is told what became of the answer, on the main thread: at once if it could not be
    /// sent, and otherwise only when herdr-core has pressed the key, which can be seconds later.
    /// Call it on the main thread.
    func answer(_ agent: AgentInfo, option: Int, then done: ((Delivery) -> Void)? = nil) {
        guard beginAnswer(agent, option: option) else { done?(.refused); return }
        Log.write("agents: answering \(agent.id) with option \(option + 1)")
        actions.async {
            self.endAnswer(agent, Self.press("\(option + 1)", in: agent), done)
        }
    }

    /// Answer in the person's own words: pick the dialog's free-text choice, then type the text.
    func answer(_ agent: AgentInfo, typed text: String, then done: ((Delivery) -> Void)? = nil) {
        guard let number = agent.typeOption else {
            Log.write("agents: can't type an answer to \(agent.id), its question has no free-text choice")
            done?(.failed)
            return
        }
        guard beginAnswer(agent, option: number - 1) else { done?(.refused); return }
        Log.write("agents: answering \(agent.id) with typed text (\(text.count) characters)")
        actions.async {
            var outcome = Self.press("\(number)", in: agent)
            // The text goes only into the box that the free-text choice opens. If that choice did
            // not go in as an answer, there is no box, and the text would be typed somewhere else.
            if outcome == .delivered(late: false), let hc = Self.tool("hc") {
                Thread.sleep(forTimeInterval: 0.7)
                switch Self.launch(hc, ["send", "--force", agent.id, text], timeout: Self.sendTimeout) {
                case .output:
                    break
                case .failed, .gaveUp:
                    // Unlike a key, text whose sender has gone is dropped by herdr-core, so giving
                    // up on it does mean it was not typed.
                    Log.write("agents: hc send failed; the answer was not sent")
                    outcome = .failed
                }
            } else if outcome == .delivered(late: true) {
                Log.write("agents: \(agent.id) had stopped asking, so the typed answer was not sent")
            }
            self.endAnswer(agent, outcome, done)
        }
    }

    /// Bring this agent's terminal to the front in the Herdr app.
    func focus(_ agent: AgentInfo) {
        Log.write("agents: focusing \(agent.id) (\(agent.space) / \(agent.tab))")
        actions.async {
            guard Self.herdrAppInstalled() else {
                Log.write("agents: can't jump to \(agent.id), the Herdr app is not installed")
                return
            }
            if let app = Self.tool("herdr-app") {
                let ok = Self.run(app, ["do", "agent.focus", "{\"terminal\":\"\(agent.id)\"}"]) != nil
                if !ok { Log.write("agents: herdr-app agent.focus failed") }
            } else {
                Log.write("agents: no herdr-app command, so Herdr opens without picking the agent")
            }
            // A demo asks its made-up Herdr app to show the agent, and leaves the real one alone.
            guard Self.bringsHerdrForward else { return }
            // Bring the Herdr window forward. Going through Launch Services works even though
            // MouseHerdr itself is a background app; a plain activate() request gets ignored.
            DispatchQueue.main.async {
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.appBundleID) else {
                    Log.write("agents: Herdr app not found")
                    return
                }
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
                    if let error { Log.write("agents: could not bring Herdr forward: \(error.localizedDescription)") }
                    else {
                        DispatchQueue.main.async {
                            app?.activate(options: [.activateAllWindows])
                            if let w = app, w.isHidden { w.unhide() }
                        }
                    }
                }
            }
        }
    }
}
