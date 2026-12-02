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
        let pick = value("--highlight")
        let pose = Pose(highlight: pick == "none" ? nil : Int(pick ?? "0") ?? 0,
                        hover: value("--hover").flatMap { Int($0) }, sent: value("--sent").flatMap { Int($0) })
        let light = args.contains("--light")
        let view = ZStack { backdrop(light: light); RingView(model: model(pose)) }
            .frame(width: RingView.side, height: RingView.side)
            .environment(\.colorScheme, light ? .light : .dark)
        guard let image = render(view) else { return }
        write(image, to: path)
    }

    /// What the wheel is showing: the wedge aimed at, the answer under the pointer, the answer sent.
    struct Pose: Hashable {
        var highlight: Int?
        var hover: Int? = nil
        var sent: Int? = nil
    }

    @MainActor
    static func model(_ pose: Pose) -> RingModel {
        let model = RingModel()
        model.canJump = true
        model.confirmed = true
        model.herdr = .running(agents: sampleAgents.count)
        model.layout(sampleAgents)
        let slice = pose.highlight.flatMap { model.slices.dropFirst($0).first }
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
            model.hoveredOption = pose.hover
            if let n = pose.sent {
                model.sentOption = n
                model.delivery = .delivered(late: false)
            }
        }
        return model
    }

    /// Something like a desktop behind the wheel, so it is seen the way it is used.
    static func backdrop(light: Bool) -> some View {
        LinearGradient(colors: light ? [Color(red: 0.80, green: 0.86, blue: 0.95), Color(red: 0.93, green: 0.88, blue: 0.84)]
                                     : [Color(red: 0.11, green: 0.13, blue: 0.19), Color(red: 0.19, green: 0.15, blue: 0.22)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// `--demo-frames <dir>` (and `--light`): the frames of the GIF in the README, 20 a second.
    /// The pointer comes in, a mouse button opens the wheel, the aim passes a working agent and stops
    /// on the one that asks, an answer is clicked, and Escape closes the wheel. The wheel's own
    /// animations do not run off screen, so a change of pose is a short cross-fade.
    @MainActor
    static func demoFrames(to dir: String, args: [String]) {
        let light = args.contains("--light")
        let side = RingView.side, fps = 20.0
        let centre = CGPoint(x: side / 2, y: side / 2)
        func scene<V: View>(_ v: V) -> CGImage? {
            render(v.frame(width: side, height: side).environment(\.colorScheme, light ? .light : .dark))
        }

        // The poses, in the order they are shown, and when each one starts.
        let review = 0, search = 2, firstAnswer = 0
        let poses: [(at: Double, pose: Pose?)] = [
            (0, nil),
            (1.95, Pose(highlight: search)),
            (3.5, Pose(highlight: review)),
            (5.6, Pose(highlight: review, hover: firstAnswer)),
            (6.25, Pose(highlight: review, hover: firstAnswer, sent: firstAnswer)),
        ]
        var images: [Pose?: CGImage] = [:]
        for (_, p) in poses where images[p] == nil {
            images[p] = scene(ZStack { if let p { RingView(model: model(p)) } else { RingView(model: model(Pose(highlight: nil))) } })
        }
        guard let ground = scene(backdrop(light: light)) else { return }

        // Where the pointer is, in the wheel's points (top left is 0, 0). The wheel opens under it.
        let rest = CGPoint(x: 520, y: 930)
        let path: [(at: Double, to: CGPoint)] = [
            (0.1, rest), (0.75, centre),
            (1.6, centre), (2.2, CGPoint(x: 928, y: 802)),
            (3.2, CGPoint(x: 928, y: 802)), (3.9, CGPoint(x: 765, y: 442)),
            (5.15, CGPoint(x: 765, y: 442)), (5.8, CGPoint(x: 828, y: 150)),
            (7.95, CGPoint(x: 828, y: 150)), (8.8, rest),
        ]
        let opened = 0.9, closed = 7.75, click = 6.2, length = 9.2
        let presses: [(from: Double, to: Double, label: String, symbol: String?)] = [
            (0.75, 2.0, "Forward button", "computermouse.fill"),
            (7.55, 8.5, "esc", nil),
        ]
        var pressImages: [String: CGImage] = [:]
        for p in presses {
            let pill = HStack(spacing: 10) {
                if let s = p.symbol { Image(systemName: s).font(.system(size: 20, weight: .medium)) }
                Text(p.label).font(.system(size: 22, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22).padding(.vertical, 12)
            .background(Capsule().fill(Color.black.opacity(0.62)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1.5))
            pressImages[p.label] = render(pill.environment(\.colorScheme, .dark), scale: 1)
        }
        // The arrow pointer, drawn: the system's own picture of it is not there off screen.
        // Its tip is at 0, 0, and it points up and to the left.
        let arrow: [CGPoint] = [(0, 0), (0, 17), (4.2, 13.2), (7, 19.6), (9.6, 18.5), (6.9, 12.3), (12.4, 12.3)]
            .map { CGPoint(x: $0.0, y: $0.1) }
        let pointerScale = 1.7

        func ease(_ x: Double) -> Double { let x = min(1, max(0, x)); return x * x * (3 - 2 * x) }
        func cg(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: side - p.y) }

        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let fade = 0.15
        for n in 0..<Int(length * fps) {
            let t = Double(n) / fps
            guard let ctx = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            let all = CGRect(x: 0, y: 0, width: side, height: side)
            ctx.draw(ground, in: all)

            // The wheel: opening, open, or closing, cross-fading from one pose to the next.
            let shown = t < closed ? ease((t - opened) / 0.22) : 1 - ease((t - closed) / 0.2)
            if shown > 0 {
                let i = poses.lastIndex { $0.at <= t } ?? 0
                let mix = i > 0 ? ease((t - poses[i].at) / fade) : 1
                ctx.saveGState()
                ctx.setAlpha(shown)
                ctx.translateBy(x: centre.x, y: centre.y)
                let grow = 0.9 + 0.1 * shown
                ctx.scaleBy(x: grow, y: grow)
                ctx.translateBy(x: -centre.x, y: -centre.y)
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                if mix < 1, let before = images[poses[i - 1].pose] {
                    ctx.setAlpha(1 - mix)
                    ctx.draw(before, in: all)
                    ctx.setBlendMode(.plusLighter)
                }
                if let now = images[poses[i].pose] {
                    ctx.setAlpha(mix)
                    ctx.draw(now, in: all)
                }
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }

            // What was pressed, as a screencast shows it.
            for p in presses {
                let a = min(ease((t - p.from) / 0.15), 1 - ease((t - p.to) / 0.25))
                guard a > 0, let img = pressImages[p.label] else { continue }
                ctx.saveGState()
                ctx.setAlpha(a)
                let w = CGFloat(img.width), h = CGFloat(img.height)
                ctx.draw(img, in: CGRect(x: centre.x - w / 2, y: side - 1052 - h / 2, width: w, height: h))
                ctx.restoreGState()
            }

            // The pointer, which sinks a little while the click is down.
            var at = path[0].to
            for (a, b) in zip(path, path.dropFirst()) where t >= a.at {
                let k = ease((t - a.at) / (b.at - a.at))
                at = CGPoint(x: a.to.x + (b.to.x - a.to.x) * k, y: a.to.y + (b.to.y - a.to.y) * k)
            }
            let press = t >= click && t < click + 0.16 ? 0.86 : 1.0
            let k = pointerScale * press, tip = cg(at)
            let outline = CGMutablePath()
            outline.addLines(between: arrow.map { CGPoint(x: tip.x + $0.x * k, y: tip.y - $0.y * k) })
            outline.closeSubpath()
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 4, color: CGColor(gray: 0, alpha: 0.45))
            ctx.addPath(outline)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
            ctx.setLineWidth(1.6 * k)
            ctx.setLineJoin(.round)
            ctx.strokePath()
            ctx.restoreGState()
            ctx.addPath(outline)
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.fillPath()

            guard let frame = ctx.makeImage() else { return }
            write(frame, to: (dir as NSString).appendingPathComponent(String(format: "f%04d.png", n)))
        }
    }

    @MainActor
    static func render<V: View>(_ view: V, scale: CGFloat = 1) -> CGImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.cgImage
    }

    static func write(_ image: CGImage, to path: String) {
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
