
Proposed: a new repo that carries the agent wheel as it is at `86af163` and opens it from the mouse buttons or keyboard shortcuts I pick, with one small setup panel, no menu bar item and no mouse profiles. It works the same on my MX Master 3S and MX Master 4. The new repo has 3,988 source lines against the fork's 9,339. Decisions 1 to 6 are settled (Nov 28 and Dec 2). Decision 7 was settled by a press on Dec 2.

**Status (Dec 2):** built, pushed and cut over. The repo is private at [9pace/agent-wheel](https://github.com/9pace/agent-wheel) (4 commits on `main`). Agent Wheel runs from `~/Applications` with buttons 4 and 5 as triggers. MouseHerdr is quit, its login item is removed, and it stays in `/Applications` as the way back.

Read from the worktree at `86af163` (the same commit as the installed build), my settings in `~/Library/Application Support/MouseHerdr`, and today's `~/Library/Logs/MouseHerdr.log` (16 hours, 172 lines).

**After the cutover (Dec 2):**

- MouseHerdr is uninstalled. The app, its settings folder and its log were moved to the Trash, and its preferences and its Accessibility and Input Monitoring entries were cleared. The fork's checkout at `~/personal/mouse-herdr` and the GitHub fork are untouched.
- Agent Wheel has an icon (`4ac086c`, pushed). Reinstalling kept the Accessibility grant: the log has `mouse button tap started` in the same second as the start, so the local certificate does what it is for.
- Dictation is a separate tool, `~/personal/mouse-dictation` (one local commit, no remote). The back button presses Control twice, which is the dictation shortcut set on this Mac. Its log has `button pressed: Control twice` from a real press.
- Open: what the MX Master 4's haptic panel (button 6) should do.

## How far the fork has diverged

[9pace/mouse-herdr](https://github.com/9pace/mouse-herdr) `main` is 17 commits ahead of and 4 behind [royosherove/mouse-herdr](https://github.com/royosherove/mouse-herdr) `main`. They split at `1058b6b`.

- Ours (Nov 17 to 24): 18 files, +1,843 / -311. `Agents.swift` takes +1,005 / -266 of that, and the rest is mostly wheel tests. The one change outside the wheel that matters is `31c3554`, which captures the MX Master 3S side buttons over HID++.
- Theirs (Nov 20 to 22): CI on a self-hosted runner, gitleaks, developer flags answered earlier in `App.swift`, and a fix to a timing test in `WheelAnswerTests.swift` (`c09a322`). None of it touches the wheel's code.

By commit count the fork is close to upstream and would still merge. The divergence is in what we use. All our work is the wheel, and everything else in the app is upstream's. Of the 2,964 lines in `Agents.swift`, `git blame` gives 1,006 to us and 1,958 to Roy Osherove, so the wheel is still a derivative of upstream (MIT).

`feature/glass-wheel-upstream` has 6 commits that are not on `main`. A new repo ends that route for sending the glass wheel upstream.

## Where things live and what each contributes

| Area | Files (lines) | What it contributes |
|---|---|---|
| Window and menu bar | `ContentView.swift` (783), `MouseView.swift` (242), `MousePicker.swift` (260), `UpdateViews.swift` (142), most of `App.swift` (771) | The three-page window (Agents, Buttons, Feel) plus Settings, the mouse picture, the mouse picker, notices and popovers, the menu bar item. `App.swift` also holds about 230 lines of flags that pose the wheel for pictures. |
| Mouse recognition | `MouseDetector.swift` (281), `MouseProfile.swift` (249), `MouseSetup.swift` (168), `Profiles/` (753), `MouseMemory` and the per-mouse `ConfigStore` in `Model.swift`, the follow and bind logic in `AppState.swift` | Decides which connected device is "the mouse", gives it a profile (65 catalog entries, the MX Master 4 and 3 fallbacks), a drawing and a settings file of its own, and says which HID++ controls to capture. |
| Button input | `ButtonTap` in `ActionRunner.swift`, `HIDPP.swift` (377), press and gesture handling in `AppState.swift` | Two ways a press arrives: a `CGEventTap` on the buttons macOS reports, and the HID++ link that diverts controls on a Logitech Bluetooth mouse. Also battery, haptics, gestures, the thumb wheel and window dragging. |
| Agent wheel | `Agents.swift` (2,964), `AgentNames.swift` (99), `EscapeKey` in `ActionRunner.swift` | `AgentWatcher` reads agents through `hc` and `herdr-app`. `RingModel`, `RingView` and `WheelGlass` lay the wheel out and draw it. `AgentRing` shows it at the pointer, tracks the aim and sends answers. `ReplyBox` types an answer. The file uses nothing from the profiles, the window or `AppState`. |

**The recognition layer** *(my reading, from the code and one day of log)*

- It idles between connects, so it costs little CPU. Its cost is state: tiers, "standing in", notices, six remembered fields, and one settings file per profile.
- It misfired today. At 14:15 the log has `following: Keychron Q4 [3434:0140] (standing in)` and `profile: Five-button mouse`. My keyboard was followed as a mouse while the MX Master was off, with a different settings file (`mice/generic.json`, where the wheel is on the middle button).
- Only the MX Master 4 is marked `tested`. `Catalog.swift` says of the other entries that none was checked on the device.
- `31c3554` was a bug of this layer: the 3S profile assumed its side buttons arrive through macOS.
- Each capture is sent to the mouse twice per connect (8 `divert` lines for 4 controls at 15:00:45).

**The errors I can see come from the agent poll.** `AppState.watchAgents` starts `hc ls --json` and `herdr-app ls` every 4 seconds, all day. The log has 43 `could not start … Bad file descriptor` and 30 `herdr-core installed, but not running` in 16 hours, while `hc ls --json` answered in 0.04 to 0.05 s (n = 3) when I ran it. I have not found the cause. The poll is wheel-side code, so it comes along unless we change it (decision 3).

## The new repo

One background app (`LSUIElement`), no status item, and one small setup panel besides the wheel. Working name `agent-wheel`, at `~/personal/agent-wheel`, remote under `github.com/9pace`.

- Triggers: a short list of mouse buttons and keyboard shortcuts, read from a small JSON config. A mouse button uses a `CGEventTap` that watches only the extra buttons' down, up and drag, and swallows only the listed ones. Today's tap also takes every left click, right click and scroll. A keyboard shortcut uses a Carbon hot key (`RegisterEventHotKey`), which needs no permission.
- Clicks on the wheel go through `WheelPanel.sendEvent`, which is already there for when the tap is not running and is the path `--preview-ring` uses.
- Escape is a hot key registered only while the wheel is up, so the app never taps the keyboard. I have not run this yet. If a bare Escape will not register, the carried `EscapeKey` and its key tap stay.
- Agents: `AgentWatcher` unchanged, fetched on press and every 1.5 s while the wheel is open.
- Permissions: none with a keyboard shortcut, Accessibility with a mouse button.
- Build: a short `install.sh` that makes the bundle and signs it with a stable local certificate. No Sparkle.

## Architecture

The pieces of the new app and what passes between them:

```mermaid
flowchart LR
  subgraph user["The user's press"]
    mouse([mouse button])
    kbd([keyboard])
  end
  mouse -->|"down, up"| mtrig
  kbd -->|"the shortcut, and Escape while the wheel is up"| ktrig

  subgraph app["agent-wheel: one process, no menu bar item"]
    subgraph input["Input (new)"]
      mtrig["MouseButtonTrigger<br/>CGEventTap on one button<br/>needs Accessibility"]
      ktrig["HotKeyTrigger<br/>Carbon hot keys<br/>no permission"]
    end
    setup["SetupPanel.swift (new)<br/>add or remove a trigger, permission, Herdr check"]
    cfg["Config.swift<br/>triggers, order, hc path"]
    ctl["WheelController.swift (new)<br/>a press opens the wheel or picks from it"]
    subgraph wheel["Wheel/ (carried)"]
      ring["AgentRing, WheelPanel<br/>window at the pointer, aim, clicks"]
      model["RingModel<br/>layout, order, pins, bubble"]
      view["RingView, WheelGlass, SpeechBubble<br/>drawing"]
      reply["ReplyBox<br/>typed answer"]
    end
    subgraph agents["Agents/ (carried)"]
      watcher["AgentWatcher<br/>list, details, answer, focus"]
      names["AgentNames<br/>short names, project colors"]
    end
  end

  setup -->|"writes"| cfg
  mtrig --> ctl
  ktrig --> ctl
  cfg -->|"which triggers"| ctl
  ctl -->|"show, update"| ring
  ring -->|"choose, answer, pin, type"| ctl
  ring --> model
  model --> view
  model --> names
  ctl --> reply
  ctl -->|"fetch on press, then every 1.5 s while open"| watcher
  watcher -->|"hc ls, get, read, keys, send"| hc([herdr-core])
  watcher -->|"herdr-app ls, do agent.focus"| happ([Herdr app])
```

`WheelController.swift` is the only new piece that knows both sides. It takes the place of `AppState.swift`, and the wheel and the watcher never call each other. The two triggers share one small protocol, so the controller does not know which one is in use. `SetupPanel.swift` is the app's only window besides the wheel (decision 4). `main.swift` (start, single instance, login item), `DevFlags.swift` (`--preview-ring`, `--snapshot-ring`), `Log.swift` and `Palette.swift` are left out of the picture.

## Install and setup for a new user

The goal: someone with Herdr installs it, presses the button or keys they want once, and has the wheel.

**Installing**

Clone, then one script:

```bash
git clone <repo> && cd agent-wheel
./install.sh
```

`install.sh` builds the app, signs it with a certificate made once on that Mac, puts it in `~/Applications` and opens it. It needs the Xcode command line tools. The fixed certificate is what keeps an Accessibility grant across rebuilds. Updating is `git pull && ./install.sh`. `./install.sh --uninstall` quits the app and removes the login item, the app and the config. No downloads, no cask, no in-app updater (decision 5).

This is how Herdr mods install too: a folder copied or linked into `~/.config/herdr-app/mods/`, from source, with nothing signed or downloaded. [herdr-markdown](https://github.com/jgrecoarroyo/herdr-markdown) has the user run a `build.sh` for its small background app in the same way. The wheel itself cannot be a mod. A mod draws only inside the Herdr window and hears keys only while Herdr has them *(from `~/.config/herdr-app/AGENTS.md`)*, and the wheel sits over every app and opens from a global button.

**The setup panel**

One small native window, in the wheel's own glass. It opens on first run and whenever the app is opened again while it runs, which stands in for a menu bar item. About 150 lines, my estimate. It has:

- The triggers, one per row, each with a remove button.
- "Add a trigger", which waits for the next press: "Press the button or keys that should open the wheel". The panel is the key window while it listens, so it hears the press without any permission. It refuses a left or right click and a bare letter, and says so when the system will not register a shortcut.
- A status line for each thing that can be wrong: Accessibility (only when a mouse button is listed), and whether `hc` was found and is running.
- Start at login, and Quit.

It writes `~/.config/agent-wheel/config.json`, which can also be edited by hand:

```json
{ "triggers": [ { "mouseButton": 4 }, { "key": "space", "modifiers": ["control", "option"] } ] }
```

A keyboard-only user is never asked for a permission. A keyboard shortcut is also the way to use a button macOS does not report: map it to a key in the mouse's own software and record that key.

**Two mice** *(the MX Master 3S and the MX Master 4, both over Bluetooth)*

- Nothing is saved per mouse. A listed button opens the wheel from whichever mouse sends it. Per-mouse settings are what broke the MX Master 4 on Dec 2: the wheel was saved only in `mice/mxMaster3S.json`, so the new mouse fell back to its defaults (item 3 of `answer.md` in the task `2026-12-02-mx-master-4-setup-conflicts`).
- Every side control of the MX Master 4 reaches macOS as a plain button. Today's log has `mouse button 3` (back, 1 press), `4` (forward, 1), `5` (gesture button, 8) and `6` (haptic panel, 35) through the event tap. On the 3S forward is button 4 (decision 1). So both mice work with the tap alone.
- The cost of having no per-mouse settings: if the 3S uses button 4 and the MX Master 4 uses button 5, forward on the MX Master 4 opens the wheel as well. Telling the mice apart means knowing which device sent a press, which is the recognition layer again. It is not in this plan.
- After the cutover the MX Master 4's haptic panel no longer drags windows and its gesture button no longer opens Mission Control, because the app that did both is gone. Those are items 1 and 2 of `answer.md`. The wheel's haptic ticks on the MX Master 4 go too, since they need HID++.
- Options+ was open on Dec 2 (the app, not its agent) and the presses above still arrived.

**Other things a user would run into**

- If a trigger cannot be registered, or Accessibility is missing or lost after an update, the panel opens and says which. This answers risk 5.
- `AgentWatcher.tool` looks for `hc` and `herdr-app` in four fixed folders. The config gets an optional path for each.
- A trigger loses its own job (forward no longer goes forward in a browser). The panel says so when a button is recorded.
- The README states what the app can see: only the listed shortcuts and buttons, no other keys, and no network.

Considered, not in this plan: hold the trigger and release to pick, per-mouse triggers, a setup dialog as a Herdr mod, signed downloads.

## What carries over

- `Agents.swift` and `AgentNames.swift` verbatim in the first commit, split by type in a second commit that only moves code.
- `Log`, `Palette`, and the button half of `ButtonTap`. `EscapeKey` and its key tap only if the Escape hot key does not work out.
- The wiring in `AppState.start` between the ring and the watcher (focus, pin, answer, type, refresh).
- `pinnedAgents`, `ringOrder` and the wheel's hint counter.
- `--preview-ring`, `--snapshot-ring` and `--version`, in a file of their own.
- 100 of the 174 tests (the 8 `EscapeKey` cases in `WheelCentreTests` go if the key tap goes): `AgentTests` (28), `AgentNamesTests` (8), `UnreadTests` (3), `WheelCardsTests` (17), `WheelAnswerTests` (20), `WheelCentreTests` (24). They name none of the dropped types. Upstream's `c09a322` test fix is ported.
- The MIT licence and a notice naming upstream and the source commit.

## What gets dropped

- The window, the menu bar item, notices and popovers, What's New.
- Mouse detection, profiles, the catalog, drawings, `MouseMemory`, per-mouse settings files, and their 74 tests.
- HID++, battery, haptics, `HoverFeeler`.
- Every action except the wheel: back, forward, Dictation, Mission Control, gestures, thumb wheel modes, window drag and snap, shortcuts, open app.
- Sparkle, updates, release signing and notarization, the update scripts.
- The background agent poll.

## Risks

1. Forward stops reaching macOS if Options+ starts. The test in decision 1 passed with its agent not running. `31c3554` says Options+ holds the side buttons when it runs, and it is installed on this Mac. The way out is the keyboard trigger.
2. The other buttons lose their jobs until something else maps them. My 3S settings have back on Dictation, and the gesture button is captured for Mission Control and four swipes. Whatever tool takes those over has to leave forward to macOS. Options+ does not, going by `31c3554` (risk 1).
3. A new bundle identifier needs a new Accessibility grant, and it holds only while builds are signed with the same certificate.
4. Two apps cannot share the button. The old copy has to be quit and its login item removed before the new one runs. It hands its captures back on a Quit request (I saw four `divert … flags=22 ok` lines when I quit it that way). It has no handler for a plain kill, which is what its `build.sh` sends, so I expect that path to leave the buttons captured until the mouse reconnects. It stays in `/Applications` as the way back.
5. With no menu bar item, the app's state shows only in the log, the wheel's own notices and the setup panel. The panel opens by itself when a trigger or a permission fails.
6. We stop getting upstream's fixes to `AgentWatcher` and the wheel, and port them by hand.

## Decisions

1. **Trigger path (decided and tested, Nov 28).** The event tap alone, with no HID++. I quit MouseHerdr with a Quit request, with you at the mouse, and read the button state for 20 s:

```console
== options+ agent running: no
listening 20 s
state buttons [4]
state buttons []
```

   Forward arrives as button 4 (one press, n = 1). The real tap gets its first run in build step 2.
2. **Back and gesture buttons (decided, Nov 28).** Out of this app. Swipes and Dictation belong in a separate tool, which this plan does not cover. The config holds triggers for the wheel and no other mapping.
3. **Background poll (decided, Nov 28: dropped).** Agent status stays correct wherever the wheel shows it:
   - While the wheel is open it is fetched every 1.5 s, as today.
   - On a press the wheel opens at once on what it saw the last time it was open, and a full fetch replaces that. With 18 agents the full fetch (`hc ls --json`, then `hc get` for each) took 211 to 439 ms when I timed it (n = 3). For that long a wedge can show an old state, or an agent that has since gone.
   - Answers are safe during that window. The wheel already locks the answer buttons until the fetch confirms the question ("Checking that this is still what it asks…").
   - Between presses nothing reads agent status. The poll's other consumers were the Agents page and the haptic knock, and both are dropped.
   - The one thing that goes stale is the agent the middle of the wheel goes back to. It becomes the agent that was in front at the last wheel use, which is wrong if I switched inside Herdr since.

   If the first third of a second or the stale middle bothers us in use, `hc events --json` is the fix I would try: one long-running process that reports changes, in place of a process started every 4 seconds. I have read its help text and not its output.

4. **Setup panel (decided, Dec 2).** One minimal native panel in the wheel's look. No Herdr mod.
5. **How it is distributed (decided, Nov 28).** Source install only.
6. **Fallback when a mouse button does not reach macOS (closed by the test).** Not needed on the 3S. For other mice it is the keyboard trigger, and no HID++ code goes in the repo.

7. **Which MX Master 4 button opens the wheel (decided, Dec 2).** Button 5, the gesture button. With MouseHerdr quit I listened while it was pressed and saw button 5 go down 14 times, with the Options+ app open. The config lists 4 (forward, for the 3S) and 5.

## Build order

1. Create the repo, copy the carried files and tests, get `swift test` green. Done (`55464de`).
2. Add the triggers, the Escape hot key, config, wiring and `install.sh`. Done (`a2ea9a9`). macOS accepted a bare Escape hot key when I registered one for an instant.
3. Add the setup panel. Done (`039a3c7`), checked from pictures drawn with `--snapshot-setup` (`setup-panel.png` and `setup-panel-first-run.png` in this folder).
4. Write the README. Done, in the same commit.
5. Split `Agents.swift` by type, moves only. Done (`db0926a`). I compared the six new files with the old one line by line.
6. Cut over. Done on Dec 2. `./install.sh` made the local certificate, signed, installed and opened the app, and left the keychain list as it was. After Accessibility was granted the log read:

```console
11:46:31.334 mouse button tap started
11:46:38.323 agents: herdr-core running, 20 agents
11:46:44.081 agents: focusing t117 (LEARNING DNS / claude fork)
```

   So a button opened the wheel and a click on it jumped to an agent.

Still not exercised: a keyboard shortcut as a trigger, Escape closing the wheel, recording a trigger in the setup panel, start at login, answering a question from the wheel in this build, and the MX Master 3S (the MX Master 4 was the mouse connected).

Not carried yet: `--preview-ring` and `--snapshot-ring`, the fork's flags for posing the wheel.

The new repo lives outside this task folder, at `~/personal/agent-wheel`, and is pushed. The worktree branch `chore/mouse-herdr-minimal-rewrite` has no commits.
