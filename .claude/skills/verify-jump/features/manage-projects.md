# Manage projects

A user reviews every known project in Settings, edits how it appears, adds folders that a scan misses, and clears out stale entries.

## Sub-features

- `table-tabs` counts Active, Pinned, Recent, Explicit, Missing and Excluded.
- `table-search` filters by name, path or tag.
- `edit-details` saves an alias, tags, colour and editor override.
- `explicit-add` keeps a folder listed even without a project marker.
- `exclude-restore` hides a project from the launcher and brings it back.
- `missing` keeps a referenced project whose folder is gone.
- `rebuild` drops everything that is no longer on disk.

## How to get to it (user POV)

- Choose `Settings` from the menu bar, then `Projects`.
- Choose `Add Project` from an empty launcher search.
- Rebuild from `Settings`, then `General`.

## Driving it with jumpctl

Preconditions: baseline.

- **Open.** Run `jumpctl ui tray Settings`, `jumpctl ui press --role button --name Projects`, then `jumpctl ui wait --role button --name "Active 7"` and `jumpctl ui wait --role button --name "Explicit 1"`.
- **Edit details.** Run `jumpctl ui click --role popup --name "Project actions" --row notes`, `jumpctl ui press --role menuitem --name "Edit details…"`, `jumpctl ui set --role textfield --name notes --value "Field notes"`, `jumpctl ui set --role textfield --name "Add tags…" --value writing`, `jumpctl ui press --role button --name "Set color teal"`, `jumpctl ui press --role button --name Save`, then `jumpctl ui wait --role text --name "Field notes"` and `jumpctl ui wait --role text --name writing`. `jumpctl data settings` has the alias, tag and colour.
- **Filter by tag.** Run `jumpctl ui set --role textfield --name "Search projects by name, path, or tag…" --value writing`, `jumpctl ui wait --role text --name ledger --gone`, then `jumpctl ui set --role textfield --name "Search projects by name, path, or tag…" --value ""`.
- **Reject a bad folder.** Run `jumpctl ui press --role button --name "+ Add Explicit Project"`, `jumpctl ui set --role textfield --name "/Users/you/Projects/notes" --value "$X/nope"`, `jumpctl ui press --role button --name "Add Project"`, then `jumpctl ui wait --role text --name "folder not found: $X/nope"`.
- **Add an explicit project.** Run `jumpctl ui set --role textfield --name "/Users/you/Projects/notes" --value "$X/projects/not-a-project"`, `jumpctl ui press --role button --name "Add Project"`, then `jumpctl ui wait --role button --name "Explicit 2"`.
- **Exclude.** Run `jumpctl ui click --role popup --name "Project actions" --row ledger`, `jumpctl ui press --role menuitem --name "Exclude from Search"`, then `jumpctl ui wait --role button --name "Excluded 1"`.
- **Restore.** Run `jumpctl ui press --role button --name "Excluded 1"`, `jumpctl ui click --role popup --name "Project actions" --row ledger`, `jumpctl ui press --role menuitem --name "Restore to Search"`, then `jumpctl ui wait --role button --name "Excluded 0"`.
- **Missing.** Delete the edited project's folder and rescan. Run `rm -r "$X/projects/notes"`, `jumpctl ui tray "Rescan Projects"`, then `jumpctl ui wait --role button --name "Missing 1"`.
- **Rebuild.** Run `jumpctl ui press --role button --name General`, `jumpctl ui press --role button --name Rebuild`, `jumpctl ui wait --role text --contains "This discards the cached index"`, `jumpctl ui press --role button --name Rebuild`, `jumpctl ui press --role button --name Projects`, then `jumpctl ui wait --role button --name "Missing 0"`.

## Gotchas

- `Project actions` ignores `press`. Use `click`.
- Only a project that settings refer to becomes missing. An untouched project just disappears after a rescan.
- While a dialog is open, the page behind it is hidden from the tree. Wait for the dialog to close before you match a table row.
- `rm` only ever takes a path under `$X`. Check that `$X` is set first.
