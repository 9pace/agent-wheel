import AppKit
import SwiftUI

// MARK: - Typing an answer

/// A borderless panel that can still take the keyboard.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct ReplyView: View {
    let agent: AgentInfo
    let send: (String) -> Void
    let cancel: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let ink = Color.primary
        let quiet = Color.secondary
        let field = RoundedRectangle(cornerRadius: 11, style: .continuous)
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Circle().fill(Palette.accent).frame(width: 7, height: 7)
                (Text(agent.space).fontWeight(.semibold).foregroundColor(ink)
                 + Text("  ·  Your answer").foregroundColor(Palette.accent))
                    .font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
            Text(agent.speech.text)
                .font(.system(size: 12))
                .foregroundStyle(quiet).lineLimit(3)
            TextField("Type your answer…", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 17))
                .foregroundStyle(ink)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(field.fill(Color.primary.opacity(0.07)))
                .overlay(field.stroke(Color.primary.opacity(0.10), lineWidth: 1))
                .focused($focused)
                .onSubmit { submit() }
            HStack {
                Text("Return to send  ·  Esc to cancel").font(.system(size: 10.5)).foregroundStyle(quiet)
                Spacer()
                Button("Send") { submit() }
                    .buttonStyle(.borderedProminent).tint(Palette.accent).controlSize(.small)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 420)
        // The same glass as the bubble it takes the place of.
        .background(WheelGlass(outline: { Path(roundedRect: $0, cornerRadius: 22, style: .continuous) }, live: true))
        .padding(WheelGlass.bleed)   // room for the shadow
        .colorScheme(.dark)
        .onExitCommand { cancel() }
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private func submit() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { send(t) }
    }
}

/// A small text box for answering an agent in your own words.
final class ReplyBox: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var previous: NSRunningApplication?

    var isOpen: Bool { panel != nil }

    /// Developer aid: the box as it is drawn, for a picture. It sends nothing.
    static func picture(for agent: AgentInfo) -> some View {
        ReplyView(agent: agent, send: { _ in }, cancel: {})
    }

    func show(for agent: AgentInfo, at spot: CGPoint, send: @escaping (String) -> Void) {
        close(restore: false)
        previous = NSWorkspace.shared.frontmostApplication
        let host = NSHostingView(rootView: ReplyView(agent: agent, send: { [weak self] text in
            send(text)
            self?.close(restore: true)
        }, cancel: { [weak self] in self?.close(restore: true) }))
        let size = host.fittingSize
        var origin = CGPoint(x: spot.x - size.width / 2, y: spot.y - size.height / 2)
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(spot, $0.frame, false) }) ?? NSScreen.main {
            let v = screen.visibleFrame
            origin.x = min(max(origin.x, v.minX + 8), v.maxX - size.width - 8)
            origin.y = min(max(origin.y, v.minY + 8), v.maxY - size.height - 8)
        }
        let p = KeyPanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless],
                         backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .popUpMenu
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.contentView = host
        p.delegate = self
        panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    /// Clicking away cancels.
    func windowDidResignKey(_ notification: Notification) { close(restore: false) }

    func close(restore: Bool) {
        guard let p = panel else { return }
        panel = nil
        p.delegate = nil
        p.orderOut(nil)
        // Hand the keyboard back to whatever was in front.
        if restore, let app = previous, let url = app.bundleURL, app.bundleIdentifier != Bundle.main.bundleIdentifier {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        }
        previous = nil
    }
}
