# Project actions menu

A user opens a menu on a launcher row to pin, colour, reveal, exclude or open a project another way, with the keyboard or the mouse.

## Sub-features

- `menu-open` opens from the keyboard or the row's `⋯` button.
- `menu-keys` runs an action from its letter: P, U, C, G, F or R.
- `menu-submenu` drills into Open With, Set Editor Override and Set Color, and backs out one level at a time.
- `menu-pin` pins and unpins.
- `pin-reorder` drags a pinned card to a new place, and the keyboard keeps working afterwards.
- `menu-finder` shows the folder in Finder.
- `menu-recent` removes a project from Recent after a confirmation.
- `menu-exclude` hides a project from search.

## How to get to it (user POV)

- Press Tab on the selected row or pinned card.
- Click `⋯` on the selected row or pinned card.
- Drag a pinned card onto another one.

## Driving it with jumpctl

Preconditions: baseline.

- **Open by keyboard.** Run `jumpctl show`, `jumpctl ui type atlas`, `jumpctl ui wait --role text --name "1 result"`, `jumpctl ui key Tab`, then `jumpctl ui wait --role text --name "Open in GitHub"`. Only `atlas` has that item.
- **Pin by letter.** Run `jumpctl ui key P`, then `jumpctl data settings`. `pinnedOrder` has one id.
- **Submenu and back.** Run `jumpctl show`, `jumpctl ui key Tab`, `jumpctl ui press --role text --name "Set Color…"`, `jumpctl ui wait --role text --name "SET COLOR"`, `jumpctl ui key Escape`, then `jumpctl ui wait --role text --name "Set Color…"`. The first Esc returns to the main menu.
- **Colour.** Run `jumpctl ui press --role text --name "Set Color…"`, `jumpctl ui press --role text --name Teal`, then `jumpctl data settings`. The override has `"color": "teal"`.
- **Finder.** Run `jumpctl show`, `jumpctl ui key Tab`, `jumpctl ui key F`, then `jumpctl data open`. The last line is `$X/projects/atlas`.
- **Remove from Recents.** Open `ledger`, then remove it. Run `jumpctl show`, `jumpctl ui type ledger`, `jumpctl ui wait --role text --name "1 result"`, `jumpctl ui key Return`, `jumpctl show`, `jumpctl ui wait --role text --name RECENT`, `jumpctl ui key Down`, `jumpctl ui key Tab`, `jumpctl ui key R`, `jumpctl ui wait --role text --name "REMOVE FROM RECENTS?"`, `jumpctl ui press --role text --name Remove`, then `jumpctl ui wait --role text --name RECENT --gone`.
- **Exclude.** Run `jumpctl show`, `jumpctl ui type notes`, `jumpctl ui wait --role text --name "1 result"`, `jumpctl ui key Tab`, `jumpctl ui press --role text --name "Exclude from Search"`, then `jumpctl ui wait --role text --name "0 results"`.
- **Open by mouse, then use a letter.** Run `jumpctl show`, `jumpctl ui type mono`, `jumpctl ui wait --role text --name "1 result"`, `jumpctl ui click --role button --name "Open actions" --row mono`, `jumpctl ui wait --role text --name "Copy path"`, `jumpctl ui key P`, then `jumpctl data settings`. `pinnedOrder` has a second id.
- **Reorder, then type.** Run `jumpctl show`, `jumpctl ui wait --role text --name PINNED`, `jumpctl ui drag --contains atlas --to mono`, `jumpctl ui type ledger`, `jumpctl ui wait --role text --name "1 result"`, then `jumpctl data settings`. The two `pinnedOrder` ids have swapped. Do not reopen the launcher or click the search field between the drag and the typing.
- **Drop in the same place, then type.** Run `jumpctl show`, `jumpctl ui wait --role text --name PINNED`, `jumpctl ui drag --contains atlas --to atlas`, `jumpctl ui type ledger`, `jumpctl ui wait --role text --name "1 result"`, then `jumpctl data settings`. `pinnedOrder` is unchanged.
- **Cancel a drag, then type.** Run `jumpctl show`, `jumpctl ui wait --role text --name PINNED`, `jumpctl ui drag --contains atlas --to mono --escape`, `jumpctl show`, `jumpctl ui type ledger`, `jumpctl ui wait --role text --name "1 result"`, then `jumpctl data settings`. `pinnedOrder` is unchanged. Esc also closes the launcher.

## Gotchas

- A pinned card is one accessible button, such as `atlas Open actions Unpin`. Its inner buttons cannot be matched. Reach its menu with arrow keys and Tab.
- `Copy path` replaces the user's clipboard. Run it only when it is the behaviour under test, and tell the user.
- `Open in GitHub` opens the user's real browser, because it does not go through the stub. Prove the item is present and check `githubUrl` in `jumpctl data index` instead.
- A drag that starts while the launcher is still resizing can miss the card. Check `pinnedOrder` before you trust what follows a reorder.
