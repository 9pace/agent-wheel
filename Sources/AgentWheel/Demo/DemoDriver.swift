import AppKit

/// `AgentWheel --demo-drive`: works a wheel started with `--demo` the way a person would, with
/// real pointer moves and clicks, while the screen is recorded. It finds the wedges
/// and answers where the wheel says they are in `wheel.json`. Posting events needs the
/// Accessibility permission of whatever runs it (the terminal).
enum DemoDriver {
    struct Wheel {
        var open = false
        var centre = CGPoint.zero
        var slices: [(id: String, status: String, unread: Bool, mid: Double, inner: Double, outer: Double)] = []
        var options: [CGPoint] = []
        var sent: Int?
    }

    static var dir: URL!
    static var pointer = CGPoint.zero

    static func run() -> Int32 {
        guard let folder = DemoHerdr.folder,
              let rect = try? String(contentsOf: folder.appendingPathComponent("rect"), encoding: .utf8)
                .split(separator: ",").compactMap({ Double($0) }), rect.count == 4 else {
            print("demo-drive: no recording area; start AgentWheel --demo with \(DemoHerdr.folderKey) set first")
            return 1
        }
        guard CGPreflightPostEventAccess() else {
            print("demo-drive: this terminal may not post events; allow it in System Settings, Privacy & Security, Accessibility")
            return 1
        }
        dir = folder
        let began = Date()
        let origin = CGPoint(x: rect[0], y: rect[1])
        // The wheel opens in the middle of what is recorded; the pointer rests below and left of it.
        let spot = CGPoint(x: (origin.x + rect[2] / 2).rounded(), y: (origin.y + rect[3] / 2).rounded())
        let rest = CGPoint(x: spot.x - 220, y: spot.y + min(300, rect[3] / 2 - 60))

        // Start with the pointer resting on the desk, and give the recording a moment.
        warp(rest)
        pause(0.6)
        move(to: spot, in: 0.6)
        pause(0.2)
        press("trigger", label: "⌃⌥Space")
        wait("the wheel to open") { $0.open }
        // The one asking is in the middle, with its question up. Pass a busy one first.
        pause(1.1)
        aim(at: "t3", in: 0.5)
        pause(1.1)
        aim(at: "t0", in: 0.5)
        wait("the question") { !$0.options.isEmpty }
        pause(0.7)
        let answer = wheel().options[0]
        move(to: answer, in: 0.5)
        pause(1.0)
        click()
        // Come back toward the wheel, as a hand does. Once the answer is in, the agent no longer
        // asks and its bubble goes; a pointer left out where it was would put the wheel away.
        pause(0.15)
        let c = wheel().centre, dx = answer.x - c.x, dy = answer.y - c.y, far = max(1, hypot(dx, dy))
        let back = min(far, 440)
        move(to: CGPoint(x: c.x + dx / far * back, y: c.y + dy / far * back), in: 0.3)
        wait("the answer to go in") { w in !w.slices.contains { $0.id == "t0" && $0.status == "blocked" } }
        pause(0.7)
        // Meanwhile an agent finishes: it glows until it has been looked at.
        betweenLooks()
        DemoHerdr.touch(dir.appendingPathComponent("finished-t1"))
        wait("t1 to finish") { w in w.slices.contains { $0.id == "t1" && $0.unread } }
        pause(0.8)
        aim(at: "t1", in: 0.5)
        pause(1.0)
        click()
        wait("the wheel to close") { !$0.open }
        // Herdr would come forward on that agent. Open again: it has been seen, so it no longer
        // glows, while the one nobody has opened yet still does.
        pause(0.4)
        move(to: spot, in: 0.4)
        pause(0.1)
        press("trigger", label: "⌃⌥Space")
        wait("the wheel to open") { $0.open }
        pause(0.6)
        aim(at: "t1", in: 0.5)
        pause(1.1)
        aim(at: "t2", in: 0.45)
        pause(1.0)
        press("escape", label: "esc")
        wait("the wheel to close") { !$0.open }
        move(to: rest, in: 0.6)
        pause(0.5)
        // How long it all took, to cut the recording to.
        try? String(format: "%.2f", Date().timeIntervalSince(began)).write(to: dir.appendingPathComponent("length"), atomically: true, encoding: .utf8)
        return 0
    }

    static func wheel() -> Wheel {
        var w = Wheel()
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("wheel.json")),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return w }
        w.open = obj["open"] as? Bool ?? false
        if let c = obj["centre"] as? [Double], c.count == 2 { w.centre = CGPoint(x: c[0], y: c[1]) }
        w.slices = (obj["slices"] as? [[String: Any]] ?? []).map {
            ($0["id"] as? String ?? "", $0["status"] as? String ?? "", $0["unread"] as? Bool ?? false,
             $0["mid"] as? Double ?? 0, $0["inner"] as? Double ?? 0, $0["outer"] as? Double ?? 0)
        }
        w.options = (obj["options"] as? [[Double]] ?? []).filter { $0.count == 2 }.map { CGPoint(x: $0[0], y: $0[1]) }
        w.sent = obj["sent"] as? Int
        return w
    }

    /// Move to the middle of an agent's wedge, wherever it is now.
    static func aim(at id: String, in seconds: Double) {
        let w = wheel()
        guard let s = w.slices.first(where: { $0.id == id }) else {
            print("demo-drive: \(id) has no wedge")
            return
        }
        let r = (s.inner + s.outer) / 2 + 10
        move(to: CGPoint(x: w.centre.x + cos(s.mid) * r, y: w.centre.y + sin(s.mid) * r), in: seconds)
    }

    static func wait(_ what: String, timeout: Double = 6, until ok: (Wheel) -> Bool) {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if ok(wheel()) { return }
            usleep(30_000)
        }
        print("demo-drive: gave up waiting for \(what)")
    }

    /// Wait until the wheel has just looked at the agents. A change made in the middle of a look
    /// would be half seen: listed one way, and read in detail the other.
    static func betweenLooks() {
        let url = dir.appendingPathComponent("looked")
        func last() -> Date? { (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date }
        let before = last()
        wait("the wheel to look") { _ in last() != before }
        pause(0.3)
    }

    static func pause(_ seconds: Double) { usleep(UInt32(seconds * 1_000_000)) }

    static func warp(_ p: CGPoint) {
        CGWarpMouseCursorPosition(p)
        pointer = p
        post(.mouseMoved, at: p)
    }

    /// Glide there as a hand does: quick in the middle, slow at either end, on a slight curve.
    static func move(to p: CGPoint, in seconds: Double) {
        let from = pointer, steps = max(2, Int(seconds * 120))
        let bend = CGPoint(x: -(p.y - from.y) * 0.08, y: (p.x - from.x) * 0.08)
        for i in 1...steps {
            let x = Double(i) / Double(steps)
            let k = x * x * (3 - 2 * x)
            let arc = 4 * k * (1 - k)
            let q = CGPoint(x: from.x + (p.x - from.x) * k + bend.x * arc, y: from.y + (p.y - from.y) * k + bend.y * arc)
            post(.mouseMoved, at: q)
            pointer = q
            usleep(UInt32(seconds / Double(steps) * 1_000_000))
        }
    }

    static func click() {
        post(.leftMouseDown, at: pointer)
        usleep(90_000)
        post(.leftMouseUp, at: pointer)
    }

    /// Press the trigger or Escape. A hot key never hears a key that another process posts, so
    /// the wheel is told which key it was, and shows it.
    static func press(_ key: String, label: String) {
        DistributedNotificationCenter.default().postNotificationName(DemoStage.pressed, object: nil,
                                                                     userInfo: ["label": label, "key": key], deliverImmediately: true)
    }

    private static func post(_ type: CGEventType, at p: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    }
}
