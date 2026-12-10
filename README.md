# Overview

An [Omarchy](https://github.com/omacom/omarchy) shell plugin with two ways to move between windows.

**Open apps** is a Command-Tab style row, centered on the screen where you pressed the keys. It lists every app, on every workspace and monitor. The first press lands on the previous app. Each app is one card: its most recently focused window.

**All windows** opens on every screen at once. Each screen shows only the windows on that screen, grouped by workspace and centered. A screen with nothing open says so. A click that is not on a card closes every screen.

Screen names come from the monitor's own model. Two panels with the same model keep the connector (`DP-1`, `eDP-1`) so they can be told apart.

## Install

```bash
omarchy plugin add https://github.com/AviatorJLat/omarchy-overview.git --enable
```

Plugins run unsandboxed inside the shell. Read the code before you enable it.

The install does not bind keys. Add these to `~/.config/hypr/bindings.lua`:

```lua
-- Super+Alt+Tab was "Next window in group". It now cycles every open app.
o.rebind("SUPER + ALT + TAB", "Next app", { ipc = "jlat.overview.cycle" })
-- Super+Alt+Shift+Tab was "Previous window in group".
o.rebind("SUPER + ALT + SHIFT + TAB", "Previous app", { ipc = "jlat.overview.cycleBack" })
o.bind("SUPER + ALT + code:49", "Show all windows", { ipc = "jlat.overview.expose" })
```

`o.rebind` is required. A plain `o.bind` would leave the old group action on the same chord, and both would fire.

Group navigation stays on Super+Ctrl+Left/Right and Super+Alt+scroll. Alt+Tab still cycles windows on the current workspace only.

`code:49` is the grave key, above Tab. Reload Hyprland after saving the file.

## Keys

| Keys | Action |
| --- | --- |
| Super+Alt+Tab | Next app |
| Super+Alt+Shift+Tab | Previous app |
| Super+Alt+` | All windows, on every screen |
| Enter | Open the highlighted window |
| Esc, or a click outside the cards | Close |
| Arrow keys | Move through the cards |

## License

MIT
