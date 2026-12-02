import AppKit
import SwiftUI

// MARK: - The ring

/// How the wedges are put in order around the wheel.
enum RingOrder: String, CaseIterable {
    case recent   // whoever was active last comes first
    case space    // by space name: every agent keeps its place, and a space's sessions sit together
}

final class RingModel: ObservableObject {
    /// One wedge of the wheel. Angles are radians, 0 pointing right, growing clockwise on screen.
    /// `start`, `end` and `outer` are its size at rest; a quiet agent's wedge rests smaller.
    struct Slice: Identifiable {
        let agent: AgentInfo
        let start: Double
        let end: Double
        let inner: CGFloat
        let outer: CGFloat
        /// 1 for an agent that was just active, down to 0 for one long quiet.
        var fresh = 1.0
        /// "5m ago", "3d ago"… for an agent that has gone quiet.
        var ago: String?
        /// "5m", "2h"… for how long a busy agent has been at its current turn.
        var busyFor: String?
        /// Pinned by the person: it stays near the front, at full size and colour.
        var pinned = false
        /// Another session of the same space is on the wheel but there is no band to say so,
        /// so the wedge also says what this session is about.
        var sibling = false
        /// How much each side and the rim grow while the wedge is pointed at, back to full size.
        var widen = 0.0
        var raise: CGFloat = 0
        /// The wedge on that side is another session of the same space.
        var joinsPrevious = false
        var joinsNext = false
        /// One or two words that tell this agent from the others; never cut short.
        var name = ""
        /// Which project it belongs to, counted from 0, for its color; nil for one in none.
        var project: Int?
        /// This wedge stands for the idle agents, and how many: pointing at it shows them.
        var folded = 0
        var id: String { agent.id }
        var mid: Double { (start + end) / 2 }
        var inFamily: Bool { joinsPrevious || joinsNext }
        /// The rim while pointed at.
        var reach: CGFloat { outer + raise }
    }

    /// The name of a space, written once over its sessions when several sit side by side.
    struct Band: Identifiable, Equatable {
        let id: String
        let name: String
        let start: Double
        let end: Double
        let radius: CGFloat      // at rest
        let members: [String]
        /// How far outside its wedges the middle of the band runs.
        static let lift: CGFloat = 14
    }

    /// What the wheel says in its middle when it has no agents to show.
    struct Notice: Equatable {
        var symbol: String
        var title: String
        var detail: String
        var tint = Color.secondary

        static let notInstalled = Notice(
            symbol: "shippingbox", title: "Herdr isn't installed",
            detail: "This wheel shows the coding agents you run with Herdr. Get it at herdr.dev.\nTo stop this tap, see the Agents page.")
        static let notRunning = Notice(
            symbol: "moon.zzz.fill", title: "herdr-core isn't running",
            detail: "It is installed but didn't answer. Start it with “hc\u{00A0}server\u{00A0}start” and your agents will appear here.",
            tint: Palette.accent)
        static let empty = Notice(
            symbol: "circle.dashed", title: "No agents found",
            detail: "herdr-core is running, but there are no coding agents in it right now.",
            tint: Color(red: 0.30, green: 0.80, blue: 0.47))
        static let noApp = Notice(
            symbol: "macwindow.badge.plus", title: "No Herdr app installed",
            detail: "Jumping to an agent needs the Herdr app from herdr.dev. Reading and answering here still work.",
            tint: Palette.accent)
    }

    @Published var slices: [Slice] = []
    @Published var bands: [Band] = []
    var order = RingOrder.recent
    /// The agents the person has pinned, by terminal address.
    var pinned: Set<String> = []
    @Published var notice: Notice?
    /// True until Herdr has answered for the first time; the hub says it is looking.
    @Published var looking = false
    /// False when the Herdr app is missing, so a wedge can't be jumped to.
    @Published var canJump = true
    var herdr = HerdrStatus.unknown
    /// A notice that stays until the wheel closes, whatever new data says.
    var heldNotice = false
    @Published var highlighted: String?
    /// The idle agents each have a wedge. Until then they share one, so that the agents with
    /// something going on have the wheel to themselves.
    @Published var unfolded = false
    /// The agent the person was on before the one they are on now, if that is known. With
    /// nobody waiting, the middle of the wheel stands for it: a click there goes back.
    var back: String?
    /// The middle stands for the agent to go back to, and not for one that is asking.
    @Published var centreIsBack = false
    /// Say in the middle what a click does. True for the first few openings.
    @Published var hints = false
    /// The id of the wedge that stands for the idle agents.
    static let foldID = "+idle"
    /// Fewer idle agents than this are shown as they are.
    static let foldFrom = 2
    /// The agent the hub in the middle stands for, so that it can be reached without moving the
    /// pointer, which rests on the hub as the wheel opens: the agent that most recently started
    /// waiting on you or, when nobody is, the one that was active last.
    @Published var centre: String?
    /// Whether the hub's agent was waiting when it was picked. See `layout`.
    private var centreWaiting = false
    /// The pointer is on the hub.
    @Published var onHub = false
    /// False while the wheel is off screen, so its animations stop costing anything.
    @Published var active = true
    /// Where the speech bubble for the highlighted agent sits, relative to the wheel's centre.
    @Published var bubble: Bubble?

    struct Bubble: Equatable {
        var offset: CGSize
        var size: CGSize
        var toward: CGSize     // unit vector from the bubble to the agent it belongs to
        var textHeight: CGFloat
        var optionCount: Int
        var expanded = false   // showing the whole question rather than a preview
        var hintOnLeft = false // which side of the bubble has room for a choice's explanation
    }

    /// The wheel is on the screen, so its cards can be glass: what is behind the window shows
    /// through them, blurred. In a picture or a test there is nothing behind to show.
    var glass = false

    /// What is written beside the wheel about the agent being pointed at.
    struct Caption: Equatable {
        var place: String      // the space it is in, and its tab
        var detail: String     // what it last said, or what the session is about
    }

    /// The caption sits above the wheel, because there is no room for it underneath.
    @Published var captionAbove = false
    /// How far from the wheel's centre the middle of the caption is.
    var captionReach: CGFloat { outerRadius + 66 }

    /// An agent that is not asking has nothing to answer, so pointing at it takes no bubble: only
    /// where it is and what it is about, written under the wheel. The wedge has room for a short
    /// name, and this is the whole of it.
    var caption: Caption? {
        guard notice == nil, !onHub, let s = slices.first(where: { $0.id == highlighted }),
              s.folded == 0, !s.agent.needsYou else { return nil }
        let a = s.agent
        let place = a.tab.isEmpty || a.tab == a.space ? a.space : "\(a.space)  ·  \(a.tab)"
        let said = a.speech.text
        let detail = said.isEmpty ? a.title : said
        if place.isEmpty && detail.isEmpty { return nil }
        return Caption(place: place, detail: detail == a.space ? "" : detail)
    }

    /// How far from the wheel's centre a bubble stays that could not go beyond its own wedge:
    /// clear of a wedge that is pointed at, and of the name of a space over it.
    var bubbleClearance: CGFloat { outerRadius + 62 }

    /// Where a bubble of this size goes, as an offset from the wheel's centre (y down), and
    /// whether that is round the wheel from its wedge.
    ///
    /// It goes just beyond its wedge. Where the screen ends before it would fit there, it used to
    /// be pushed back onto the wheel, under the wedge it belongs to, with the last answers
    /// covered. Now it goes round the wheel to the nearest place that has room for it, and its
    /// tail still points at its wedge. `room` is the part of the screen it has to stay on, from
    /// the wheel's centre; nil when that is not known.
    static func bubbleSpot(size: CGSize, mid: Double, reach: CGFloat, clearance: CGFloat, room: CGRect?)
        -> (spot: CGPoint, round: Bool) {
        func support(_ a: Double) -> CGFloat { abs(CGFloat(cos(a))) * size.width / 2 + abs(CGFloat(sin(a))) * size.height / 2 }
        func at(_ a: Double, _ t: CGFloat) -> CGPoint { CGPoint(x: CGFloat(cos(a)) * t, y: CGFloat(sin(a)) * t) }
        func kept(_ p: CGPoint) -> CGPoint {
            guard let room else { return p }
            var p = p
            let minX = room.minX + size.width / 2, maxX = room.maxX - size.width / 2
            let minY = room.minY + size.height / 2, maxY = room.maxY - size.height / 2
            if minX < maxX { p.x = min(max(p.x, minX), maxX) }
            if minY < maxY { p.y = min(max(p.y, minY), maxY) }
            return p
        }
        // How far the nearest point of the bubble is from the wheel's centre.
        func distance(_ p: CGPoint) -> CGFloat {
            hypot(max(abs(p.x) - size.width / 2, 0), max(abs(p.y) - size.height / 2, 0))
        }
        let straight = kept(at(mid, reach + 54 + support(mid)))
        if distance(straight) >= clearance - 0.5 { return (straight, false) }
        // Round the wheel a little at a time, to either side, as close to the wheel as it clears.
        for step in 1...36 {
            for side in [1.0, -1.0] {
                let a = mid + side * Double(step) * .pi / 36
                var near: CGFloat = 0, far = clearance + support(a)
                for _ in 0..<24 {
                    let t = (near + far) / 2
                    if distance(at(a, t)) >= clearance { far = t } else { near = t }
                }
                let p = kept(at(a, far))
                if distance(p) >= clearance - 0.5 { return (p, true) }
            }
        }
        // A screen too small for it anywhere: over the wheel, where it is at least drawn on top.
        return (straight, false)
    }

    /// Which answer button the pointer is over, and which one was picked.
    @Published var hoveredOption: Int?
    @Published var sentOption: Int?
    /// What became of the answer that was picked; nil while it is on its way. herdr-core presses
    /// the key only once the agent's terminal has been left alone for a few seconds, so an answer
    /// can be picked seconds before the agent gets it. The bubble says it was sent only once it was.
    @Published var delivery: AgentWatcher.Delivery?
    /// The answer has been on its way for long enough that herdr-core must be holding it back.
    @Published var held = false
    /// The wheel was asked to close while an answer was on its way; it goes once that is in.
    @Published var leaving = false
    /// The agents have been looked at since the wheel opened. Until then a question on show is
    /// the one last seen, which the agent may have moved on from, so it can be read but not
    /// answered: an answer is sent as a key press, and it must land on the question that is shown.
    @Published var confirmed = false
    /// An answer can be sent now: the question is the current one and no answer is on its way.
    /// Another sent while one is on its way would be pressed right after it, on whatever the
    /// agent asks next. One that could not be sent can be tried again.
    var canAnswer: Bool { confirmed && (sentOption == nil || delivery == .failed) }

    /// How long an answer is on its way before the bubble says that it is being held back.
    static let heldAfter: TimeInterval = 1.2

    /// How the button of one of the choices looks.
    enum ButtonState: Equatable {
        case resting
        /// Picked, and on its way: herdr-core has not pressed the key yet.
        case sending
        /// herdr-core pressed the key.
        case sent
        /// It could not be sent.
        case failed
    }

    func buttonState(_ option: Int) -> ButtonState {
        guard sentOption == option else { return .resting }
        switch delivery {
        case nil, .stillHeld, .refused: return .sending
        case .delivered: return .sent
        case .failed: return .failed
        }
    }

    /// What the bubble says about the answer that was picked, or nil when none was.
    var answerNote: String? {
        guard sentOption != nil else { return nil }
        switch delivery {
        case nil, .refused:
            if leaving { return "Sending… the wheel closes once it has gone in" }
            return held ? "herdr-core sends it once that terminal has been quiet for 3 s…" : "Sending…"
        case .delivered(let late):
            return late ? "Sent, but the agent had already moved on" : "Sent — waiting for the agent…"
        case .failed:
            return "Could not send it — click an answer to try again"
        case .stillHeld:
            return "Still held by herdr-core until that terminal is quiet"
        }
    }

    // Bubble layout, shared by drawing and hit-testing.
    static let bubbleWidth: CGFloat = 400
    static let pad: CGFloat = 16
    static let headerHeight: CGFloat = 16
    static let optionHeight: CGFloat = 44
    static let optionGap: CGFloat = 8
    static let hintHeight: CGFloat = 20

    static func bubbleMetrics(for a: AgentInfo, expanded: Bool = false) -> (size: CGSize, textHeight: CGFloat, options: Int) {
        let speech = a.speech(full: expanded)
        let body = speech.text.isEmpty ? a.title : speech.text
        // Measure the text the same way it will be drawn.
        let font = a.permission != nil
            ? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)   // a command is shown as typed
            : NSFont.systemFont(ofSize: 14)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 2
        let box = (body as NSString).boundingRect(
            with: CGSize(width: bubbleWidth - 2 * pad, height: 2000), options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font, .paragraphStyle: para])
        let textHeight = min(ceil(box.height) + 4, expanded ? 620 : 190)
        let n = a.needsYou ? speech.options.count + (a.typeOption != nil ? 1 : 0) : 0
        var h = pad + headerHeight + 6 + textHeight + pad
        if n > 0 { h += 12 + CGFloat(n) * optionHeight + CGFloat(n - 1) * optionGap + hintHeight }
        return (CGSize(width: bubbleWidth, height: h), textHeight, n)
    }

    /// An answer button's frame, measured from the bubble's top-left corner.
    static func optionRect(_ i: Int, in b: Bubble) -> CGRect {
        let top = pad + headerHeight + 6 + b.textHeight + 12
        return CGRect(x: pad, y: top + CGFloat(i) * (optionHeight + optionGap), width: b.size.width - 2 * pad, height: optionHeight)
    }

    var outerRadius: CGFloat = 250

    func layout(_ agents: [AgentInfo], now: Date = Date()) {
        if heldNotice { return }
        looking = herdr == .unknown && agents.isEmpty
        switch herdr {
        case .notInstalled: notice = .notInstalled
        case .notRunning: notice = .notRunning
        case .running: notice = agents.isEmpty ? .empty : nil
        case .unknown: notice = nil
        }
        // Without herdr-core there is nothing true to show, so don't leave old wedges up.
        let agents = (herdr == .notInstalled || herdr == .notRunning) ? [] : agents
        // Every agent gets a wedge, except that the idle ones share one until they are asked for.
        let idle = unfolded ? [] : agents.filter { $0.status == "idle" && !pinned.contains($0.id) && $0.id != back }
        // A wheel of nothing but idle agents shows them all: there is no one to make room for.
        let folding = idle.count >= Self.foldFrom && idle.count < agents.count
        let apart = folding ? agents.filter { a in !idle.contains { $0.id == a.id } } : agents
        var all = Self.arrange(apart, order: order, pinned: pinned)
        if folding { all.append(AgentInfo(id: Self.foldID, agent: "", status: "idle", space: "\(idle.count) idle", tab: "")) }
        outerRadius = all.count > 9 ? 300 : (all.count > 6 ? 275 : 250)
        guard !all.isEmpty else { slices = []; bands = []; highlighted = nil; centre = nil; centreIsBack = false; return }

        // The hub keeps its agent for as long as the wheel is open, so that a question being read
        // there is not swapped for a newer one. It moves on when that agent has gone, or when it
        // stops or starts waiting: answered, the next one that wants something takes its place.
        if let held = all.first(where: { $0.id == centre }), held.needsYou == centreWaiting {
            // still the one
        } else {
            let pick = Self.centreAgent(all.filter { $0.id != Self.foldID }, back: back)
            centre = pick?.id
            centreWaiting = pick?.needsYou ?? false
        }

        let goesBack = centre != nil && !centreWaiting
        if goesBack != centreIsBack { centreIsBack = goesBack }

        // Agents waiting on you get wider wedges that also reach further in, so they are the closest
        // targets. Busy ones are all one size. A quiet one starts at that size and slowly gets thinner
        // and shorter the longer it sits, down to half the height, unless it is pinned.
        let fresh = all.map { pinned.contains($0.id) || $0.id == Self.foldID ? 1 : $0.freshness(now: now) }
        let size = all.map { pinned.contains($0.id) || $0.id == Self.foldID ? 1 : $0.size(now: now) }
        // Only the by-space order puts a space's sessions together, so only there are they joined up.
        let grouped = order == .space
        let sessions = Dictionary(all.map { ($0.space, 1) }, uniquingKeysWith: +)
        let names = AgentNames.names(for: all)
        let projects = AgentNames.projects(for: all.filter { $0.id != Self.foldID }.map(\.space))
        let weights = zip(all, size).map { a, f in a.needsYou ? 1.45 : Self.quietWidth + (1 - Self.quietWidth) * f }
        let unit = min(2 * Double.pi / weights.reduce(0, +), 2 * Double.pi / 3.2)
        let spans = weights.map { $0 * unit }
        let used = spans.reduce(0, +)
        let full = used > 2 * Double.pi - 0.001
        let readable = Double(Self.readableWidth / (96 + (outerRadius - 96) * 0.54))
        // Start so the first wedge (or the whole group, when it doesn't fill the circle) is centred at the top.
        var angle = -Double.pi / 2 - (full ? spans[0] / 2 : used / 2)
        var result: [Slice] = []
        for (i, a) in all.enumerated() {
            let span = spans[i]
            var s = Slice(agent: a, start: angle, end: angle + span, inner: a.needsYou ? 60 : 96,
                          outer: a.needsYou ? outerRadius + 16 : outerRadius - (outerRadius - 96) * Self.quietDip * CGFloat(1 - size[i]))
            s.fresh = fresh[i]
            s.ago = a.ago(now: now)
            s.busyFor = a.busyFor(now: now)
            s.pinned = pinned.contains(a.id)
            s.name = names[a.id] ?? a.space
            s.project = projects[a.space]
            if a.id == Self.foldID { s.folded = idle.count; s.name = "+\(idle.count)" }
            // Pointed at, a wedge is as big as a busy one, and on a crowded wheel wide enough to read.
            s.widen = max(0, max(a.needsYou ? span : unit, readable) - span) / 2
            if !a.needsYou { s.raise = outerRadius - s.outer }
            s.joinsPrevious = grouped && i > 0 && all[i - 1].space == a.space
            s.joinsNext = grouped && i + 1 < all.count && all[i + 1].space == a.space
            s.sibling = !s.inFamily && (sessions[a.space] ?? 0) > 1
            result.append(s)
            angle += span
        }
        slices = result

        // One name over each run of sessions from the same space.
        var named: [Band] = []
        var i = 0
        while i < result.count {
            var j = i
            while result[j].joinsNext { j += 1 }
            if j > i {
                let run = result[i...j]
                named.append(Band(id: result[i].id, name: result[i].agent.space, start: result[i].start, end: result[j].end,
                                  radius: (run.map { $0.outer }.max() ?? outerRadius) + Band.lift, members: run.map { $0.id }))
            }
            i = j + 1
        }
        bands = named
        if let h = highlighted, !result.contains(where: { $0.id == h }) { highlighted = nil }
    }

    /// How much shorter the wedge that has been quiet the longest is than a busy one. A thin
    /// wedge's name runs along it, so it keeps most of its length to have room for the name.
    static let quietDip: CGFloat = 0.2
    /// The width of a wedge that has been quiet the longest, as a share of a busy one's.
    static let quietWidth = 0.45
    /// How wide a wedge is, where its label goes, once it is pointed at: room for a name.
    static let readableWidth: CGFloat = 140

    /// The order the agents go round the wheel in. Waiting agents lead, then pinned ones.
    static func arrange(_ agents: [AgentInfo], order: RingOrder, pinned: Set<String> = []) -> [AgentInfo] {
        func group(_ a: AgentInfo) -> Int { a.needsYou ? 0 : (pinned.contains(a.id) ? 1 : (a.status == "working" ? 2 : 3)) }
        func before(_ a: String, _ b: String) -> Bool? {
            let c = a.compare(b, options: [.caseInsensitive, .numeric])
            if c != .orderedSame { return c == .orderedAscending }
            return a == b ? nil : a < b
        }
        func byPlace(_ a: AgentInfo, _ b: AgentInfo) -> Bool { before(a.space, b.space) ?? before(a.tab, b.tab) ?? (a.id < b.id) }
        // Waiting, pinned, busy, then whoever went quiet last; an agent whose time isn't known goes after those.
        func moreRecent(_ a: AgentInfo, _ b: AgentInfo) -> Bool {
            let ga = group(a), gb = group(b)
            if ga != gb { return ga < gb }
            if ga == 1 { return byPlace(a, b) }   // pinned agents keep their places among themselves
            let ta = a.lastActive ?? .distantPast, tb = b.lastActive ?? .distantPast
            if ta != tb { return ta > tb }
            return (a.rank, a.space, a.tab, a.id) < (b.rank, b.space, b.tab, b.id)
        }
        let kept = agents.sorted(by: moreRecent)
        guard order == .space else { return kept }

        // A space with someone waiting or pinned comes first and brings its other sessions along.
        var lead: [String: Int] = [:]
        for a in kept { lead[a.space] = min(lead[a.space] ?? 2, min(group(a), 2)) }
        let bySpace = kept.sorted { a, b in
            let la = lead[a.space] ?? 2, lb = lead[b.space] ?? 2
            if la != lb { return la < lb }
            if let first = before(a.space, b.space) { return first }
            let ga = min(group(a), 2), gb = min(group(b), 2)
            if ga != gb { return ga < gb }
            return before(a.tab, b.tab) ?? (a.id < b.id)
        }
        return bySpace
    }

    /// The hub's radius. Nothing inside it is on a wedge.
    static let hubRadius: CGFloat = 46

    /// The agent the hub stands for among these: whoever most recently started waiting on you.
    /// With nobody waiting it is `back`, the agent the person was on before this one, so that a
    /// click in the middle goes back to it. With neither, the middle stands for no one.
    static func centreAgent(_ agents: [AgentInfo], back: String? = nil) -> AgentInfo? {
        if let asking = arrange(agents, order: .recent).first, asking.needsYou { return asking }
        return agents.first { $0.id == back }
    }

    /// Whether a point, as an offset from the centre, is on the hub.
    static func isOnHub(_ p: CGSize) -> Bool { hypot(p.width, p.height) <= hubRadius }

    /// What the pointer is aiming at: on the hub, the hub's agent; anywhere else, the wedge under it.
    func aim(at p: CGSize) -> String? {
        Self.isOnHub(p) ? centre : target(for: p)
    }

    /// Start afresh for a wheel that is opening: the hub picks its agent anew.
    func forgetCentre() {
        centre = nil
        onHub = false
    }

    /// The agent the pointer is aiming at, given its offset from the centre (y down). This goes by
    /// where each wedge rests: the one pointed at is drawn bigger and lies over its neighbours, but
    /// moving onto a neighbour's place picks the neighbour, so even a sliver can always be reached.
    func target(for p: CGSize) -> String? {
        guard !Self.isOnHub(p) else { return nil }
        let angle = atan2(Double(p.height), Double(p.width))
        for s in slices {
            var d = (angle - s.start).truncatingRemainder(dividingBy: 2 * .pi)
            if d < 0 { d += 2 * .pi }
            if d < s.end - s.start { return s.id }
        }
        return nil
    }
}
