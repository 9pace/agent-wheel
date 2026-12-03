<p align="center">
  <img src="Resources/AppIcon.png" width="112" alt="Agent Wheel icon: a wheel of six see-through wedges on a dark tile, the top one orange and reaching further">
</p>

<p align="center">
  Wheel for all your <a href="https://herdr.dev">Herdr</a> agents
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/wheel-light.gif">
    <img src="docs/wheel.gif" width="100%" alt="A shortcut opens the wheel under the pointer. The aim passes a working agent and stops on one that asks a question, and an answer is clicked and sent. Another agent finishes and glows until it is opened. Opened again, the wheel shows it as read, and Escape closes the wheel.">
  </picture>
</p>

Press your button / shortcut (i have it set to a mouse button) to open the wheel. 
- An agent that is waiting for a response shows its question with its choices as buttons
- Click a wedge and Herdr comes forward on that agent. 
- Finished agents glow until you have looked at them.
- Idle agents are collapsed and hidden.

no account, no network connection no unnecessary crap 

## Install

Needs macOS 13 or later, Xcode command line tools, and herdr-core (`hc`). 
Agents open in the herdr app

```bash
git clone https://github.com/9pace/agent-wheel.git && cd agent-wheel
./install.sh
```

This builds the app, signs it with a certificate on your Mac (kept in `signing/`), puts it in `~/Applications` and opens it. To update: `git pull && ./install.sh`. To remove it: `./install.sh --uninstall`.


## Configure your hotkey

<img src="docs/setup.png" width="340" align="right" alt="The setup panel: a list of triggers, an Add button, the status of herdr-core, Start at login and Quit">

The setup panel opens with the app. Any extra mouse button or keyboard shortcut works, you can have several. 
Mouse buttons need Accessibility (System Settings, Privacy & Security, Accessibility) to allow the app.


Note: If a mouse utility captures the button first, have it send a key instead and use the key here.


<br clear="right">

The panel writes `~/.config/agent-wheel/config.json`


Optional settings: 
`"order": "space"` orders the wedges by Herdr space instead of by most recent.
`"hc"` and `"herdrApp"` give the path of those commands when they are not in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin` or `~/.cargo/bin`.

## Develop

```bash
swift test
SIGNING=adhoc ./install.sh --build
scripts/demo.sh
```

`SIGNING=adhoc ./install.sh --build` only builds and signs `dist/AgentWheel.app`, without touching a keychain. `scripts/demo.sh` records the GIFs (dark and light desktop) from the running app with made-up agents, and draws the setup panel in `docs/` again. It covers your sharpest screen and moves the pointer by itself for about a minute, and needs ffmpeg plus Screen Recording and Accessibility for your terminal. The icon is drawn in `Sources/AgentWheel/Icon.swift`; after `swift build`, `.build/debug/AgentWheel --icon Resources/AppIcon.png` makes it again.

Logs are in `~/Library/Logs/AgentWheel.log`.

Note: 
The wheel is inspired by and reuses some implementation from [royosherove/mouse-herdr](https://github.com/royosherove/mouse-herdr). See `NOTICE.md`. MIT licence.
