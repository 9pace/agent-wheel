import AppKit
import Foundation

// MARK: - Logging

enum Log {
    /// The file that is written to.
    static var url: URL { override ?? standard }
    /// Another file to write to instead. Tests name one, so that a test run writes nothing into
    /// the log of the copy that is really running.
    static var override: URL?
    private static let standard: URL = {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let u = dir.appendingPathComponent("AgentWheel.log")
        if let size = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? Int, size > 1_000_000 {
            try? FileManager.default.removeItem(at: u)
        }
        return u
    }()
    private static let queue = DispatchQueue(label: "mm.log")
    private static let fmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"; return f
    }()

    /// Wait until everything written so far is in the file.
    static func drain() { queue.sync {} }

    static func write(_ s: String) {
        let line = "\(fmt.string(from: Date())) \(s)\n"
        let url = url       // where it goes is settled now, not when its turn to be written comes
        queue.async {
            guard let data = line.data(using: .utf8) else { return }
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(data); try? h.close()
            } else {
                try? data.write(to: url)
            }
        }
    }
}

// MARK: - Version

/// Which copy of the app this is, as its bundle states it. `build.sh` writes all three.
enum AppVersion {
    /// "1.0.37" for a release. A build made from a checkout has the VERSION file's "1.0".
    static let number = string("CFBundleShortVersionString")
    /// The commit the build was made from, with a "+" when files had been changed since.
    static let commit = string("AgentWheelCommit")
    /// The branch it was made from, when there was one.
    static let branch = string("AgentWheelBranch")

    private static func string(_ key: String) -> String? {
        let value = Bundle.main.object(forInfoDictionaryKey: key) as? String
        return (value?.isEmpty ?? true) ? nil : value
    }

    /// What the window shows beside the app's name: "v1.0.37 · c48b7e7". Several builds can be
    /// about on one Mac, and the commit is what tells them apart.
    static func label(number: String? = AppVersion.number, commit: String? = AppVersion.commit) -> String? {
        guard let number else { return commit }
        return commit.map { "v\(number) · \($0)" } ?? "v\(number)"
    }

    /// The same in words, for the tooltip and for `--version`.
    static func sentence(number: String? = AppVersion.number, commit: String? = AppVersion.commit,
                         branch: String? = AppVersion.branch) -> String {
        var text = "AgentWheel \(number ?? "of an unknown version")"
        guard let commit else { return text }
        let changed = commit.hasSuffix("+")
        text += ", built from commit \(changed ? String(commit.dropLast()) : commit)"
        if let branch { text += " on \(branch)" }
        if changed { text += ", with changes that were not committed" }
        return text
    }
}

// MARK: - Colors

import SwiftUI

enum Palette {
    static let accent = Color(red: 1.0, green: 0.47, blue: 0.33)
    static let accentSoft = Color(red: 1.0, green: 0.47, blue: 0.33).opacity(0.16)
    /// One color per project on the wheel. None is near the colors that say what an agent is doing.
    static let projects = [Color(red: 0.63, green: 0.52, blue: 1.0), Color(red: 0.96, green: 0.42, blue: 0.76), Color(red: 0.24, green: 0.80, blue: 0.86)]
}

// MARK: - Escape

/// What becomes of the Escape key while something of ours can be put away with it. It is kept
/// apart from the event tap so that it can be tested.
struct EscapeKey {
    enum Verdict {
        /// Keep it from the app in front.
        case keep
        /// Let it through untouched.
        case pass
        /// Ask whether there is something to close; if so keep it, if not call `notUsed`.
        case ask
    }

    /// Something that Escape should close is showing.
    var watching = false
    /// An Escape that was used is still down, so its repeats and its release are kept as well:
    /// the app in front must not get the tail end of a key press it never saw begin.
    private(set) var held = false

    /// Keys have to be looked at: Escape is wanted, or one that was used has yet to be let go.
    var needsTap: Bool { watching || held }

    /// Whether the tap is on, as far as is known.
    private(set) var tapOn = false

    /// The tap was just made, which leaves it on, or the system says it has been switched off.
    mutating func tapIs(on: Bool) { tapOn = on }

    /// What to do to the tap: true to switch it on, false to switch it off, nil to leave it as
    /// it is. Asking twice gives nil the second time, so being told of a switching-off that was
    /// asked for does not lead to asking for it again.
    mutating func tapChange() -> Bool? {
        guard tapOn != needsTap else { return nil }
        tapOn = needsTap
        return tapOn
    }

    /// Escape went down.
    mutating func pressed(repeating: Bool, plain: Bool) -> Verdict {
        if held && repeating { return .keep }
        held = false            // a fresh press: whatever release was missed, start over
        guard watching, plain else { return .pass }
        held = true
        return .ask
    }

    /// Nothing wanted the Escape that `pressed` asked about.
    mutating func notUsed() { held = false }

    /// Escape was let go. True if it is ours to keep.
    mutating func released() -> Bool {
        guard held else { return false }
        held = false
        return true
    }
}
