import Carbon.HIToolbox
import Foundation

/// One thing that opens the wheel: an extra mouse button, or a keyboard shortcut.
///
/// Nothing here is tied to a mouse. A button opens the wheel from whichever mouse sends it.
struct Trigger: Codable, Equatable {
    /// The button's number as macOS reports it: 2 is the wheel click, 3 back, 4 forward.
    var mouseButton: Int?
    /// A key by name, as in `Keys.codes`: "space", "f19", "k".
    var key: String?
    /// Any of "control", "option", "shift", "command".
    var modifiers: [String]?

    enum Kind: Equatable {
        case button(Int)
        case key(code: UInt32, modifiers: UInt32)
    }

    /// What it comes down to, or why it can't be used.
    var kind: Result<Kind, Problem> {
        if let button = mouseButton {
            guard key == nil else { return .failure(.both) }
            // Left and right are the clicks everything else depends on.
            guard (2...31).contains(button) else { return .failure(.notAnExtraButton(button)) }
            return .success(.button(button))
        }
        guard let name = key?.lowercased() else { return .failure(.empty) }
        guard let code = Keys.codes[name] else { return .failure(.unknownKey(name)) }
        var mask: UInt32 = 0
        for word in modifiers ?? [] {
            guard let bit = Keys.modifiers[word.lowercased()] else { return .failure(.unknownModifier(word)) }
            mask |= bit
        }
        // Escape puts the wheel away, so it can't also open it.
        if name == "escape" && mask == 0 { return .failure(.escape) }
        // A key that types something has to come with Control, Option or Command, or it could no longer be typed.
        if mask & UInt32(controlKey | optionKey | cmdKey) == 0 && !Keys.fineAlone.contains(name) {
            return .failure(.needsModifier(name))
        }
        return .success(.key(code: UInt32(code), modifiers: mask))
    }

    enum Problem: Error, Equatable {
        case empty, both, escape
        case notAnExtraButton(Int)
        case unknownKey(String)
        case unknownModifier(String)
        case needsModifier(String)

        var words: String {
            switch self {
            case .empty: return "it names neither a mouse button nor a key"
            case .both: return "it names a mouse button and a key; use one trigger for each"
            case .escape: return "Escape closes the wheel, so it can't open it"
            case .notAnExtraButton(let n): return "mouse button \(n) can't be used; extra buttons are numbered from 2"
            case .unknownKey(let k): return "there is no key called \"\(k)\""
            case .unknownModifier(let m): return "\"\(m)\" is not control, option, shift or command"
            case .needsModifier(let k): return "\"\(k)\" needs control, option or command with it, or it could no longer be typed"
            }
        }
    }

    /// How it is written for a person: "Mouse button 4 (forward)", "⌃⌥Space".
    var title: String {
        if let button = mouseButton {
            let names = [2: " (wheel click)", 3: " (back)", 4: " (forward)"]
            return "Mouse button \(button)\(names[button] ?? "")"
        }
        let marks = [("control", "⌃"), ("option", "⌥"), ("shift", "⇧"), ("command", "⌘")]
        let held = Set((modifiers ?? []).map { $0.lowercased() })
        let name = key ?? "?"
        return marks.filter { held.contains($0.0) }.map(\.1).joined() + (name.count == 1 ? name.uppercased() : name.capitalized)
    }
}

/// What the person chose, kept in one file that can also be written by hand.
struct Config: Codable, Equatable {
    var triggers: [Trigger] = []
    /// "recent" or "space": how the wedges are ordered. Left out, it is "recent".
    var order: String?
    /// Where `hc` and `herdr-app` are, when they are not in one of the usual folders.
    var hc: String?
    var herdrApp: String?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        triggers = try c.decodeIfPresent([Trigger].self, forKey: .triggers) ?? []
        order = try c.decodeIfPresent(String.self, forKey: .order)
        hc = try c.decodeIfPresent(String.self, forKey: .hc)
        herdrApp = try c.decodeIfPresent(String.self, forKey: .herdrApp)
    }

    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/agent-wheel")
    static let file = folder.appendingPathComponent("config.json")

    /// The triggers that can be used, and a line about each one that can't.
    var usable: (buttons: Set<Int>, keys: [(code: UInt32, modifiers: UInt32)], problems: [String]) {
        var buttons: Set<Int> = [], keys: [(code: UInt32, modifiers: UInt32)] = [], problems: [String] = []
        for (i, trigger) in triggers.enumerated() {
            switch trigger.kind {
            case .success(.button(let n)): buttons.insert(n)
            case .success(.key(let code, let mask)):
                if !keys.contains(where: { $0.code == code && $0.modifiers == mask }) { keys.append((code, mask)) }
            case .failure(let problem): problems.append("trigger \(i + 1): \(problem.words)")
            }
        }
        return (buttons, keys, problems)
    }

    /// The saved choices. A missing file is an empty config; one that can't be read says why.
    static func load(from url: URL = Config.file) -> (config: Config, problem: String?) {
        guard let data = try? Data(contentsOf: url) else { return (Config(), nil) }
        do { return (try JSONDecoder().decode(Config.self, from: data), nil) }
        catch { return (Config(), "\(url.path) can't be read: \(error.localizedDescription)") }
    }

    func save(to url: URL = Config.file) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

/// The keys a shortcut can name, and the numbers macOS knows them by.
enum Keys {
    static let codes: [String: Int] = {
        var out: [String: Int] = [
            "space": kVK_Space, "return": kVK_Return, "tab": kVK_Tab, "escape": kVK_Escape, "delete": kVK_Delete,
            "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
            "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
            "`": kVK_ANSI_Grave, "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket,
            "]": kVK_ANSI_RightBracket, "\\": kVK_ANSI_Backslash, ";": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote,
            ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period, "/": kVK_ANSI_Slash,
        ]
        let letters = [kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_H,
                       kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P,
                       kVK_ANSI_Q, kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X,
                       kVK_ANSI_Y, kVK_ANSI_Z]
        for (i, code) in letters.enumerated() { out[String(UnicodeScalar(UInt8(97 + i)))] = code }
        let digits = [kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7,
                      kVK_ANSI_8, kVK_ANSI_9]
        for (i, code) in digits.enumerated() { out["\(i)"] = code }
        let function = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
                        kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        for (i, code) in function.enumerated() { out["f\(i + 1)"] = code }
        return out
    }()

    /// The name of a key by its number, for writing down one that was pressed.
    static let names: [Int: String] = Dictionary(codes.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })

    static let modifiers: [String: UInt32] = [
        "control": UInt32(controlKey), "option": UInt32(optionKey), "shift": UInt32(shiftKey), "command": UInt32(cmdKey),
    ]

    /// Keys that type nothing, so a shortcut may be one of them with nothing held.
    static let fineAlone: Set<String> = Set((1...20).map { "f\($0)" })
}
