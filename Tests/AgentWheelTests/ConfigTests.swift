import Carbon.HIToolbox
import XCTest
@testable import AgentWheel

final class ConfigTests: XCTestCase {
    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    func testAButtonAndAShortcutAreBothRead() throws {
        let config = try decode(#"{ "triggers": [ { "mouseButton": 4 }, { "key": "space", "modifiers": ["control", "option"] } ] }"#)
        let usable = config.usable
        XCTAssertEqual(usable.buttons, [4])
        XCTAssertEqual(usable.keys.count, 1)
        XCTAssertEqual(usable.keys.first?.code, UInt32(kVK_Space))
        XCTAssertEqual(usable.keys.first?.modifiers, UInt32(controlKey | optionKey))
        XCTAssertEqual(usable.problems, [])
    }

    func testTwoMiceShareOneListOfButtons() throws {
        // Forward on one mouse and the gesture button on another: both are listed, neither is tied to a mouse.
        let config = try decode(#"{ "triggers": [ { "mouseButton": 4 }, { "mouseButton": 5 }, { "mouseButton": 4 } ] }"#)
        XCTAssertEqual(config.usable.buttons, [4, 5])
    }

    func testAnEmptyFileIsAnEmptyConfig() throws {
        XCTAssertEqual(try decode("{}"), Config())
        XCTAssertEqual(Config.load(from: URL(fileURLWithPath: "/nonexistent/config.json")).config, Config())
    }

    func testAFileThatCannotBeReadSaysSo() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("agent-wheel-\(UUID().uuidString).json")
        try Data("{ not json".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let loaded = Config.load(from: url)
        XCTAssertEqual(loaded.config, Config())
        XCTAssertNotNil(loaded.problem)
    }

    func testWhatIsSavedIsReadBackTheSame() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("agent-wheel-\(UUID().uuidString)/config.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        var config = Config()
        config.triggers = [Trigger(mouseButton: 5), Trigger(key: "f19"), Trigger(key: "k", modifiers: ["command", "shift"])]
        config.order = "space"
        config.hc = "~/bin/hc"
        try config.save(to: url)
        XCTAssertEqual(Config.load(from: url).config, config)
    }

    func testLeftAndRightClickCannotOpenTheWheel() {
        XCTAssertEqual(Trigger(mouseButton: 0).kind, .failure(.notAnExtraButton(0)))
        XCTAssertEqual(Trigger(mouseButton: 1).kind, .failure(.notAnExtraButton(1)))
        XCTAssertEqual(Trigger(mouseButton: 2).kind, .success(.button(2)))
    }

    func testAKeyThatTypesNeedsAModifierAndAFunctionKeyDoesNot() {
        XCTAssertEqual(Trigger(key: "k").kind, .failure(.needsModifier("k")))
        XCTAssertEqual(Trigger(key: "k", modifiers: ["shift"]).kind, .failure(.needsModifier("k")))
        XCTAssertEqual(Trigger(key: "K", modifiers: ["Control"]).kind, .success(.key(code: UInt32(kVK_ANSI_K), modifiers: UInt32(controlKey))))
        XCTAssertEqual(Trigger(key: "f19").kind, .success(.key(code: UInt32(kVK_F19), modifiers: 0)))
    }

    func testEscapeAloneIsLeftForClosingTheWheel() {
        XCTAssertEqual(Trigger(key: "escape").kind, .failure(.escape))
    }

    func testWhatCannotBeUsedIsNamedAndTheRestStillWorks() throws {
        let config = try decode(#"{ "triggers": [ { "key": "hyper" }, { "mouseButton": 4 }, { "key": "a", "modifiers": ["meta"] }, {} ] }"#)
        let usable = config.usable
        XCTAssertEqual(usable.buttons, [4])
        XCTAssertEqual(usable.problems.count, 3)
        XCTAssertTrue(usable.problems[0].hasPrefix("trigger 1:"), usable.problems[0])
    }

    func testATriggerIsWrittenForAPerson() {
        XCTAssertEqual(Trigger(mouseButton: 4).title, "Mouse button 4 (forward)")
        XCTAssertEqual(Trigger(mouseButton: 6).title, "Mouse button 6")
        XCTAssertEqual(Trigger(key: "space", modifiers: ["option", "control"]).title, "⌃⌥Space")
        XCTAssertEqual(Trigger(key: "k", modifiers: ["command"]).title, "⌘K")
    }

    func testEveryKeyHasOneName() {
        XCTAssertEqual(Keys.names.count, Keys.codes.count, "two names share a key code")
        XCTAssertEqual(Keys.names[kVK_Space], "space")
    }

    func testOnlyListedButtonsAreKeptAndOnlyTheirPressOpensTheWheel() {
        let ours: Set<Int> = [4, 5]
        XCTAssertTrue(MouseButtonTap.verdict(down: true, button: 4, ours: ours) == (true, true))
        // The release and any drag are kept too, so the app in front never sees half a click.
        XCTAssertTrue(MouseButtonTap.verdict(down: false, button: 4, ours: ours) == (true, false))
        XCTAssertTrue(MouseButtonTap.verdict(down: true, button: 3, ours: ours) == (false, false))
        XCTAssertTrue(MouseButtonTap.verdict(down: true, button: 2, ours: []) == (false, false))
    }

    func testAPathFromTheConfigIsUsedForATool() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("agent-wheel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir); AgentWatcher.paths = [:] }
        let tool = dir.appendingPathComponent("hc")
        try Data("#!/bin/sh\n".utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        AgentWatcher.paths = ["hc": tool.path]
        XCTAssertEqual(AgentWatcher.tool("hc"), tool.path)
        // A path that names nothing is not quietly swapped for another copy.
        AgentWatcher.paths = ["hc": dir.appendingPathComponent("missing").path]
        XCTAssertNil(AgentWatcher.tool("hc"))
    }
}

final class SetupTests: XCTestCase {
    func testAKeyPressBecomesAShortcutByName() {
        XCTAssertEqual(Setup.trigger(keyCode: kVK_Space, flags: [.control, .option]),
                       Trigger(key: "space", modifiers: ["control", "option"]))
        XCTAssertEqual(Setup.trigger(keyCode: kVK_F19, flags: []), Trigger(key: "f19"))
        XCTAssertNil(Setup.trigger(keyCode: 0x7F_FF, flags: []), "a key with no name here can't be written down")
    }

    func testAPressThatCanBeUsedIsSavedOnceAndOneThatCannotSaysWhy() {
        let setup = Setup()
        var saved: [Config] = []
        setup.save = { saved.append($0); setup.config = $0 }
        setup.recording = true
        setup.add(Trigger(key: "k"))
        XCTAssertTrue(saved.isEmpty)
        XCTAssertTrue(setup.recording, "still waiting for a press that can be used")
        XCTAssertNotNil(setup.refused)

        setup.add(Trigger(mouseButton: 5))
        XCTAssertEqual(saved.last?.triggers, [Trigger(mouseButton: 5)])
        XCTAssertFalse(setup.recording)
        XCTAssertNil(setup.refused)

        setup.add(Trigger(mouseButton: 5))
        XCTAssertEqual(saved.count, 1, "the same button twice is one trigger")

        setup.remove(Trigger(mouseButton: 5))
        XCTAssertEqual(saved.last?.triggers, [])
    }
}
