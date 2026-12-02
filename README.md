# Agent Wheel

A wheel of your [Herdr](https://herdr.dev) agents that opens at the pointer, over any app, from a mouse button or a keyboard shortcut you pick. Point at an agent to see what it is doing, click to jump to it, and answer its question from the wheel.

It is the agent wheel from [9pace/mouse-herdr](https://github.com/9pace/mouse-herdr) (a fork of [royosherove/mouse-herdr](https://github.com/royosherove/mouse-herdr)) with everything else left out: no menu bar item, no mouse profiles, no button remapping. See `NOTICE.md`.

## Install

Needs macOS 13 or later, the Xcode command line tools, and herdr-core (`hc`). Jumping to an agent also needs the Herdr app.

```bash
git clone <this repo> agent-wheel && cd agent-wheel
./install.sh
```

This builds the app, signs it with a certificate made once on your Mac (kept in `signing/`), puts it in `~/Applications` and opens it. To update: `git pull && ./install.sh`. To remove it: `./install.sh --uninstall`.

## Pick what opens the wheel

The setup panel opens the first time, and again whenever you open Agent Wheel while it is running. Choose "Add a button or shortcut…", point at the panel and press the mouse button, or press the keys.

- A keyboard shortcut needs no permission.
- A mouse button needs Accessibility (System Settings, Privacy & Security, Accessibility). macOS asks the first time.
- A button works on every mouse that has it. Nothing is saved per mouse. The button stops doing what it did before (forward no longer goes forward).
- If a button never arrives (another app holds it), have that app send a key for it and use the key here.

The panel writes `~/.config/agent-wheel/config.json`. You can edit it by hand, and a save is picked up at once:

```json
{
  "triggers": [
    { "mouseButton": 4 },
    { "key": "space", "modifiers": ["control", "option"] }
  ]
}
```

Mouse buttons are numbered as macOS reports them: 2 is the wheel click, 3 back, 4 forward. Keys are named (`a`, `7`, `space`, `f19`), with any of `control`, `option`, `shift`, `command`. Optional: `"order": "space"` orders the wedges by space, and `"hc"` and `"herdrApp"` give the path of those commands when they are not in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin` or `~/.cargo/bin`.

## Using it

- Press the trigger to open the wheel at the pointer. Press it again, or click, to pick what you are aiming at.
- Right-click a wedge to pin it. Escape, or a click away from the wheel, closes it.
- An agent that is waiting on you shows its question, with its answers as buttons.

## What it can see

Only the buttons and shortcuts you listed, and Escape while the wheel is up. It reads your agents through `hc` and asks the Herdr app to show one. It makes no network connection. Its log is `~/Library/Logs/AgentWheel.log`.

## Develop

```bash
swift test
SIGNING=adhoc ./install.sh --build
.build/debug/AgentWheel --snapshot-setup /tmp/setup.png
```

`SIGNING=adhoc ./install.sh --build` makes `dist/AgentWheel.app` without touching a keychain. `--snapshot-setup` draws the setup panel to a picture without showing it. The icon is drawn in `Icon.swift`; `.build/debug/AgentWheel --icon Resources/AppIcon.png` makes the picture again.
