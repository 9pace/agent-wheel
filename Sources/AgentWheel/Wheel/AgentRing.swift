import AppKit
import SwiftUI

/// Shows the agent ring around the pointer and tracks which agent is aimed at.
final class AgentRing {
    let model = RingModel()
    var onAim: (() -> Void)?
    var onChoose: ((AgentInfo) -> Void)?
    /// The person asked to pin or unpin the agent being aimed at.
    var onPin: ((AgentInfo) -> Void)?
    private var shown: [AgentInfo] = []    // what the wheel was last given to show
    /// The person picked one of the agent's offered answers (by index). What became of the
    /// answer comes back through `answered`.
    var onAnswer: ((AgentInfo, Int) -> Void)?
    /// The choice (counted from 0) of an answer that is still on its way to this agent, if one is.
    var answerOnItsWay: ((String) -> Int?)?
    /// The person wants to type their own answer; the point is where to put the text box (Cocoa screen coordinates).
    var onType: ((AgentInfo, CGPoint) -> Void)?
    /// The wheel has come up, or has been put away.
    var onOpenChange: ((Bool) -> Void)?
    private var lastQuestion = ""
    private var pointerOnWheel = false     // the pointer is over a wedge right now
    private var pointerOnBubble = false
    private var bubbleRound = false        // the bubble is round the wheel from its wedge, for want of room beyond it
    private var bubbleGap = CGFloat.infinity   // how far the pointer was from the bubble a moment ago
    private var nearing: Date?             // when the pointer last got closer to the bubble
    private var expandedFor: String?           // agent whose bubble is showing its whole question
    private var anchor: (x: CGFloat, bottom: CGFloat)?   // keeps the answer buttons still while it grows
    private var panel: WheelPanel?
    private var timer: Timer?
    private var centre = CGPoint.zero      // screen coordinates, top-left origin
    private var openedAt = Date()          // when the wheel came up, and so began taking the pointer
    private var sentAt: Date?              // when the answer that is on its way was picked
    private var leaveBy: Date?             // asked to close while it was: the wheel goes then at the latest
    private var afterLeaving: (() -> Void)?
    private let onScreen: Bool

    /// `onScreen` false keeps the wheel off the screen, for tests: it is laid out, aimed and
    /// answered from as usual, but no window comes up and the pointer is left alone.
    init(onScreen: Bool = true) {
        self.onScreen = onScreen
        model.glass = onScreen
    }

    var isOpen: Bool { timer != nil }
    /// The middle of the wheel, in screen points with the top left of the main screen at 0, 0.
    var centrePoint: CGPoint { centre }

    /// The side of the see-through window the wheel is drawn in, centred on the wheel. It has to
    /// reach past the widest thing beside the biggest wheel (a bubble with a choice's explanation
    /// next to it, or a bubble showing a whole long question) or that gets cut off at its edge.
    static let canvas: CGFloat = 2200

    /// How long after the wheel opens an answer can still be held back by what the pointer did
    /// before it opened: herdr-core's 3 seconds, and a little for the asking.
    static let quietWait: TimeInterval = 3.5

    /// The wheel's window: see-through, over everything, and never the active window.
    ///
    /// It takes the pointer for as long as it is up, on the whole canvas and not only where
    /// something is drawn. Left to pass through, every movement on the wheel also went to the
    /// window underneath. An agent's pane that reports pointer movement, as Claude Code's does,
    /// passes each one on as input, and herdr-core presses an answer's key only once the pane
    /// has had about 3 seconds without any. So answering the agent whose pane the wheel was
    /// opened over kept its own answer from going in for as long as the pointer moved.
    static func makePanel(showing model: RingModel) -> WheelPanel {
        let p = WheelPanel(contentRect: NSRect(x: 0, y: 0, width: canvas, height: canvas),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .popUpMenu
        // Said outright: a see-through window that is not told takes the pointer only where it is drawn on.
        p.ignoresMouseEvents = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.contentView = NSHostingView(rootView: RingView(model: model).frame(maxWidth: .infinity, maxHeight: .infinity))
        return p
    }

    func show(_ agents: [AgentInfo], herdr: HerdrStatus, appInstalled: Bool) {
        model.herdr = herdr
        model.canJump = appInstalled
        model.heldNotice = false
        model.highlighted = nil
        pointerOnWheel = false
        pointerOnBubble = false
        expandedFor = nil
        anchor = nil
        model.hoveredOption = nil
        showAnswer(for: nil)
        model.leaving = false
        leaveBy = nil
        afterLeaving = nil
        openedAt = Date()
        model.bubble = nil
        bubbleRound = false
        bubbleGap = .infinity
        nearing = nil
        model.active = true
        model.forgetCentre()
        model.unfolded = false
        if onScreen {
            let opened = UserDefaults.standard.integer(forKey: "wheelOpened")
            model.hints = opened < Self.hintsFor
            if opened < Self.hintsFor { UserDefaults.standard.set(opened + 1, forKey: "wheelOpened") }
        }
        foldSince = nil
        model.confirmed = false     // what is shown at first is what was last seen; `update` brings the present
        shown = agents
        model.layout(agents)
        let side = Self.canvas
        let mouse = NSEvent.mouseLocation
        var origin = CGPoint(x: mouse.x - side / 2, y: mouse.y - side / 2)
        // Keep the ring's busy middle on screen.
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            let v = screen.visibleFrame, margin: CGFloat = 300
            let cx = min(max(mouse.x, v.minX + margin), v.maxX - margin)
            let cy = min(max(mouse.y, v.minY + margin), v.maxY - margin)
            origin = CGPoint(x: cx - side / 2, y: cy - side / 2)
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        centre = CGPoint(x: origin.x + side / 2, y: primaryHeight - (origin.y + side / 2))
        placeCaption()

        if panel == nil, onScreen {
            let p = Self.makePanel(showing: model)
            // Clicks are picked up by the button tap before any window sees them. One that gets
            // this far, because the tap is not running, would otherwise be lost on the wheel.
            p.onClick = { [weak self] right in
                if right { self?.pinAimed() } else { self?.choose() }
            }
            panel = p
        }
        panel?.setFrameOrigin(origin)
        panel?.orderFrontRegardless()

        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.track() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        onOpenChange?(true)
        // The pointer starts on the hub, so the hub's agent is aimed at from the first moment:
        // if it is waiting on you, its question is there as the wheel appears.
        track()
    }

    /// New data arrived while the ring is open.
    func update(_ agents: [AgentInfo], herdr: HerdrStatus, appInstalled: Bool) {
        guard isOpen else { return }
        model.herdr = herdr
        model.canJump = appInstalled
        shown = agents
        model.layout(agents)
        model.confirmed = true
        placeCaption()
        placeBubble()
    }

    /// The set of pinned agents changed; rearrange an open wheel straight away.
    func setPinned(_ ids: Set<String>) {
        model.pinned = ids
        guard isOpen else { return }
        model.layout(shown)
        placeCaption()
        placeBubble()
    }

    /// A right-click: pin or unpin the wedge being aimed at and stay open. Anywhere else it is an ordinary click.
    /// How many times the wheel says what a click does before it stops.
    static let hintsFor = 5
    private var foldSince: Date?           // when the pointer came to rest on the idle agents' wedge
    /// How long the pointer rests on the idle agents' wedge before they are shown.
    static let unfoldAfter: TimeInterval = 0.45

    /// Give each idle agent its own wedge, for as long as the wheel stays open.
    func unfold() {
        guard !model.unfolded else { return }
        model.unfolded = true
        foldSince = nil
        model.highlighted = nil
        model.layout(shown)
        placeBubble()
    }

    func pinAimed() {
        if model.leaving { return }
        // On the hub a right-click puts the wheel away, the other half of a left-click opening its agent.
        if model.onHub { leave(); return }
        guard model.notice == nil, pointerOnWheel, model.highlighted != RingModel.foldID,
              let picked = model.slices.first(where: { $0.id == model.highlighted })?.agent else {
            choose()
            return
        }
        onPin?(picked)
    }

    // MARK: Answers on their way

    /// Show what is known of an answer to the agent now aimed at: none, or one that is still on
    /// its way. That may have been picked before the wheel was aimed here, or before it opened,
    /// and it still counts: another sent now would be pressed right after it.
    private func showAnswer(for id: String?) {
        let pending = id.flatMap { answerOnItsWay?($0) }
        model.sentOption = pending
        model.delivery = nil
        model.held = false
        sentAt = pending == nil ? nil : Date()
    }

    /// herdr-core has said what became of an answer that the wheel sent. Call it on the main thread.
    func answered(_ agent: AgentInfo, option: Int, _ outcome: AgentWatcher.Delivery) {
        // Only while that answer is still the one on show; the wheel may have been aimed elsewhere,
        // or closed and opened again, since it was picked.
        guard isOpen, model.highlighted == agent.id, model.sentOption == option, model.delivery == nil else { return }
        if outcome == .refused {
            // The answer before this one is still on its way, and is the one to show.
            showAnswer(for: agent.id)
            return
        }
        model.delivery = outcome
        model.held = false
        sentAt = nil
        // A wheel that was only waiting for this goes now, once there has been time to see it.
        if model.leaving { leaveBy = Date().addingTimeInterval(0.45) }
    }

    /// Put the wheel away because the person asked for that, then do `after` (open an agent, say).
    ///
    /// While an answer is on its way the wheel stays up until it has gone in. It is the wheel that
    /// keeps the pointer from the agent's pane, and herdr-core presses the key only once that pane
    /// has been left alone for about 3 seconds: put away at once, with the pointer then moving
    /// over the pane, the answer would be held back for as long as it moved. The wait is short,
    /// because the pane has been left alone since the wheel opened, and it has an end.
    private func leave(then after: (() -> Void)? = nil) {
        let onItsWay = model.sentOption != nil && model.delivery == nil
        guard isOpen, let until = Self.stayUntil(opened: openedAt, picked: onItsWay ? sentAt : nil) else {
            close()
            after?()
            return
        }
        leaveBy = until
        afterLeaving = after
        model.leaving = true
        model.hoveredOption = nil
    }

    /// Until when a wheel that has been asked to close stays up for an answer that is on its way,
    /// or nil to close at once. `picked` is when that answer was picked, nil when none is on its way.
    ///
    /// What can hold the answer back is what the pointer did over the pane before the wheel opened,
    /// so it is expected within `quietWait` of the wheel opening, or at once when that is already
    /// past. Whatever else holds it, the wheel does not wait beyond that.
    static func stayUntil(opened: Date, picked: Date?, now: Date = Date()) -> Date? {
        guard let picked else { return nil }
        let until = max(opened.addingTimeInterval(quietWait), picked.addingTimeInterval(1))
        return now < until ? until : nil
    }

    /// Put the wheel away because the person asked for that, with Escape or from outside.
    func dismiss() {
        if !model.leaving { leave() }
    }

    private func track() {
        // Asked to close while an answer was on its way: the wheel waits for that and nothing else,
        // wherever the pointer goes meanwhile.
        if model.leaving {
            if Date() >= (leaveBy ?? .distantPast) {
                let after = afterLeaving
                close()
                after?()
            }
            return
        }
        guard let m = CGEvent(source: nil)?.location else { return }
        let rel = CGSize(width: m.x - centre.x, height: m.y - centre.y)
        let r = hypot(rel.width, rel.height)

        // An answer that has been on its way for a while is being held back; the bubble says why.
        let held = model.sentOption != nil && model.delivery == nil
            && (sentAt.map { Date().timeIntervalSince($0) >= RingModel.heldAfter } ?? false)
        if held != model.held { model.held = held }

        // Is the pointer over the bubble, or one of its answer buttons?
        var option: Int?
        var overBubble = false
        if let b = model.bubble {
            let local = CGPoint(x: rel.width - b.offset.width + b.size.width / 2,
                                y: rel.height - b.offset.height + b.size.height / 2)
            overBubble = CGRect(origin: .zero, size: b.size).insetBy(dx: -45, dy: -45).contains(local)
            for i in 0..<b.optionCount where RingModel.optionRect(i, in: b).insetBy(dx: -3, dy: -4).contains(local) { option = i }
            // Is the pointer on its way to the bubble? See where the aim is changed, below.
            let gap = hypot(max(abs(local.x - b.size.width / 2) - b.size.width / 2, 0),
                            max(abs(local.y - b.size.height / 2) - b.size.height / 2, 0))
            if gap < bubbleGap - 0.5 { nearing = Date() }
            bubbleGap = gap
        } else {
            bubbleGap = .infinity
            nearing = nil
        }
        // Moving onto the bubble opens up the whole question. It grows upward from its bottom
        // edge so the answer buttons stay under the pointer.
        if let b = model.bubble, !b.expanded, let id = model.highlighted, expandedFor != id,
           let a = model.slices.first(where: { $0.id == id })?.agent, a.isLongQuestion {
            let local = CGPoint(x: rel.width - b.offset.width + b.size.width / 2,
                                y: rel.height - b.offset.height + b.size.height / 2)
            if CGRect(origin: .zero, size: b.size).insetBy(dx: -6, dy: -6).contains(local) {
                expandedFor = id
                anchor = (b.offset.width, b.offset.height + b.size.height / 2)
                placeBubble()
                return
            }
        }
        if option != model.hoveredOption {
            model.hoveredOption = option
            if option != nil { onAim?() }
        }
        pointerOnBubble = overBubble
        pointerOnWheel = r <= model.outerRadius + 22 && model.target(for: rel) != nil
        // A notice is small, so it lets go sooner than a wheel with bubbles around it.
        if !overBubble && r > (model.notice != nil ? 300 : model.outerRadius + 330) { leave(); return }

        // On the hub the pointer aims at the hub's agent.
        let onHub = model.notice == nil && model.centre != nil && RingModel.isOnHub(rel)
        if onHub != model.onHub {
            model.onHub = onHub
            placeBubble()       // a bubble that only a question earns on the hub may now show, or go
        }

        // Which wedge is aimed at only changes while the pointer is on the wheel itself,
        // so travelling out to the bubble keeps that agent selected.
        guard r <= model.outerRadius + 22, !overBubble || r <= model.outerRadius else { return }
        let aim = model.aim(at: rel)
        // A bubble that is round the wheel from its wedge is reached across other wedges. While
        // the pointer is getting closer to it, those are passed over and the question stays; a
        // pointer that stops on one of them, or turns away, aims at it as usual.
        if aim != model.highlighted, bubbleRound, model.bubble != nil,
           Self.passesOver(nearing: nearing) { return }
        // Resting on the idle agents' wedge shows them.
        if aim == RingModel.foldID {
            if let since = foldSince { if Date().timeIntervalSince(since) >= Self.unfoldAfter { unfold(); return } } else { foldSince = Date() }
        } else {
            foldSince = nil
        }
        if aim != model.highlighted {
            model.highlighted = aim
            showAnswer(for: aim)
            expandedFor = nil
            anchor = nil
            placeBubble()
            if aim != nil { onAim?() }
        }
    }

    /// How long a pointer that has stopped getting closer to a bubble still passes over the
    /// wedges on its way there.
    static let passingGrace: TimeInterval = 0.3

    /// Whether a pointer that last got closer to the bubble at `nearing` is still on its way there.
    static func passesOver(nearing: Date?, now: Date = Date()) -> Bool {
        guard let nearing else { return false }
        return now.timeIntervalSince(nearing) < passingGrace
    }

    /// Put the caption under the wheel, or over it where the screen ends too soon underneath.
    private func placeCaption() {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let here = CGPoint(x: centre.x, y: primaryHeight - centre.y)
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(here, $0.frame, false) }) else {
            model.captionAbove = false
            return
        }
        let bottom = primaryHeight - screen.visibleFrame.minY
        model.captionAbove = centre.y + model.captionReach + 40 > bottom
    }

    /// Put the bubble of an agent that is asking just outside its wedge, kept on screen and off the wheel.
    private func placeBubble() {
        // Only an agent that is waiting on you has a bubble: its question, and the answers to pick
        // from. What any other agent is about is written under the wheel (`RingModel.caption`).
        guard let s = model.slices.first(where: { $0.id == model.highlighted }), s.agent.hasSpeech, s.agent.needsYou else {
            model.bubble = nil
            bubbleRound = false
            return
        }
        if s.agent.message != lastQuestion {
            // A new question: start again from the preview.
            lastQuestion = s.agent.message
            showAnswer(for: s.id)
            expandedFor = nil
            anchor = nil
        }
        let expanded = expandedFor == s.id
        let metrics = RingModel.bubbleMetrics(for: s.agent, expanded: expanded)
        let size = metrics.size
        let dx = CGFloat(cos(s.mid)), dy = CGFloat(sin(s.mid))
        // The part of the screen the wheel is on that the bubble has to stay inside, from the wheel's centre.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let here = CGPoint(x: centre.x, y: primaryHeight - centre.y)
        var room: CGRect?
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(here, $0.frame, false) }) {
            let v = screen.visibleFrame
            room = CGRect(x: v.minX - centre.x + 10, y: primaryHeight - v.maxY - centre.y + 10, width: v.width - 20, height: v.height - 20)
        }
        var pos: CGPoint
        if expanded, let anchor {
            // Showing the whole question, it grows from where it was and stays under the pointer.
            pos = CGPoint(x: anchor.x, y: anchor.bottom - size.height / 2)
            if let room {
                let minX = room.minX + size.width / 2, maxX = room.maxX - size.width / 2
                let minY = room.minY + size.height / 2, maxY = room.maxY - size.height / 2
                if minX < maxX { pos.x = min(max(pos.x, minX), maxX) }
                if minY < maxY { pos.y = min(max(pos.y, minY), maxY) }
            }
        } else {
            let placed = RingModel.bubbleSpot(size: size, mid: s.mid, reach: s.reach, clearance: model.bubbleClearance, room: room)
            pos = placed.spot
            bubbleRound = placed.round
        }
        // The explanation card goes on whichever side of the bubble has room.
        var hintOnLeft = false
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(here, $0.frame, false) }) {
            hintOnLeft = centre.x + pos.x + size.width / 2 + 330 > screen.visibleFrame.maxX
        }
        // The tail points back at the middle of the wedge.
        let anchor = CGPoint(x: dx * (s.inner + s.outer) / 2, y: dy * (s.inner + s.outer) / 2)
        let vx = anchor.x - pos.x, vy = anchor.y - pos.y
        let len = max(1, hypot(vx, vy))
        model.bubble = RingModel.Bubble(offset: CGSize(width: pos.x, height: pos.y), size: size,
                                        toward: CGSize(width: vx / len, height: vy / len),
                                        textHeight: metrics.textHeight, optionCount: metrics.options, expanded: expanded,
                                        hintOnLeft: hintOnLeft)
    }

    /// Pick whatever is aimed at (or just close when nothing is).
    ///
    /// A click on the hub opens the hub's agent, so the latest agent, or the one asking for you,
    /// can be reached without moving the pointer. `fromTrigger` is a second press of the control
    /// that opened the wheel: on the hub that still closes it, as it always has, so the wheel can
    /// be glanced at and put away with the same button.
    func choose(fromTrigger: Bool = false) {
        // Already on its way out, waiting only for an answer to go in.
        if model.leaving { return }
        // A notice has nothing to pick: any click or tap just closes it.
        if model.notice != nil { close(); return }
        let picked = model.slices.first { $0.id == model.highlighted }?.agent
        // The wedge that stands for the idle agents opens them up; the wheel stays.
        if picked?.id == RingModel.foldID, pointerOnWheel || fromTrigger { unfold(); return }
        // On a wedge, or on the hub that stands for one.
        let onAgent = pointerOnWheel || (model.onHub && !fromTrigger)
        // On an answer button: send that answer and stay open for the next question.
        if let option = model.hoveredOption, let picked, picked.needsYou {
            // Not while an answer is on its way, nor before the question has been checked to be the current one.
            guard model.canAnswer else { return }
            if option >= picked.speech.options.count {
                // The free-text choice: swap the wheel for a text box where the bubble was.
                let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
                let b = model.bubble
                let spot = CGPoint(x: centre.x + (b?.offset.width ?? 0),
                                   y: primaryHeight - (centre.y + (b?.offset.height ?? 0) + (b?.size.height ?? 0) / 2 - 60))
                close()
                onType?(picked, spot)
                return
            }
            // Picked, and on its way. The button turns green only when `answered` says it went in.
            model.sentOption = option
            model.delivery = nil
            model.held = false
            sentAt = Date()
            onAnswer?(picked, option)
            return
        }
        // A click on the bubble itself (not on a button) does nothing.
        if pointerOnBubble && !onAgent { return }
        // Without the Herdr app there is nowhere to jump to; say so rather than closing on a click that did nothing.
        if onAgent, let picked, !model.canJump {
            Log.write("agents: can't jump to \(picked.id), the Herdr app is not installed")
            model.highlighted = nil
            model.bubble = nil
            model.hoveredOption = nil
            model.slices = []
            model.bands = []
            model.notice = .noApp
            model.heldNotice = true
            model.onHub = false
            pointerOnWheel = false
            pointerOnBubble = false
            return
        }
        // Only a click on a wedge or on the hub opens an agent; clicking anywhere else just dismisses the wheel.
        // Opening it brings its pane under the pointer, so that too waits for an answer on its way.
        let fromHub = model.onHub
        leave { [weak self] in
            guard onAgent, let picked else { return }
            if fromHub { Log.write("agents: opening \(picked.id) from the middle of the wheel") }
            self?.onChoose?(picked)
        }
    }

    /// Take the wheel off the screen now, whatever is on its way.
    func close() {
        let wasOpen = isOpen
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        model.active = false
        model.onHub = false
        model.leaving = false
        leaveBy = nil
        afterLeaving = nil
        if wasOpen { onOpenChange?(false) }
    }
}

/// The window the wheel is drawn in. A click normally never reaches it, because the button tap
/// picks clicks up before any window sees them; one that does is handed on to be acted on.
final class WheelPanel: NSPanel {
    var onClick: ((_ right: Bool) -> Void)?

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown: onClick?(false)
        case .rightMouseDown: onClick?(true)
        default: super.sendEvent(event)
        }
    }
}
