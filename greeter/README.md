# `ii-greeter` — Native Wayland Material 3 Login Screen (`greetd` + `Quickshell`)

Zero-Xorg display manager integration for `dots-hyprland` (`illogical-impulse`), built on [`greetd`](https://git.sr.ht/~kennylevinsen/greetd), isolated `Hyprland` Lua (`0.57+`), and `Quickshell.Services.Greetd`.

## Why it replaces SDDM (X11)
- **Pure Wayland** — no legacy Xorg server for the greeter (`xwayland = { enabled = false }`).
- **True extended multi-monitor layout** — reuses your active Hyprland monitor geometry (resolution, refresh rate, scale, and color/HDR flags from `~/.config/hypr/monitors.lua`).
- **Single login prompt & locked primary focus** — only the primary display gets `WlrKeyboardFocus.Exclusive` and the PIN/password dock (`follow_mouse = 0`). Secondary displays render an atmospheric blurred wallpaper + optional ambient clock with zero duplicate PIN boxes; clicking them returns focus to the primary display.
- **Native `illogical-impulse` aesthetic** — automatically mirrors your active wallpaper, Material You `colors.json` palette, expressive `Space Grotesk` / `Inter Variable` typography, triple-island bottom dock, and animated Material 3 geometric password glyphs (`PinShapeGlyph.qml`).
- **PAM parity** — keeps `pam_gnome_keyring.so` and `pam_kwallet5.so` auto-unlock hooks matching `/etc/pam.d/sddm`.
- **Zero-lockout safety** — `ii-greeter-launch` falls back automatically to `tuigreet` if the graphical greeter ever exits before launching a session, and SDDM stays installed with its original config untouched.

## Dependencies
- `greetd`
- `greetd-tuigreet` (automatic emergency fallback)
- `hyprland` (`0.57+` Lua config)
- `quickshell` with `Quickshell.Services.Greetd`

## Install & Activate
```bash
./install.sh             # stage files, sync palette/wallpaper, keep current DM
./install.sh --activate  # switch display-manager from sddm to greetd
```

## Sync & Customize
Configure in **Super+I → Lock & power → Wayland login screen (`ii-greeter`)**, or via CLI:
```bash
ii-greeter-sync --status
ii-greeter-sync --set expressiveShapes=true --set showSecondaryClock=true
ii-greeter-sync --disable-sync   # stops ii-greeter-sync.path background watcher
ii-greeter-sync --enable-sync    # re-enables auto-sync on wallpaper/palette change
```

Preferences live in `~/.config/illogical-impulse/greeter.json`. Public read-only theme snapshots synced for the `greeter` user live in `/var/cache/ii-greeter/` (no secrets, tokens, or `/home` access needed).

## Preview (without switching DM)
```bash
quickshell -p /usr/share/ii-greeter/shell.qml
```
When `Greetd.available` is `false`, `ii-greeter` runs safely in `PREVIEW` mode (power actions suppressed).

## Remote unlock from Android (`pc-unlock`)
Installed to `/usr/local/bin/pc-unlock`. Run interactively over SSH/Tailscale from Termux, Termux:Widget, Haven, or any Android SSH client:

```bash
ssh -t <user>@<tailscale-ip> pc-unlock           # auto-detects greetd login, Super+L lock, or locked keyring
ssh -t <user>@<tailscale-ip> pc-unlock --status  # read-only check of DM, screen lock, and keyring state
ssh -t <user>@<tailscale-ip> pc-unlock --keyring # unlock login.keyring only
```

- Refuses non-TTY piped input; never stores, echoes, logs, or passes secrets in argv/env.
- Uses official `greetd-ipc(7)` (`$GREETD_SOCK`) for post-reboot login (unlocking `gnome-keyring`/`kwallet5` via PAM), `libpam` + `loginctl unlock-session` for in-session locks (honored by `LockScreen.qml` strictly via root-owned `org.freedesktop.login1.Session.Unlock` while locked), and `gnome-keyring-daemon --unlock` for keyring-only unlock.

## Rollback to SDDM
```bash
./rollback-to-sddm.sh
# or: sudo systemctl disable --now greetd && sudo systemctl enable --now sddm
```
