import AppKit
import SwiftUI

/// `AgentWheel --demo [--light]`: the app as it always runs, set up to be recorded for the README.
///
/// It opens with Control-Option-Space and reads no config file. Its agents come from `DemoHerdr`,
/// it never brings the real Herdr app forward, and it puts a made-up desktop behind the wheel,
/// so the recording shows nothing of the Mac it was made on. It shows each key the driver
/// presses, as a screencast does, and does what that key does. It writes where the wheel's parts are on screen to
/// `wheel.json`, for the driver to aim at. What to record is written to `rect` (screen points) and `capture` (for ffmpeg).
enum DemoStage {
    static let on = CommandLine.arguments.contains("--demo")
    static let trigger = Trigger(key: "space", modifiers: ["control", "option"])
    /// A key the driver is about to press, to be shown on screen.
    static let pressed = Notification.Name("AgentWheel.demoPressed")
    /// The size of what is recorded, in points: all of the screen the wheel is shown on, but for
    /// the menu bar and Dock, so that whatever the wheel puts on the screen is in the recording.
    private(set) static var size = CGSize(width: 1512, height: 950)

    private static var backdrop: NSPanel?
    private static var timer: Timer?
    private static var lastWritten = Data()
    private static let keys = Keys()

    /// What the backdrop shows of a key press.
    final class Keys: ObservableObject {
        @Published var label: String?
        var hideAt = Date.distantPast
    }

    @MainActor
    static func start(wheel: WheelController) {
        guard let dir = DemoHerdr.folder else {
            Log.write("demo: \(DemoHerdr.folderKey) is not set")
            return
        }
        AgentWatcher.bringsHerdrForward = false
        let light = CommandLine.arguments.contains("--light")
        // The sharpest screen, and of those the biggest.
        guard let screen = NSScreen.screens.max(by: {
            ($0.backingScaleFactor, $0.visibleFrame.width * $0.visibleFrame.height)
                < ($1.backingScaleFactor, $1.visibleFrame.width * $1.visibleFrame.height)
        }) else { return }
        let frame = screen.visibleFrame.integral
        size = frame.size
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let top = primaryHeight - frame.maxY
        try? "\(Int(frame.minX)),\(Int(top)),\(Int(size.width)),\(Int(size.height))"
            .write(to: dir.appendingPathComponent("rect"), atomically: true, encoding: .utf8)
        // For ffmpeg: its "Capture screen N" counts the screens in the order macOS lists them,
        // and it is cropped in that screen's pixels.
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
           let index = ids.prefix(Int(count)).firstIndex(of: number) {
            let bounds = CGDisplayBounds(number), scale = screen.backingScaleFactor
            let px = { (v: CGFloat) in Int((v * scale).rounded()) }
            try? "\(index) \(px(size.width)):\(px(size.height)):\(px(frame.minX - bounds.minX)):\(px(top - bounds.minY))"
                .write(to: dir.appendingPathComponent("capture"), atomically: true, encoding: .utf8)
        }

        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.isOpaque = true
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: Desk(light: light, keys: keys).frame(width: size.width, height: size.height))
        p.orderFrontRegardless()
        backdrop = p

        // A key posted by another process never reaches a hot key, so the driver says which key
        // it pressed and the wheel does what that key does: the trigger, or Escape.
        DistributedNotificationCenter.default().addObserver(forName: pressed, object: nil, queue: .main) { note in
            guard let label = note.userInfo?["label"] as? String else { return }
            keys.label = label
            keys.hideAt = Date().addingTimeInterval(1.1)
            if note.userInfo?["key"] as? String == "escape" {
                Log.write("agents: wheel closed with Escape")
                wheel.ring.dismiss()
            } else {
                wheel.toggle()
            }
        }
        // What was seen last is shown the moment the wheel opens, so look once now.
        wheel.warm()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { _ in
            if keys.label != nil, Date() > keys.hideAt { keys.label = nil }
            write(wheel.ring, to: dir.appendingPathComponent("wheel.json"))
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        Log.write("demo: recording \(frame), \(light ? "light" : "dark") desk")
    }

    /// Where the wheel and its parts are, in screen points with the top left of the main screen at 0, 0.
    private static func write(_ ring: AgentRing, to url: URL) {
        let m = ring.model
        let c = ring.centrePoint
        var obj: [String: Any] = ["open": ring.isOpen, "centre": [c.x, c.y], "highlighted": m.highlighted ?? ""]
        obj["slices"] = m.slices.map { s -> [String: Any] in
            ["id": s.id, "status": s.agent.status, "unread": s.agent.unread, "mid": s.mid,
             "inner": Double(s.inner), "outer": Double(s.outer)]
        }
        if let b = m.bubble {
            obj["options"] = (0..<b.optionCount).map { i -> [Double] in
                let r = RingModel.optionRect(i, in: b)
                return [Double(c.x + b.offset.width - b.size.width / 2 + r.midX), Double(c.y + b.offset.height - b.size.height / 2 + r.midY)]
            }
        }
        obj["sent"] = m.sentOption.map { $0 as Any } ?? NSNull()
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]), data != lastWritten else { return }
        lastWritten = data
        try? data.write(to: url, options: .atomic)
    }

    /// A made-up desktop: a wallpaper and an editor window, with nothing in them that can be read.
    struct Desk: View {
        let light: Bool
        @ObservedObject var keys: Keys

        var body: some View {
            ZStack {
                LinearGradient(colors: light ? [Color(red: 0.78, green: 0.85, blue: 0.96), Color(red: 0.96, green: 0.86, blue: 0.80)]
                                             : [Color(red: 0.10, green: 0.12, blue: 0.22), Color(red: 0.24, green: 0.13, blue: 0.26)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                // Laid out in shares of the screen, so it looks the same on any.
                let w = DemoStage.size.width, h = DemoStage.size.height
                Circle().fill(Color(red: 0.98, green: 0.55, blue: 0.30).opacity(light ? 0.45 : 0.35))
                    .frame(width: w * 0.34).blur(radius: 100).offset(x: w * 0.29, y: -h * 0.24)
                Circle().fill(Color(red: 0.30, green: 0.55, blue: 1.0).opacity(0.40))
                    .frame(width: w * 0.38).blur(radius: 120).offset(x: -w * 0.31, y: h * 0.28)
                Circle().fill(Color(red: 0.62, green: 0.40, blue: 0.95).opacity(0.30))
                    .frame(width: w * 0.27).blur(radius: 100).offset(x: -w * 0.04, y: -h * 0.30)
                editor(lines: Self.code).frame(width: w * 0.45, height: h * 0.62).offset(x: -w * 0.19, y: -h * 0.04)
                editor(lines: Self.log).frame(width: w * 0.34, height: h * 0.50).offset(x: w * 0.27, y: h * 0.14)
                if let label = keys.label {
                    Text(label)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22).padding(.vertical, 12)
                        .background(Capsule().fill(Color.black.opacity(0.66)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1.5))
                        // Low on the left, away from the caption under the wheel.
                        .offset(x: -DemoStage.size.width / 2 + 140, y: DemoStage.size.height / 2 - 50)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: keys.label)
            .frame(width: DemoStage.size.width, height: DemoStage.size.height)
            .clipped()
        }

        /// Indent and the lengths of the words on each line; nothing in it means anything.
        static let code: [(Int, [Int])] = [
            (0, [6, 14, 3]), (1, [5, 9, 12]), (1, [7, 18]), (2, [4, 10, 6, 8]), (2, [12, 5]), (1, [3]), (0, []),
            (1, [8, 16, 4]), (2, [6, 6, 11]), (2, [14, 7]), (3, [5, 12, 9]), (3, [9, 4]), (2, [3]), (1, [3]), (0, []),
            (0, [6, 11, 3]), (1, [10, 8, 13]), (1, [4, 15]), (2, [7, 9]), (1, [3]), (0, []), (0, [8, 12]), (1, [6, 10, 5]),
        ]
        static let log: [(Int, [Int])] = [
            (0, [3, 18]), (0, [3, 11, 9]), (0, [3, 22]), (0, [3, 7, 14]), (0, []), (0, [5, 16, 6]), (1, [12, 8]),
            (1, [9, 15]), (1, [20]), (0, []), (0, [3, 13, 5]), (0, [3, 9, 17]), (0, [3, 24]), (0, [3, 6, 10]),
            (0, []), (0, [4, 19]), (1, [11, 7, 5]), (1, [16]),
        ]

        /// A window of code, drawn as bars of colour where the words would be.
        private func editor(lines: [(Int, [Int])]) -> some View {
            let ground = light ? Color(white: 0.98) : Color(red: 0.11, green: 0.12, blue: 0.15)
            let bar = light ? Color(white: 0.90) : Color(red: 0.16, green: 0.17, blue: 0.21)
            let inks: [Color] = light
                ? [Color(red: 0.62, green: 0.20, blue: 0.62), Color(red: 0.10, green: 0.42, blue: 0.80), Color(red: 0.20, green: 0.55, blue: 0.30), Color(white: 0.55)]
                : [Color(red: 0.80, green: 0.50, blue: 0.95), Color(red: 0.45, green: 0.70, blue: 1.0), Color(red: 0.55, green: 0.85, blue: 0.55), Color(white: 0.50)]
            return VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    ForEach(0..<3) { i in
                        Circle().fill([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.78, blue: 0.25)][i])
                            .frame(width: 12, height: 12)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14).frame(height: 36).background(bar)
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(lines.indices, id: \.self) { n in
                        HStack(spacing: 7) {
                            ForEach(lines[n].1.indices, id: \.self) { w in
                                Capsule().fill(inks[(n + w * 3) % inks.count].opacity(0.85))
                                    .frame(width: CGFloat(lines[n].1[w]) * 7.5, height: 9)
                            }
                        }
                        .padding(.leading, CGFloat(lines[n].0) * 28)
                        .frame(height: 13)
                    }
                }
                .padding(22)
                Spacer(minLength: 0)
            }
            .background(ground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 30, y: 14)
        }
    }
}
