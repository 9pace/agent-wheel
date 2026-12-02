<p align="center">
  <img src="Resources/AppIcon.png" width="112" alt="Agent Wheel icon: a wheel of six see-through wedges on a dark tile, the top one orange and reaching further">
</p>

<h1 align="center">Agent Wheel</h1>

<p align="center">
  All your coding agents in <a href="https://herdr.dev">Herdr</a>, in a wheel at the pointer, over any app on your Mac.
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/wheel-light.gif">
    <img src="docs/wheel.gif" width="100%" alt="A shortcut opens the wheel under the pointer. The aim passes a working agent and stops on one that asks a question, and an answer is clicked and sent. Another agent finishes and glows until it is opened. Opened again, the wheel shows it as read, and Escape closes the wheel.">
  </picture>
  <br>
  <sub>Recorded from the app, with made-up agents over a made-up desktop.</sub>
</p>

Press a mouse button or a shortcut and the wheel opens where the pointer is, one wedge per agent. You see who is working, who has finished and who is waiting on you. Answer a question or jump to an agent, and you are back in what you were doing.

- An agent that is waiting shows its question with its choices as buttons. Click one, or type your own answer.
- Click a wedge and Herdr comes forward on that agent. The middle of the wheel is the agent that asked most recently, or the one you were on before.
- Finished agents glow until you have looked at them. Idle ones fold into a single wedge.
- No menu bar item, no account, no network connection. It reads your agents only while the wheel is open.

## Install

Needs macOS 13 or later, the Xcode command line tools, and herdr-core (`hc`). Jumping to an agent also needs the Herdr app.

```bash
git clone https://github.com/9pace/agent-wheel.git && cd agent-wheel
./install.sh
```

This builds the app, signs it with a certificate made once on your Mac (kept in `signing/`), puts it in `~/Applications` and opens it. To update: `git pull && ./install.sh`. To remove it: `./install.sh --uninstall`.

## Use

| Do this | And this happens |
|---|---|
| Press your button or shortcut | The wheel opens at the pointer |
| Move toward a wedge | That agent is picked, and its question or what it is working on shows |
| Click a wedge, or press the button or shortcut again | Herdr comes forward on that agent |
| Click an answer | It is sent to the agent, and the wheel stays for the next question |
| Right-click a wedge | The agent is pinned to the front of the wheel, or let go |
| Escape, or a click away from the wheel | The wheel closes |

## Pick what opens the wheel

<img src="docs/setup.png" width="340" align="right" alt="The setup panel: a list of triggers, an Add button, the status of herdr-core, Start at login and Quit">

The setup panel opens the first time, and again whenever you open Agent Wheel while it is running. Any extra mouse button or keyboard shortcut works, and you can have several. Choose "Add a button or shortcut…", point at the panel and press the mouse button, or press the keys.

A keyboard shortcut needs no permission. A mouse button needs Accessibility (System Settings, Privacy & Security, Accessibility), and macOS asks the first time. A button works on every mouse that has it, and stops doing what it did before (forward no longer goes forward). If a mouse utility captures the button first, have it send a key instead and use the key here.

<br clear="right">

The panel writes `~/.config/agent-wheel/config.json`, and a save by hand is picked up at once:

```json
{
  "triggers": [
    { "mouseButton": 4 },
    { "key": "space", "modifiers": ["control", "option"] }
  ]
}
```

Mouse buttons are numbered as macOS reports them: 2 is the middle (scroll wheel) click, 3 back, 4 forward. Keys are named (`a`, `7`, `space`, `f19`), with any of `control`, `option`, `shift`, `command`. Optional: `"order": "space"` orders the wedges by Herdr space instead of by most recent, and `"hc"` and `"herdrApp"` give the path of those commands when they are not in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin` or `~/.cargo/bin`.

## What it can see

Only the buttons and shortcuts you listed, and Escape while the wheel is up. It reads your agents through `hc` and asks the Herdr app to show one. It makes no network connection. Its log is `~/Library/Logs/AgentWheel.log`.

## Develop

```bash
swift test
SIGNING=adhoc ./install.sh --build
scripts/demo.sh
```

`SIGNING=adhoc ./install.sh --build` only builds and signs `dist/AgentWheel.app`, without touching a keychain. `scripts/demo.sh` records the GIFs (dark and light desktop) from the running app with made-up agents, and draws the setup panel in `docs/` again. It covers your sharpest screen and moves the pointer by itself for about a minute, and needs ffmpeg plus Screen Recording and Accessibility for your terminal. The icon is drawn in `Sources/AgentWheel/Icon.swift`; after `swift build`, `.build/debug/AgentWheel --icon Resources/AppIcon.png` makes it again.

## Where it comes from

The wheel is the one from [9pace/mouse-herdr](https://github.com/9pace/mouse-herdr), a fork of [royosherove/mouse-herdr](https://github.com/royosherove/mouse-herdr), without the rest of that app (button remapping, mouse profiles and its settings window). See `NOTICE.md`. MIT licence.
