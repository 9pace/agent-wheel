import AppKit
import SwiftUI

/// Developer aids: draw the wheel to a picture with made-up agents, so that no real session
/// ever ends up in one. Nothing here shows a window, takes a button or asks herdr-core anything.
enum DevFlags {
    /// Made-up agents: one asking a question, some working, some finished, some idle.
    static let sampleAgents: [AgentInfo] = {
        // Status, space, tab, what it is about, and how many minutes ago it was last active.
        let rows: [(String, String, String, String, Double)] = [
            ("blocked", "billing-api", "review", "Refund approval flow", 0),
            ("working", "web-app", "tests", "Fix the flaky checkout test", 0),
            ("done", "docs", "1", "Rewrite the install guide", 4),
            ("working", "search", "bench", "Benchmark the new index", 0),
            ("working", "billing-api", "migrate", "Drop the legacy orders table", 0),
            ("done", "infra", "deploy", "Roll out the cache change", 35),
            ("idle", "sandbox", "3", "", 600),
            ("idle", "notes", "1", "", 900),
        ]
        let terminals = rows.enumerated().map { i, r in
            ["address": "t\(i)", "agent": "claude-code", "status": r.0, "where": "\(r.1) / \(r.2)"]
        }
        var list = AgentWatcher.parse(try! JSONSerialization.data(withJSONObject: ["terminals": terminals]))
        let now = Date()
        list = list.map { a in
            var a = a
            if let i = Int(a.id.dropFirst()) {
                a.title = rows[i].3
                a.lastActive = now.addingTimeInterval(-rows[i].4 * 60)
            }
            a.seenKnown = true
            if a.id == "t3" { a.helpers = 2 }
            return a
        }
        if let i = list.firstIndex(where: { $0.id == "t0" }) {
            let dialog = AgentWatcher.parseDialog("""
            ❯ 1. Second approver (Recommended)
                 A second person confirms every refund over $500 before it is sent.
              2. Keep single step
                 No change. Fastest for customers.
              3. Decide per region
                 Each region picks its own rule.
              4. Type something.
            """)
            list[i].kind = "question"
            list[i].hints = dialog.hints
            list[i].typeOption = dialog.typeOption
            list[i].message = "answer: Should refunds over $500 need a second approver, or keep the single-step flow we have today? (Second approver (Recommended) · Keep single step · Decide per region)"
        }
        return list
    }()

    /// `--snapshot-ring <png>` with `--highlight N|none` (which wedge is aimed at, counted from 0),
    /// `--hover N` (an answer button under the pointer), `--sent N` (an answer that went in) and `--light`.
    @MainActor
    static func snapshotRing(to path: String, args: [String]) {
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        let model = RingModel()
        model.canJump = true
        model.confirmed = true
        model.herdr = .running(agents: sampleAgents.count)
        model.layout(sampleAgents)
        let pick = value("--highlight")
        let slice = pick == "none" ? nil : model.slices.dropFirst(Int(pick ?? "0") ?? 0).first
        model.highlighted = slice?.id
        // Only an agent that is asking has a bubble; any other has its caption under the wheel.
        if let s = slice, s.agent.needsYou {
            let m = RingModel.bubbleMetrics(for: s.agent, expanded: false)
            let spot = RingModel.bubbleSpot(size: m.size, mid: s.mid, reach: s.reach, clearance: model.bubbleClearance, room: nil).spot
            let dx = CGFloat(cos(s.mid)), dy = CGFloat(sin(s.mid))
            let vx = dx * (s.inner + s.outer) / 2 - spot.x, vy = dy * (s.inner + s.outer) / 2 - spot.y
            let far = max(1, hypot(vx, vy))
            model.bubble = RingModel.Bubble(offset: CGSize(width: spot.x, height: spot.y), size: m.size,
                                            toward: CGSize(width: vx / far, height: vy / far), textHeight: m.textHeight,
                                            optionCount: m.options, expanded: false)
            model.hoveredOption = value("--hover").flatMap { Int($0) }
            if let n = value("--sent").flatMap({ Int($0) }) {
                model.sentOption = n
                model.delivery = .delivered(late: false)
            }
        }
        let light = args.contains("--light")
        // Something like a desktop behind it, so the wheel is seen the way it is used.
        let backdrop = LinearGradient(colors: light ? [Color(red: 0.80, green: 0.86, blue: 0.95), Color(red: 0.93, green: 0.88, blue: 0.84)]
                                                    : [Color(red: 0.10, green: 0.13, blue: 0.24), Color(red: 0.24, green: 0.13, blue: 0.26)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
        let view = ZStack { backdrop; RingView(model: model) }
            .frame(width: RingView.side, height: RingView.side)
            .environment(\.colorScheme, light ? .light : .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
