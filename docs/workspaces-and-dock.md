# Workspaces & dock

Open **Super+I → Workspaces & dock** and turn on **Show application dock**. The layout starts opposite each display’s QS bar. Choose a fixed edge and a start, center or end alignment for another placement. Under **Customize a display**, click an edge of the monitor diagram to choose the edge and alignment together. The line marks the QS bar and the pill marks the dock. Overrides follow the output name across disconnects and shell restarts.

## What changed in the inherited dock

| Previously | Current behavior |
| --- | --- |
| The dock always occupied the bottom edge, including when the bar used it. | Placement uses the bar’s effective edge on each output. A shared edge gives the bar the outer lane and the dock the next lane. Pinning there reserves their combined depth once. |
| A session pin affected every monitor, and focus on another display could hide an empty workspace’s dock. | Each display has its own pin, timer, empty-workspace check and fullscreen policy. The overview button opens on the display where it was pressed. |
| The preview surface spanned the monitor and assumed a window above a horizontal row. | The preview attaches to the app button, opens inward and stays on-screen. Window thumbnails exist while a preview is open. Long app strips and preview groups scroll. |
| Super+I required desktop IDs. Window classes and launcher IDs could produce separate entries, and a malformed ignore pattern could interrupt grouping. | The picker resolves installed launchers and StartupWMClass aliases. Users can add, reorder and remove pins by name. Invalid saved patterns are skipped at runtime. |
| The dock slid on one axis, independently of the overview’s preset-specific motion. | The dock and overview share the active motion profile. The dock surface follows the QS glass material, tint, blur, adaptive foreground and opaque fallback. |

## Choosing applications

- **Search installed apps** finds launchers by display name or ID.
- **Fetch open apps** takes one Hyprland snapshot on press. The results show the window count. Fetch again to refresh. For apps without an installed launcher, **Pin while running** remembers their position and shows them whenever a matching window is open.
- **Use CryoD app usage** opts into a seven-day focused-time estimate. **Most used** reads that ranking on press. Choose **Pin** next to a suggestion to add it.
- Move pins earlier or later with the arrows. The close button removes a pin. Under **Customize a display**, **Customize pins here** begins with a copy of the shared order. **Use shared pins** returns the output to the shared list.
- Click an app in the dock to activate or cycle its windows. Middle-click launches another instance when the application supports it. Right-click toggles its pin for the applicable list. Hover previews include activation and close controls.

## Visibility and fullscreen

**Start pinned** reserves desktop space. The dock’s pin button changes the current session on one output. Its timer button keeps the dock visible there for one minute and can cancel early. **Show for one minute** in the display editor also works when the dock would otherwise be concealed. A timed reveal alone leaves tiled windows in place.

| Fullscreen setting | Result on that output |
| --- | --- |
| Hide in fullscreen | Release the dock surface, its input strip, previews and reservation. |
| Hide for solitary fullscreen | Yield to Hyprland’s solitary client, including a candidate blocked only by overlays or animation. This lets the compositor reconsider scanout after the dock disappears. |
| Reveal on hover | Keep a reveal target and tuck away the dock when the pointer leaves, including when pinned for the desktop. |
| Always visible | Show above fullscreen with no tiled-space reservation. |

A timed reveal takes precedence over the fullscreen choice. Locking clears the timer and releases dock surfaces. Disabling the dock also releases its reservations and stops its optional collector. Shared pins remain available to the Waffle taskbar.

## CryoD integration

Install the optional `tools/cryod-dock-usage` helper from **CryoManager Desktop** at `~/.local/bin/cryod-dock-usage`. When the native CryoD usage service is installed, the helper connects to its per-user socket. The dock holds the collection lease, and the native worker owns the seven-day SQLite ranking also available from CryoManager’s History page. An installation without the socket uses the Python 3 compatibility collector. Enable the existing Super+I CryoD integration and its foreground or visible-window feed. Enabling usage suggestions starts one unprivileged collector in the main shell. A settings window only requests a ranking when **Most used** is pressed.

The collector counts eligible intervals between consecutive daemon receipts from an active, unlocked, non-idle user session. The local database stores UTC day, app ID and focused milliseconds. A new history starts accumulating at opt-in. Turning off either integration stops the collector. The open-app button works independently with Hyprland and `hyprctl`.

## Shortcuts and verification

The dock exposes Quickshell IPC for optional user bindings. Supply an output name from the display selector. An empty output argument targets Hyprland’s focused monitor. Zero seconds cancels a reveal.

```sh
qs -c ii ipc call dock status
qs -c ii ipc call dock peek "" 60
qs -c ii ipc call dock togglePin ""
```

The private two-display regression runs with `dbus-run-session -- python3 -B tests/quickshell_bar_monitors.py --dock`. It exercises the production dock, bar, settings controls and fullscreen behavior with independent Wayland outputs. CryoManager Desktop’s `tools/test_dock_usage.py` covers receipt validation, continuity, daily totals and retention.
