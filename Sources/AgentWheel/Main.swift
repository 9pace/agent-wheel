import AppKit
import ApplicationServices

@main
enum Main {
    static let app = App()

    static func main() {
        if CommandLine.arguments.contains("--version") {
            print(AppVersion.sentence())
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
    private(set) var config = Config()
    /// What is wrong with the saved choices or the triggers right now, in words. Empty when all is well.
    private(set) var problems: [String] = []
    private var registered: [UInt32] = []
    private var permissionTimer: Timer?
    private var watcher: DispatchSourceFileSystemObject?

    func applicationDidFinishLaunching(_ note: Notification) {
        // Only one copy should run.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
               $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }) {
            NSApp.terminate(nil)
            return
        }
        Log.write("---- \(AppVersion.sentence()) started ----")
        NSApp.setActivationPolicy(.accessory)
        wheel.start()
        tap.onPress = { [weak self] _ in self?.wheel.toggle() }
        reload()
        watchConfig()
    }

    func applicationWillTerminate(_ note: Notification) { wheel.shutdown() }

    /// Read the saved choices and make the triggers match them.
    func reload() {
        let loaded = Config.load()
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
