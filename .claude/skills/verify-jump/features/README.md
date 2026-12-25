# Jump verification map

This directory is the maintained source for verifying what Jump users can do. Read this index first, then use the matching feature file as the recipe.

## Baseline preconditions

- `jumpctl build` succeeded for the current working tree.
- `jumpctl launch` printed `ready: 7 projects indexed`.
- `jumpctl doctor` exits 0.
- `PATH` and `$X` are set as `SKILL.md` describes.
- The seed has one search location, `$X/projects`, which contains `atlas` (GitHub remote), `ledger`, `notes`, `work/app`, `personal/app`, `mono` (with an inner `packages/ui`) and `not-a-project` (no marker).
- `$X/outside/scratch` is an explicit project. `$X/outside/second-root/beacon` is on disk but not configured.
- VS Code is the default editor and points at a stub. Cursor points at a missing file. Zed is not configured.

## Driving conventions

- Start each feature file from a new `jumpctl launch`. Bullets run in order and build on each other.
- Treat commands as literal. A `wait` that exits 0 is the assertion.
- Search also matches paths, and every path contains `private`, `tmp`, `jump`, `verify` and `projects`. Use the queries given here.
- `ui key` and `ui type` go to whatever has focus in Jump, as a real keyboard does.
- The pointer stays where `click` or `hover` leaves it, even after the launcher closes. That is deliberate: a real pointer rests there too.

## Proof and skip reporting

- Save a tree and a screenshot for UI proof. Save `data` output for anything written or launched.
- Name the feature ID and entry point with every artifact.
- Report a step you could not run with the command and its error. Do not report one entry point as proof of another.
- When a journey fails, report the failure. Do not change the journey so that it passes.

## Feature entry contract

Each file has an H1, one paragraph, then four H2 sections: `Sub-features`, `How to get to it (user POV)`, `Driving it with jumpctl` and `Gotchas`. Keep implementation details out.

## Features

- [Open and dismiss the launcher](./open-launcher.md) covers the hotkey, menu bar, second launch and every way to close.
- [Search and open a project](./search-and-open.md) covers matching, same-name projects, launching, failures and fallbacks.
- [Project actions menu](./project-actions.md) covers the launcher's per-project menu.
- [Search locations](./search-locations.md) covers first run, adding, removing, nested projects and rescans.
- [Manage projects](./manage-projects.md) covers the Projects table, explicit projects, missing projects and rebuilding.
- [Foreground checks](./foreground-checks.md) covers real activation, the real hotkey and focus return. Opt-in.
- [Preferences](./preferences.md) covers editors, the global shortcut, launch at login and the config folder.
