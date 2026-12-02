import AppKit
import SwiftUI

/// One coding agent running in herdr-core.
struct AgentInfo: Identifiable, Equatable {
    let id: String        // terminal address, e.g. "t7"
    let agent: String     // e.g. "claude-code"
    let status: String    // idle, working, done, blocked, error, or "" when unknown
    let space: String
    let tab: String
    var title = ""        // what the session is about
    var message = ""      // what the agent last said it wants (its question, for one that is waiting)
    var kind = ""         // question, permission, auth…
    var typeOption: Int?  // the number of the dialog's "Type something" choice, when it has one
    var hints: [Int: String] = [:]   // the explanation shown under each choice, by choice number (1-based)
    var screenOptions: [String] = [] // the numbered choices read off its dialog, in order
    var prompt = ""                  // the dialog's own question line, e.g. "Do you want to proceed?"
    var lastActive: Date?            // when it last changed what it is doing; nil until that is known
    var folder = ""                  // the folder it was started in
    var turn = 0                     // how many turns it has taken
    /// The turn the person last looked at it in the Herdr app; nil if never, or not known yet.
    var seenTurn: Int?
    var seenKnown = false            // `seenTurn` has been read from herdr-core
    var inApp = false                // it has a tab in the Herdr app, so it can be opened and seen

    /// It has finished, and has not been looked at since. herdr-core goes on calling it done
    /// after it is opened, so this goes by the turn it was last seen in. An agent with no tab in
    /// the Herdr app can never be seen there, so it is not called unread.
    var unread: Bool { status == "done" && seenKnown && inApp && seenTurn != turn }
    var helpers = 0                  // how many terminals it started with `hc run` are busy right now
    var inner = 0                    // how many sub-agents it is running inside itself are busy right now

    /// For a request to approve an action: the tool it wants to use and exactly what it would do.
    var permission: (tool: String, detail: String)? {
        var text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let approve = text.lowercased().hasPrefix("approve ")
        guard kind == "permission" || approve else { return nil }
        if approve { text = String(text.dropFirst(8)) }
        // "Bash: rm -rf build" → the tool, then what it would run.
        if let colon = text.firstIndex(of: ":"), text[..<colon].count <= 24, !text[..<colon].contains(" ") {
            return (String(text[..<colon]), String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
        }
        return ("", text)
    }

    /// The agent's words, split into the question and any choices it offered.
    var speech: (text: String, options: [String]) { speech(full: false) }

    /// `full` keeps the whole question; otherwise it is shortened to a preview.
    func speech(full: Bool) -> (text: String, options: [String]) {
        var text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["answer:", "approve:", "permission:"] where text.lowercased().hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        var options: [String] = []
        let asksApproval = permission != nil
        // An approval shows exactly what would run; nothing in it is a list of choices.
        if let permission { text = permission.detail }
        // Choices arrive as a trailing "(A · B · C)"; find the bracket that closes at the very end.
        if !asksApproval, text.hasSuffix(")") {
            let chars = Array(text)
            var depth = 0, open: Int?
            for i in stride(from: chars.count - 1, through: 0, by: -1) {
                if chars[i] == ")" { depth += 1 }
                else if chars[i] == "(" { depth -= 1; if depth == 0 { open = i; break } }
            }
            if let open, open > 0 {
                let parts = String(chars[(open + 1)..<(chars.count - 1)]).components(separatedBy: " · ")
                if parts.count > 1 {
                    options = parts.prefix(4).map { $0.count > 44 ? String($0.prefix(43)) + "…" : $0 }
                    text = String(chars[..<open]).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        // "Do you want to proceed?" dialogs list their choices only on screen.
        if options.isEmpty {
            options = screenOptions.prefix(5).map { $0.count > 44 ? String($0.prefix(43)) + "…" : $0 }
        }
        let limit = full ? 1600 : 220
        if text.count > limit { text = String(text.prefix(limit - 1)) + "…" }
        return (text, options)
    }

    /// True when the preview leaves part of the question out.
    var isLongQuestion: Bool { speech(full: true).text.count > 220 }

    var hasSpeech: Bool { !message.isEmpty || !title.isEmpty }

    var needsYou: Bool { status == "blocked" || status == "error" }

    var statusWord: String {
        switch status {
        case "blocked": return "needs you"
        case "error": return "error"
        case "working": return "working"
        case "done": return "done"
        case "idle": return "idle"
        default: return "running"
        }
    }

    var color: Color {
        switch status {
        case "blocked": return Palette.accent
        case "error": return .red
        case "working": return Color(red: 0.35, green: 0.62, blue: 1.0)
        case "done": return Color(red: 0.30, green: 0.80, blue: 0.47)
        default: return Color(white: 0.6)
        }
    }

    /// How long a session can sit quiet before it starts to fade, when it has lost all its colour,
    /// and (much later) when its wedge is as small as it gets.
    static let freshFor: TimeInterval = 5 * 60
    static let greyAfter: TimeInterval = 8 * 3600
    static let smallAfter: TimeInterval = 7 * 86400

    /// 1 for a session that is busy, waiting on you or only just went quiet, falling to 0 the longer
    /// it is left alone. It falls fast at first and slowly later, so minutes and hours both show.
    func freshness(now: Date = Date()) -> Double {
        if needsYou || status == "working" { return 1 }
        guard let lastActive else { return 1 }   // not known yet, so don't guess
        let quiet = now.timeIntervalSince(lastActive)
        if quiet <= Self.freshFor { return 1 }
        if quiet >= Self.greyAfter { return 0 }
        return 1 - log(quiet / Self.freshFor) / log(Self.greyAfter / Self.freshFor)
    }

    /// How big its wedge is: 1 is the size of a busy agent's, 0 the smallest. One that has
    /// finished and not been looked at starts at full size and gives it up slowly, over days. One
    /// that is idle is small at once, so the agents with something going on stand out.
    func size(now: Date = Date()) -> Double {
        if needsYou || status == "working" { return 1 }
        let most = status == "done" ? 1 : Self.idleSize
        guard let lastActive else { return most }
        let quiet = now.timeIntervalSince(lastActive)
        if quiet <= 0 { return most }
        if quiet >= Self.smallAfter { return 0 }
        return min(most, 1 - pow(quiet / Self.smallAfter, 0.7))
    }

    /// The most an idle agent's wedge is given, on the same scale.
    static let idleSize = 0.25

    /// How long ago it last did something, in a few characters. Nil while it is busy or waiting
    /// on you (that is happening now) and before the time is known.
    func ago(now: Date = Date()) -> String? {
        if needsYou || status == "working" { return nil }
        guard let lastActive else { return nil }
        return Self.short(now.timeIntervalSince(lastActive)).map { "\($0) ago" } ?? "just now"
    }

    /// How long a busy agent has been at its current turn, such as "5m"; nil for the first minute.
    func busyFor(now: Date = Date()) -> String? {
        guard status == "working", let lastActive else { return nil }
        return Self.short(now.timeIntervalSince(lastActive))
    }

    /// A length of time in a few characters: "5m", "3h", "2d". Nil for under a minute.
    static func short(_ seconds: TimeInterval) -> String? {
        if seconds < 60 { return nil }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 86400 { return "\(Int(seconds / 3600))h" }
        return "\(Int(seconds / 86400))d"
    }

    /// The status colour, washed out to plain grey as the session goes quiet.
    func color(freshness: Double) -> Color {
        guard freshness < 1 else { return color }
        let grey = NSColor(srgbRed: 0.44, green: 0.44, blue: 0.44, alpha: 1)
        let mixed = NSColor(color).usingColorSpace(.sRGB)?.blended(withFraction: CGFloat(1 - max(0, freshness)), of: grey)
        return Color(nsColor: mixed ?? grey)
    }

    /// Every sub-agent it has busy, of either kind herdr-core knows about.
    var subAgents: Int { helpers + inner }

    /// What tells this session from the others in its space: what it is about, or else its tab.
    var sessionName: String {
        if !title.isEmpty { return title }
        if tab.isEmpty { return agent }
        return Int(tab) != nil ? "Tab \(tab)" : tab
    }

    /// Lower sorts first: the ones that want attention, then finished, then busy.
    var rank: Int {
        switch status {
        case "blocked": return 0
        case "error": return 1
        case "done": return 2
        case "working": return 3
        default: return 4
        }
    }
}
