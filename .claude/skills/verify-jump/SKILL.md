---
name: verify-jump
description: Drives the real Jump desktop app on macOS to prove a change works. Use after changing the launcher, Settings, scanning, editor launch, hotkeys or menu bar, or when asked to run, test, screenshot or verify Jump.
---

# Verify Jump

Jump is a Tauri menu bar app: a Rust shell with two web views, the launcher and Settings. This skill builds an isolated copy, drives it in the background, and captures proof. The user can keep working while it runs.

Run every command from the root of the checkout you want to verify. Commands below use `jumpctl` and `$X`, so start each shell call with:

```sh
export PATH="$PWD/.claude/skills/verify-jump/scripts:$PATH"; X=$(jumpctl where)
```

## What is isolated

The user's installed Jump is usually running. The verification copy does not touch it.

| Shared resource | How the copy avoids it |
| --- | --- |
| Single-instance socket | A bundle identifier per checkout, set at build time |
| Settings, index, logs, login item | `HOME` points at the sandbox that `jumpctl where` prints |
| Keyboard, pointer and focus | A helper library, `scripts/background.m`, feeds input to Jump's own windows |
| Screen | Jump's windows stay behind every normal window |
| Global hotkey | Recorded inside the copy and never registered with macOS |
| Build output | `src-tauri/target/verify`, separate from `task dev` |
| Editor | VS Code's command setting points at a stub that logs its arguments |
| Finder and System Settings | A stub `open` on `PATH` logs its arguments |

One checkout runs one instance, and `launch` refuses a second. Instances from separate worktrees can run at the same time.

The helper loads only into the copy that `jumpctl` starts. AppKit and WebKit still handle every event, so focus inside Jump, hover, menus and shortcuts behave as they do for a user. It replaces only what belongs to macOS: which app is active, and whether the system accepts a hotkey. To prove those, use the [foreground checks](./features/foreground-checks.md).

## Launch

```sh
jumpctl build     # under a minute from nothing, about 10 seconds after an edit
jumpctl launch    # seeds the sandbox, starts Jump, waits for 7 indexed projects
```

`launch` prints `ready:` only when the scan has finished. The launcher window stays hidden until you run `jumpctl show`. Options:

- `--fresh` starts with no settings, for the first-run path.
- `--foreground` uses real focus, the real hotkey, and the shared keyboard and pointer. It interrupts the user, so ask first, and read the foreground checks before you use it.

`launch` always starts from a clean sandbox. The seed is `seed()` in `scripts/jumpctl`.

## Doctor

```sh
jumpctl doctor
```

This is read-only and exits 1 on any `FAIL`. It checks that the build matches the working tree, that the process and socket are ours, that the config folder is the sandbox, that accessibility access works, and that Jump is not the active app. Run it first when anything looks wrong.

## Drive

Read `features/README.md`, then follow the matching feature file. The main commands are:

```sh
jumpctl show                                   # open the launcher
jumpctl ui tree                                # list elements by role and name
jumpctl ui type ledger                         # type into the focused field
jumpctl ui key Tab                             # Return, Escape, Tab, Down, Meta+W, ...
jumpctl ui press --role button --name "Open actions" --row ledger
jumpctl ui wait --role text --name "1 result"  # waits up to 4 seconds
jumpctl ui hover --role text --name atlas      # move the pointer there and leave it
jumpctl ui drag --contains atlas --to mono     # drag one pinned card onto another
jumpctl ui hotkey Ctrl+Alt+Shift+F12           # press the global shortcut
jumpctl ui tray Settings                       # choose a menu bar item
jumpctl ui help                                # every command and match option
```

- Use `press` by default. Use `click`, a pointer click, for the `Project actions` button, for `Save` in the shortcut recorder, and to prove mouse behaviour.
- `--row TEXT` picks the control on the same visual row as that text.
- `--window launcher` or `--window settings` narrows matching when both are open.
- `press`, `click` and `set` wait up to 2 seconds for their target.
- The tree does not say which launcher row is selected. Prove it with a screenshot, or press Enter and read `jumpctl data editor`.
- An ambiguous match is an error that lists the candidates. Do not guess an `--nth`.

## Evidence

```sh
E=$(jumpctl evidence search-and-open)          # .claude/scratch/verify-jump/search-and-open
jumpctl ui tree > "$E/result.txt"
jumpctl ui shot "$E/result.png" --window launcher
jumpctl data settings > "$E/settings.json"     # also: index, editor, open, log
```

Proof standards:

- Go through the window, hotkey or menu bar. Do not edit `settings.json` or call a Tauri command to reach a state you claim to prove.
- Capture the action and the state after it, not only the last screen.
- Pair what is visible with what was written. Use `data settings` and `data index` for changes, and `data editor` for launches.
- The editor and `open` stubs prove which command Jump ran. They do not prove that VS Code or Finder accepts it. Say so when that matters.

## Cleanup

```sh
jumpctl stop
```

This stops only the processes that `jumpctl` started, by recorded pid, and removes the sandbox. Evidence stays in `.claude/scratch/verify-jump/`. Run it after every attempt, including failed ones. Never use `pkill jump`, because that also stops the installed app.

## Windows layout

A Mac cannot run the Windows build. To check Windows-only UI, use the browser preview with mock data:

```sh
export AGENT_BROWSER_SESSION=verify-jump
jumpctl preview                                # prints the launcher and Settings URLs
agent-browser open "$(jumpctl preview | head -1)"
agent-browser storage local set jump:devPlatform windows
agent-browser reload && agent-browser snapshot
agent-browser close && jumpctl stop
```

Set `jump:devData` to `empty` for the empty profile. The preview proves rendering only. It does not prove scanning, persistence, launching or anything in Rust. Windows shell and WSL behaviour stays unverified until someone runs it on Windows.

## Not covered

The native folder picker and macOS privacy prompts have no recipe. If the helper stops working after a macOS update, say so and fall back to a foreground run with the user's agreement.

The marketing site in `website/` is a separate app. Use `task check-web` and `website/README.md`.
