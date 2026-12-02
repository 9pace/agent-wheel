<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="Agent Wheel icon: a ring of six wedges on a dark tile">
</p>

<h1 align="center">Agent Wheel</h1>

<p align="center">
  All your <a href="https://herdr.dev">Herdr</a> agents, one press away, over any app on your Mac.
</p>

<p align="center">
  <img src="docs/wheel.gif" width="560" alt="The wheel opens at the pointer, the aim moves across the agents, and a waiting agent's question is answered from the wheel">
</p>

Press a mouse button or a shortcut and a wheel of your agents opens where the pointer is. You see who is working, who has finished and who is waiting on you. You answer or jump to one, and you are back in what you were doing.

## What you get

- **Every agent at a glance.** One wedge per agent, colored by project, with what it is working on. Finished agents glow until you have looked at them. Idle ones fold into a single wedge.
- **Answers without switching windows.** An agent that is waiting shows its question with its choices as buttons. Click one, or type your own answer.
- **One click to an agent.** Click a wedge and Herdr comes forward on that agent. The middle of the wheel is the agent that asked most recently, or the one you were on before.
- **Your button, your keys.** Any extra mouse button, any keyboard shortcut, or several of each. It works the same on every mouse you own.
- **Nothing else.** No menu bar item, no account, no network connection. Between presses it does not run anything.

## Install

Needs macOS 13 or later, the Xcode command line tools, and herdr-core (`hc`). Jumping to an agent also needs the Herdr app.

```bash
git clone https://github.com/9pace/agent-wheel.git && cd agent-wheel
./install.sh
```

This builds the app, signs it with a certificate made once on your Mac (kept in `signing/`), puts it in `~/Applications` and opens it. To update: `git pull && ./install.sh`. To remove it: `./install.sh --uninstall`.

## Pick what opens the wheel

<img src="docs/setup.png" width="360" align="right" alt="The setup panel: a list of triggers, an Add button, the status of herdr-core, Start at login and Quit">

The setup panel opens the first time, and again whenever you open Agent Wheel while it is running. Choose "Add a button or shortcut…", point at the panel and press the mouse button, or press the keys.

- A keyboard shortcut needs no permission.
- A mouse button needs Accessibility (System Settings, Privacy & Security, Accessibility). macOS asks the first time.
- A button works on every mouse that has it, and stops doing what it did before (forward no longer goes forward).
- If a button never arrives because another app holds it, have that app send a key for it and use the key here.

<br clear="right">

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

| Do this | And this happens |
|---|---|
| Press the trigger | The wheel opens at the pointer |
| Move toward a wedge | That agent is aimed at, and its question or what it is about shows |
| Click a wedge, or press the trigger again | Herdr comes forward on that agent |
| Click an answer | It is sent to the agent, and the wheel stays for the next question |
| Right-click a wedge | The agent is pinned to the front of the wheel, or let go |
| Escape, or a click away from the wheel | The wheel closes |

## What it can see

Only the buttons and shortcuts you listed, and Escape while the wheel is up. It reads your agents through `hc` and asks the Herdr app to show one. It makes no network connection. Its log is `~/Library/Logs/AgentWheel.log`.

## Where it comes from

The wheel is the one from [9pace/mouse-herdr](https://github.com/9pace/mouse-herdr), a fork of [royosherove/mouse-herdr](https://github.com/royosherove/mouse-herdr), with the rest of that app left out: no button remapping, no mouse profiles, no window of settings. See `NOTICE.md`. MIT licence.

## Develop

```bash
swift test
SIGNING=adhoc ./install.sh --build
scripts/demo.sh
```

`SIGNING=adhoc ./install.sh --build` makes `dist/AgentWheel.app` without touching a keychain. `scripts/demo.sh` draws the pictures in `docs/` again (it needs ffmpeg). They show made-up agents and are drawn off screen. On your Mac the wheel is clear glass over whatever is behind it. The icon is drawn in `Icon.swift`, and `.build/debug/AgentWheel --icon Resources/AppIcon.png` makes it again.
