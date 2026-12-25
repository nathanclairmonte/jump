# Search locations

A user tells Jump which folders to scan. Projects appear after a scan and disappear when their location is removed.

## Sub-features

- `first-run` opens Settings on a new install and guides the user from the launcher.
- `location-add` validates and scans a new folder.
- `location-edit` changes depth or path.
- `location-remove` drops only that location's projects.
- `nested` includes packages inside a project.
- `rescan` picks up changes on disk.

## How to get to it (user POV)

- Install and start Jump for the first time.
- Choose `Settings` from the menu bar, then `Search Locations`.
- Choose `Add Search Location` in an unconfigured launcher.
- Choose `Rescan Projects` from the menu bar, `Rescan all` in Settings, or `Rescan Projects` in an empty search.

## Driving it with jumpctl

Preconditions: baseline.

- **Open.** Run `jumpctl ui tray Settings`, `jumpctl ui press --role button --name "Search Locations"`, then `jumpctl ui wait --role text --contains "depth 3 · 6 projects"`.
- **Empty path.** Run `jumpctl ui press --role button --name "+ Add Location"`, `jumpctl ui press --role button --name "Add Location"`, then `jumpctl ui wait --role text --name "Enter a path or browse to a folder."`.
- **Add.** Run `jumpctl ui set --role textfield --name "/Users/you/Projects" --value "$X/outside/second-root"`, `jumpctl ui press --role button --name "Add Location"`, then `jumpctl ui wait --role text --contains "depth 3 · 1 project ·"`. `jumpctl data index` contains `beacon`.
- **Edit depth.** Run `jumpctl ui press --role button --name Edit --row "$X/outside/second-root"`, `jumpctl ui press --role button --name "Decrease scan depth"`, `jumpctl ui press --role button --name Save`, then `jumpctl ui wait --role text --contains "depth 2 · 1 project ·"`.
- **Nested.** Run `jumpctl ui press --role checkbox --name "Include nested projects"`, `jumpctl ui press --role button --name "Rescan all"`, then `jumpctl ui wait --role text --contains "depth 3 · 7 projects"`. The extra project is `mono/packages/ui`.
- **Rescan from the menu bar.** Create a project first. Run `mkdir "$X/projects/newcomer"`, `touch "$X/projects/newcomer/Cargo.toml"`, `jumpctl ui tray "Rescan Projects"`, then `jumpctl ui wait --role text --contains "depth 3 · 8 projects"`.
- **Remove.** Run `jumpctl ui press --role button --name "Remove location" --row "$X/outside/second-root"`, `jumpctl ui wait --role text --name "$X/outside/second-root" --gone`, then `jumpctl data index`. `beacon` is gone, and `newcomer` and the explicit project `scratch` should remain.
- **First run.** Run `jumpctl stop`, then `jumpctl launch --fresh`. It prints `first run, Settings is open`. `jumpctl data settings` prints `absent`.
- **First run from the launcher.** Run `jumpctl show`, `jumpctl ui press --window launcher --role button --name "Add Search Location"`, then `jumpctl ui wait --window settings --role button --name "Browse…"`.

## Gotchas

- **Known failure, 2026-12-24, version 0.1.5.** `location-remove` also drops every explicit project from the index, so `scratch` disappears from the launcher and the `Explicit` tab. Settings still lists it, and the next scan restores it. Keep reporting it until the product changes.
- `Browse…` opens the native macOS folder picker, which has no recipe yet. Type the path instead, and report the picker as not verified.
- The access-blocked state needs a folder that macOS privacy controls deny. The sandbox has none, so it is not verified.
