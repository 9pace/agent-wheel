import AppKit
import ServiceManagement
import SwiftUI

/// What the setup panel shows and changes. The app keeps it up to date.
final class Setup: ObservableObject {
    @Published var config = Config()
    /// What is wrong right now, in words. Empty when all is well.
    @Published var problems: [String] = []
    /// What herdr-core said when the panel last looked.
    @Published var herdr = HerdrStatus.unknown
    /// Waiting for the press that becomes a new trigger.
    @Published var recording = false
    /// Why the last press could not be used.
    @Published var refused: String?
    @Published var startsAtLogin = false
    /// False for a build run straight from the build folder, which can't be a login item.
    let canStartAtLogin = Bundle.main.bundleIdentifier != nil

    /// Save a changed config; the app takes it up from the file.
    var save: (Config) -> Void = { _ in }

    func add(_ trigger: Trigger) {
        if case .failure(let problem) = trigger.kind {
            refused = "That can't be used: \(problem.words)."
            return
        }
        refused = nil
        recording = false
        guard !config.triggers.contains(trigger) else { return }
        var next = config
        next.triggers.append(trigger)
        save(next)
    }

    func remove(_ trigger: Trigger) {
        var next = config
        next.triggers.removeAll { $0 == trigger }
        save(next)
    }

    func setStartsAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { Log.write("login item change failed: \(error)") }
        startsAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// The trigger a key press stands for, or nil for a key that has no name here.
    static func trigger(keyCode: Int, flags: NSEvent.ModifierFlags) -> Trigger? {
        guard let name = Keys.names[keyCode] else { return nil }
        let held = [(NSEvent.ModifierFlags.control, "control"), (.option, "option"), (.shift, "shift"), (.command, "command")]
            .filter { flags.contains($0.0) }.map(\.1)
        return Trigger(key: name, modifiers: held.isEmpty ? nil : held)
    }
}

/// The one window the app has besides the wheel: which buttons and keys open the wheel, and
/// whatever stands in the way of that.
struct SetupView: View {
    @ObservedObject var setup: Setup

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Agent Wheel").font(.system(size: 17, weight: .semibold, design: .rounded))

            VStack(alignment: .leading, spacing: 6) {
                Text("OPENS THE WHEEL").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                if setup.config.triggers.isEmpty {
                    Text("Nothing yet.").font(.system(size: 13)).foregroundStyle(.secondary)
                }
                ForEach(Array(setup.config.triggers.enumerated()), id: \.offset) { _, trigger in
                    HStack {
                        Image(systemName: trigger.mouseButton != nil ? "computermouse" : "keyboard").frame(width: 18)
                        Text(trigger.title).font(.system(size: 13))
                        Spacer()
                        Button { setup.remove(trigger) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help("Remove")
                    }
                }
                if setup.recording {
                    HStack {
                        Text("Point here and press the mouse button, or press the keys.")
                            .font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Cancel") { setup.recording = false; setup.refused = nil }.controlSize(.small)
                    }
                } else {
                    Button("Add a button or shortcut…") { setup.recording = true; setup.refused = nil }.controlSize(.small)
                }
                if let refused = setup.refused {
                    Text(refused).font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                Text("A button works on every mouse that has it, and stops doing what it did before.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("STATUS").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                line(setup.herdr.isRunning, "herdr-core: \(setup.herdr.summary)")
                ForEach(setup.problems, id: \.self) { line(false, $0.prefix(1).uppercased() + $0.dropFirst() + ".") }
                if setup.problems.contains(App.needsAccessibility) {
                    Button("Open Accessibility settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }.controlSize(.small)
                }
            }

            HStack {
                Button { setup.setStartsAtLogin(!setup.startsAtLogin) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: setup.startsAtLogin ? "checkmark.square.fill" : "square")
                        Text("Start at login")
                    }.font(.system(size: 12))
                }
                .buttonStyle(.plain).disabled(!setup.canStartAtLogin)
                .foregroundStyle(setup.canStartAtLogin ? .primary : .secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.controlSize(.small)
            }
        }
        .padding(18)
        .frame(width: 360)
    }

    private func line(_ ok: Bool, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? Color.green : Color.orange).font(.system(size: 11))
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Shows the setup panel and listens for the press that becomes a trigger.
final class SetupPanel: NSObject, NSWindowDelegate {
    let setup: Setup
    private var window: NSWindow?
    private var monitor: Any?

    init(setup: Setup) { self.setup = setup }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Agent Wheel"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.isMovableByWindowBackground = true
            // The same glass the wheel is made of.
            let glass = NSVisualEffectView()
            glass.material = .hudWindow
            glass.blendingMode = .behindWindow
            glass.state = .active
            let host = NSHostingView(rootView: SetupView(setup: setup))
            host.translatesAutoresizingMaskIntoConstraints = false
            glass.addSubview(host)
            NSLayoutConstraint.activate([
                host.topAnchor.constraint(equalTo: glass.topAnchor), host.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
                host.leadingAnchor.constraint(equalTo: glass.leadingAnchor), host.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            ])
            w.contentView = glass
            w.delegate = self
            w.center()
            window = w
        }
        setup.startsAtLogin = setup.canStartAtLogin && SMAppService.mainApp.status == .enabled
        look()
        listen()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    var isShown: Bool { window?.isVisible ?? false }

    func windowWillClose(_ notification: Notification) {
        setup.recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Ask herdr-core how it is, once, for the status line.
    private func look() {
        DispatchQueue.global(qos: .userInitiated).async { [setup] in
            let status = AgentWatcher.look(details: .none).status
            DispatchQueue.main.async { setup.herdr = status }
        }
    }

    /// While the panel is the window in front, a press reaches it without any permission.
    private func listen() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .otherMouseDown]) { [weak self] event in
            guard let self, self.setup.recording else { return event }
            if event.type == .otherMouseDown {
                self.setup.add(Trigger(mouseButton: event.buttonNumber))
                return nil
            }
            let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
            if event.keyCode == 53 && flags.isEmpty {       // Escape gives up
                self.setup.recording = false
                self.setup.refused = nil
                return nil
            }
            if let trigger = Setup.trigger(keyCode: Int(event.keyCode), flags: flags) { self.setup.add(trigger) }
            else { self.setup.refused = "That key has no name here. Pick another, or write it in the config file." }
            return nil
        }
    }
}
