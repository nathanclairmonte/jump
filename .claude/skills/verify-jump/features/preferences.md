# Preferences

A user chooses which editor opens projects, which shortcut summons Jump, and whether Jump starts at login.

## Sub-features

- `editor-default` chooses the editor for projects with no override.
- `editor-command` points Jump at an editor it did not find.
- `shortcut-rebind` records a new global shortcut, which works at once.
- `login-item` adds and removes the macOS login entry.
- `config-folder` reveals Jump's data folder.

## How to get to it (user POV)

- Choose `Settings` from the menu bar, then `Editors`, `Shortcuts` or `General`.
- Choose `Editor Settings` on a failed launch.
- Press Command and comma while a Jump window has focus.

## Driving it with jumpctl

Preconditions: baseline.

- **Point Zed at a command.** Run `jumpctl ui tray Settings`, `jumpctl ui press --role button --name Editors`, `jumpctl ui press --role button --name "Edit command" --nth 1`, `jumpctl ui wait --role text --name "Zed command"`, `jumpctl ui set --role textfield --name "/Applications/Editor.app" --value "$X/bin/editor"`, `jumpctl ui press --role button --name Save`, then `jumpctl ui wait --role button --name "Edit command"`. One `Edit command` button is left, for Cursor.
- **Make Zed the default.** Run `jumpctl ui press --role button --name Zed`, then `jumpctl data settings`. `defaultEditor` is `zed`.
- **Rebind.** Run `jumpctl ui press --role button --name Shortcuts`, `jumpctl ui press --role button --name Change`, `jumpctl ui wait --role button --name "Record a new shortcut"`, `jumpctl ui key Ctrl+Alt+Shift+F11`, `jumpctl ui click --role button --name Save`, then `jumpctl ui wait --role text --name "Shortcut updated"`.
- **Use the new shortcut.** Run `jumpctl ui hotkey Ctrl+Alt+Shift+F11`, `jumpctl ui wait --window launcher --role textfield --name "Search projects"`, then `jumpctl ui key Escape`.
- **Login item on.** Run `jumpctl ui press --role button --name General`, `jumpctl ui press --role checkbox --row "Launch at login"`, then `ls "$X/home/Library/LaunchAgents"`. It lists `Jump.plist`.
- **Login item off.** Run `jumpctl ui press --role checkbox --row "Launch at login"`, then `ls "$X/home/Library/LaunchAgents"`. It lists nothing.
- **Config folder.** Run `jumpctl ui press --role button --name "Open folder"`, then `jumpctl data open`. The last line ends with `Library/Application Support/jump`.

## Gotchas

- `Save` in the recorder needs `click`. `press` moves focus first, which cancels the recording.
- The two switches in `General` have no accessible name. Match them by `--row`.
- The login entry proves what Jump writes. It does not prove that macOS starts Jump at the next login.
- A shortcut that another app owns can still show `Registered`, because macOS lets several apps register one combination.
