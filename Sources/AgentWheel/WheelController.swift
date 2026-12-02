import AppKit

/// Ties the wheel to the agents: opens it, keeps it fresh while it is up, and carries what is
/// picked on it to herdr-core and the Herdr app. Nothing is asked of herdr-core between uses.
final class WheelController {
    let agents = AgentWatcher()
    let ring = AgentRing()
    let replyBox = ReplyBox()
    private let hotKeys: HotKeys
    /// The agent in front in the Herdr app, and the one that was in front before it.
    private var fronts = FrontHistory()
    private var timer: Timer?
    private var fetching = false
    private var escape: UInt32?
    var order = RingOrder.recent
    /// Agents kept near the front of the wheel at full size, by terminal address.
    private(set) var pinned = Set(UserDefaults.standard.stringArray(forKey: "pinnedAgents") ?? []) {
        didSet {
            UserDefaults.standard.set(pinned.sorted(), forKey: "pinnedAgents")
            ring.setPinned(pinned)
        }
    }

    init(hotKeys: HotKeys) { self.hotKeys = hotKeys }

    func start() {
        // While the wheel is up, Escape puts it away, and the app in front never hears of it.
        ring.onOpenChange = { [weak self] open in
            guard let self else { return }
            if let id = self.escape { self.hotKeys.unregister(id); self.escape = nil }
            if open {
                self.escape = self.hotKeys.register(code: 53, modifiers: 0) { [weak self] in
                    Log.write("agents: wheel closed with Escape")
                    self?.ring.dismiss()
                }
            } else {
                self.timer?.invalidate()
                self.timer = nil
            }
        }
        ring.onChoose = { [weak self] agent in
            self?.fronts.note(agent.id)
            self?.agents.focus(agent)
        }
        ring.onPin = { [weak self] agent in
            guard let self else { return }
            if self.pinned.contains(agent.id) { self.pinned.remove(agent.id) } else { self.pinned.insert(agent.id) }
            Log.write("agents: \(self.pinned.contains(agent.id) ? "pinned" : "unpinned") \(agent.id) (\(agent.space) / \(agent.tab))")
        }
        ring.onType = { [weak self] agent, spot in
            guard let self else { return }
            self.replyBox.show(for: agent, at: spot) { text in self.agents.answer(agent, typed: text) }
        }
        // An answer picked earlier may still be on its way to an agent; the wheel shows that it is.
        ring.answerOnItsWay = { [weak self] id in self?.agents.answering[id] }
        ring.onAnswer = { [weak self] agent, option in
            guard let self else { return }
            self.agents.answer(agent, option: option) { outcome in
                // Only now is it known whether the agent got it: herdr-core may hold a key back.
                self.ring.answered(agent, option: option, outcome)
                guard case .delivered = outcome else { return }
                // The agent may ask its next question; refresh so it can be answered straight away.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if self.ring.isOpen { self.refresh() }
                }
            }
        }
    }

    /// A trigger was pressed: open the wheel at the pointer, or pick from it if it is already open.
    func toggle() {
        if ring.isOpen { ring.choose(fromTrigger: true) } else { open() }
    }

    private func open() {
        ring.model.order = order
        ring.model.pinned = pinned
        // Which agent is in front may have changed in Herdr itself since the wheel was last up.
        fronts.note(AgentWatcher.frontTerminal())
        ring.model.back = fronts.back
        // What was seen last time is shown at once; the look that follows brings the present.
        ring.show(agents.latest, herdr: agents.status, appInstalled: agents.appInstalled)
        refresh()
        timer?.invalidate()
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] timer in
            guard let self, self.ring.isOpen else { timer.invalidate(); return }
            self.refresh()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func refresh() {
        guard !fetching else { return }
        fetching = true
        agents.fetch(details: .all) { [weak self] list in
            guard let self else { return }
            self.fetching = false
            self.ring.update(list, herdr: self.agents.status, appInstalled: self.agents.appInstalled)
        }
    }

    /// Look at the agents once, so the wheel has them the first time it opens. Only a demo does
    /// this: otherwise nothing is asked of herdr-core between uses.
    func warm() { agents.fetch(details: .all) { _ in } }

    func shutdown() { ring.close() }
}
