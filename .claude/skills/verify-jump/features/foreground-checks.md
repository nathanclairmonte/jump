# Foreground checks

A user presses the shortcut in one app, uses Jump, and lands back in the app they came from. This part depends on macOS itself, which a background launch stands in for.

## Sub-features

- `real-hotkey` registers the global shortcut with macOS.
- `real-focus` makes Jump the active app when the launcher opens.
- `focus-return` gives focus back to the previous app when the launcher closes.
- `real-blur` hides the launcher when another app takes focus.

## How to get to it (user POV)

- Press the global shortcut while another app has focus.
- Switch apps while the launcher is open.

## Driving it with jumpctl

Preconditions: the user agreed to a short run and is not typing. Jump takes the screen and keyboard for about 10 seconds.

- **Start.** Run `jumpctl launch --foreground`, `open -a Finder`, then `jumpctl ui state`. It prints `inactive`.
- **Hotkey and focus.** Run `jumpctl ui hotkey Ctrl+Alt+Shift+F12`, `jumpctl ui wait --role textfield --name "Search projects"`, then `jumpctl ui state`. It prints `active`.
- **Focus return.** Run `jumpctl ui key Escape`, then `jumpctl ui state`. It prints `inactive`, and Finder is the active app again.
- **Blur.** Run `jumpctl show`, `open -a Finder`, then `jumpctl ui wait --role textfield --name "Search projects" --gone`.
- **Finish.** Run `jumpctl stop`.

## Gotchas

- Run these only for a change to activation, hotkey registration or hiding. Use a background launch for everything else.
- `another app took focus`, or characters you did not send, means someone used the Mac. It is not a product failure. Start again when `jumpctl ui idle` shows several seconds.
- Do not send `Ctrl+Alt+Space`, which opens the user's own Jump.
