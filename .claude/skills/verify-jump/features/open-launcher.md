# Open and dismiss the launcher

A user summons the launcher from anywhere, types straight away, and dismisses it to return to the app they came from.

## Sub-features

- `open-second-launch` shows the launcher when Jump is started again.
- `open-hotkey` toggles the launcher with the global shortcut.
- `open-menu-bar` shows it from the menu bar.
- `open-focus` puts the cursor in the search field with an empty query.
- `close-escape` hides it.
- `close-blur` hides it when another window takes focus.

## How to get to it (user POV)

- Open Jump again from Applications while it is running.
- Press the global shortcut.
- Choose `Open Launcher` from the menu bar icon.

## Driving it with jumpctl

Preconditions: baseline.

- **Second launch.** Start Jump again. Run `jumpctl show`. It prints `launcher is open`.
- **Focus.** Look for the cursor. Run `jumpctl ui tree`. The `Search projects` textfield is `focused` and has no value.
- **Escape.** Press Esc. Run `jumpctl ui key Escape`, then `jumpctl ui windows`. No window is listed.
- **Hotkey opens.** Press the shortcut. Run `jumpctl ui hotkey Ctrl+Alt+Shift+F12`, then `jumpctl ui wait --role textfield --name "Search projects"`.
- **Hotkey closes.** Press it again. Run `jumpctl ui hotkey Ctrl+Alt+Shift+F12`, then `jumpctl ui windows`. No window is listed.
- **Menu bar.** Choose the item. Run `jumpctl ui tray "Open Launcher"`, then `jumpctl ui wait --role textfield --name "Search projects"`.
- **Blur.** Give another window focus. Run `jumpctl ui tray Settings`, `jumpctl ui wait --window settings --role button --name General`, then `jumpctl ui windows`. Only `Jump Settings` is listed.

## Gotchas

- A background launch proves what Jump does when the hotkey fires. It does not prove that macOS accepts the registration, or that focus goes back to the previous app. Use [foreground checks](./foreground-checks.md) for those.
- Opening a second time clears the previous query and selection. This is intended.
- `ui tray` runs the menu item without opening the menu, so the user's screen stays clear.
