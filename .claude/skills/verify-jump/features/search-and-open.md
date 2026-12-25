# Search and open a project

A user types part of a project's name or path, presses Enter, and the project opens in their editor. If the editor cannot start, the launcher stays open and offers one that can.

## Sub-features

- `search-match` ranks projects by name and path.
- `search-same-name` shows the parent folder when two projects share a name.
- `search-pointer` selects the row under the pointer, but only once the pointer moves.
- `search-empty` offers a rescan or adding a project when nothing matches.
- `open-enter` and `open-click` launch the default editor and hide the launcher.
- `open-recent` lists a project under Recent only after a successful launch.
- `open-failure` explains a failed launch and offers installed editors, without changing the saved editor.

## How to get to it (user POV)

- Open the launcher and type. Press Enter, or click a row.
- With no query, use a Pinned or Recent project.
- Choose another editor from `Open With…` in the actions menu.

## Driving it with jumpctl

Preconditions: baseline.

- **Same name.** Search for `app`. Run `jumpctl show`, `jumpctl ui type app`, then `jumpctl ui wait --role text --contains "personal · "` and `jumpctl ui wait --role text --contains "work · "`.
- **No match.** Replace the query. Run `jumpctl ui set --role textfield --name "Search projects" --value zzz`, then `jumpctl ui wait --role button --name "Add Project"`. The text reads `No projects found for "zzz"`.
- **Open with Enter.** Search for `ledger` and press Enter. Run `jumpctl ui set --role textfield --name "Search projects" --value ledger`, `jumpctl ui wait --role text --name "1 result"`, `jumpctl ui key Return`, then `jumpctl data editor`. The last line is `$X/projects/ledger`. `jumpctl ui windows` lists nothing.
- **Recent.** Reopen the launcher. Run `jumpctl show`, then `jumpctl ui wait --role text --name RECENT` and `jumpctl ui wait --role text --name ledger`.
- **Open with a click.** Click the row. Run `jumpctl ui click --role text --name ledger`, then `jumpctl data editor`. There is a second `ledger` line, and `jumpctl data settings` shows `openCount` 2.
- **Failure.** Open `notes` in Cursor. Run `jumpctl show`, `jumpctl ui type notes`, `jumpctl ui wait --role text --name "1 result"`, `jumpctl ui key Tab`, `jumpctl ui press --role text --name "Open With…"`, `jumpctl ui press --role text --name Cursor`, then `jumpctl ui wait --role text --name "Could not open in Cursor"`. `jumpctl data settings` has no recent entry for `notes`.
- **Fallback.** Use the offered editor. Run `jumpctl ui press --role button --name "Open with VS Code"`, then `jumpctl data editor`. The last line is `$X/projects/notes`, and `defaultEditor` in `jumpctl data settings` is still `vscode`.
- **Pointer.** Move onto a lower row and press Enter. Run `jumpctl show`, `jumpctl ui type a`, `jumpctl ui wait --role text --name "7 results"`, `jumpctl ui hover --role text --name mono`, `jumpctl ui key Return`, then `jumpctl data editor`. The last line is `$X/projects/mono`.
- **Resting pointer.** Search again without moving the pointer. Run `jumpctl show`, `jumpctl ui type a`, `jumpctl ui wait --role text --name "7 results"`, `jumpctl ui key Return`, then `jumpctl data editor`. The last line is the first result, `$X/projects/personal/app`.
- **Moving within a row.** The pointer still rests on `mono`. Move it inside that row. Run `jumpctl show`, `jumpctl ui type a`, `jumpctl ui wait --role text --name "7 results"`, `jumpctl ui hover --role text --name mono`, `jumpctl ui key Return`, then `jumpctl data editor`. The last line is `$X/projects/mono`.

## Gotchas

- `data editor` proves the exact command and argument. It does not prove that the real VS Code opens the folder, because the bundled app path uses a different launch command. To prove that, clear the VS Code command in Settings first, and expect a real editor window on the user's screen.
- The launch is asynchronous. If `data editor` is behind, check that the launcher has closed before you read it again.
