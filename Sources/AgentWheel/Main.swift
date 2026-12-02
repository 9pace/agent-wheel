import AppKit
import ApplicationServices
import SwiftUI

@main
enum Main {
    static let app = App()

    static func main() {
        if CommandLine.arguments.contains("--version") {
            print(AppVersion.sentence())
            return
        }
        // Developer aid: draw the wheel to a PNG with made-up agents.
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot-ring"), i + 1 < CommandLine.arguments.count {
            MainActor.assumeIsolated { DevFlags.snapshotRing(to: CommandLine.arguments[i + 1], args: CommandLine.arguments) }
            return
        }
        // Developer aids for recording the README's GIF: a made-up herdr-core and Herdr app, and
        // the driver that works a wheel started with `--demo`. See `scripts/demo.sh`.
        if let i = CommandLine.arguments.firstIndex(of: "--fake-hc") {
            exit(DemoHerdr.hc(Array(CommandLine.arguments[(i + 1)...])))
        }
        if let i = CommandLine.arguments.firstIndex(of: "--fake-herdr-app") {
            exit(DemoHerdr.app(Array(CommandLine.arguments[(i + 1)...])))
        }
        if CommandLine.arguments.contains("--demo-drive") { exit(DemoDriver.run()) }
        // Developer aid: draw the app's icon to a PNG.
        if let i = CommandLine.arguments.firstIndex(of: "--icon"), i + 1 < CommandLine.arguments.count {
            MainActor.assumeIsolated { IconView.write(to: CommandLine.arguments[i + 1]) }
            return
        }
        // Developer aid: draw the setup panel to a PNG, with made-up choices, without showing it.
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot-setup"), i + 1 < CommandLine.arguments.count {
            MainActor.assumeIsolated { App.snapshotSetup(to: CommandLine.arguments[i + 1]) }
            return
        }
        let application = NSApplication.shared
        application.delegate = app
        application.run()
    }
}

/// The app: a wheel, the triggers that open it, and nothing in the menu bar.
final class App: NSObject, NSApplicationDelegate {
    private let hotKeys = HotKeys()
    private let tap = MouseButtonTap()
    private lazy var wheel = WheelController(hotKeys: hotKeys)
    private let setup = Setup()
    private lazy var panel = SetupPanel(setup: setup)
    private(set) var config = Config() { didSet { setup.config = config } }
    /// What is wrong with the saved choices or the triggers right now, in words. Empty when all is well.
    private(set) var problems: [String] = [] { didSet { setup.problems = problems } }
    private var registered: [UInt32] = []
    private var permissionTimer: Timer?
    private var watcher: DispatchSourceFileSystemObject?
    /// Choices that take the place of the config file, for a demo.
    private var fixed: Config?

    func applicationDidFinishLaunching(_ note: Notification) {
        if DemoStage.on {
            startDemo()
            return
        }
        // Only one copy should run.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
               $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }) {
            // Opened again while it runs: the copy that is running shows its setup panel.
            DistributedNotificationCenter.default().postNotificationName(App.showSetup, object: nil, userInfo: nil, deliverImmediately: true)
            NSApp.terminate(nil)
            return
        }
        DistributedNotificationCenter.default().addObserver(forName: App.showSetup, object: nil, queue: .main) { [weak self] _ in
            self?.panel.show()
        }
        Log.write("---- \(AppVersion.sentence()) started ----")
        NSApp.setActivationPolicy(.accessory)
        wheel.start()
        tap.onPress = { [weak self] _ in self?.wheel.toggle() }
        setup.save = { [weak self] next in
            do { try next.save() } catch { Log.write("config save failed: \(error)") }
            self?.reload()
        }
        reload()
        watchConfig()
        // Nothing opens the wheel yet, or something is in the way: say so where it can be seen.
        if config.triggers.isEmpty || !problems.isEmpty { panel.show() }
    }

    static let showSetup = Notification.Name("AgentWheel.showSetup")

    /// `--demo`: the wheel, opened only by the demo's own shortcut, with nothing read from or
    /// written to the config file and the log kept in the demo's folder.
    private func startDemo() {
        if let dir = DemoHerdr.folder { Log.override = dir.appendingPathComponent("AgentWheel.log") }
        Log.write("---- \(AppVersion.sentence()) started for a demo ----")
        NSApp.setActivationPolicy(.accessory)
        wheel.start()
        var demo = Config()
        demo.triggers = [DemoStage.trigger]
        fixed = demo
        reload()
        MainActor.assumeIsolated { DemoStage.start(wheel: wheel) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.show()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @MainActor
    static func snapshotSetup(to path: String) {
        let setup = Setup()
        setup.config.triggers = [Trigger(mouseButton: 4), Trigger(mouseButton: 5), Trigger(key: "space", modifiers: ["control", "option"])]
        setup.herdr = .running(agents: 18)
        if CommandLine.arguments.contains("--needs-setup") {
            setup.config.triggers = []
            setup.problems = ["no trigger is set, so nothing opens the wheel yet"]
            setup.herdr = .notRunning
        } else if CommandLine.arguments.contains("--needs-permission") {
            setup.problems = [App.needsAccessibility]
        } else if CommandLine.arguments.contains("--recording") {
            setup.recording = true
            setup.refused = "That can't be used: \(Trigger.Problem.needsModifier("k").words)."
        }
        let view = SetupView(setup: setup).background(Color(white: 0.16)).environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    func applicationWillTerminate(_ note: Notification) { wheel.shutdown() }

    /// Read the saved choices and make the triggers match them.
    func reload() {
        let loaded = fixed.map { (config: $0, problem: String?.none) } ?? Config.load()
        config = loaded.config
        let usable = config.usable
        problems = (loaded.problem.map { [$0] } ?? []) + usable.problems
        wheel.order = config.order.flatMap(RingOrder.init(rawValue:)) ?? .recent
        AgentWatcher.paths = ["hc": config.hc, "herdr-app": config.herdrApp].compactMapValues { $0 }

        registered.forEach(hotKeys.unregister)
        registered = []
        for key in usable.keys {
            if let id = hotKeys.register(code: key.code, modifiers: key.modifiers, { [weak self] in self?.wheel.toggle() }) {
                registered.append(id)
            } else {
                problems.append("macOS would not register one of the keyboard shortcuts; another app may hold it")
            }
        }

        tap.buttons = usable.buttons
        permissionTimer?.invalidate()
        permissionTimer = nil
        if usable.buttons.isEmpty {
            tap.stop()
        } else if !startTap() {
            // Ask once, then look again now and then until it is granted.
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            let t = Timer(timeInterval: 2, repeats: true) { [weak self] timer in
                if self?.startTap() ?? true { timer.invalidate() }
            }
            RunLoop.main.add(t, forMode: .common)
            permissionTimer = t
        }
        if config.triggers.isEmpty { problems.append("no trigger is set, so nothing opens the wheel yet") }
        let list = config.triggers.map(\.title).joined(separator: ", ")
        Log.write("triggers: \(list.isEmpty ? "none" : list)" + (problems.isEmpty ? "" : "; " + problems.joined(separator: "; ")))
    }

    /// Mouse buttons need Accessibility. True once the tap is running.
    private func startTap() -> Bool {
        guard AXIsProcessTrusted(), tap.start() else {
            if !problems.contains(App.needsAccessibility) { problems.append(App.needsAccessibility) }
            return false
        }
        problems.removeAll { $0 == App.needsAccessibility }
        return true
    }

    static let needsAccessibility = "a mouse button needs Accessibility: System Settings, Privacy & Security, Accessibility"

    /// Take up a change to the config file as it is saved, by hand or by the setup panel.
    private func watchConfig() {
        try? FileManager.default.createDirectory(at: Config.folder, withIntermediateDirectories: true)
        let fd = open(Config.folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        var pending = false
        source.setEventHandler { [weak self] in
            // A save is several changes to the folder; act once they have settled.
            guard !pending else { return }
            pending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                pending = false
                guard let self, Config.load().config != self.config else { return }
                self.reload()
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }
}
