# dots-hyprland

A customized Arch Linux + Hyprland (Lua) + Quickshell (`illogical-impulse`) desktop suite, originally derived from [`end-4/dots-hyprland`](https://github.com/end-4/dots-hyprland) and extended with desktop/laptop power & sleep management, low-latency audio/music tooling, display & VRR controls, per-monitor typography, Wayland `greetd` login (`ii-greeter`), system tuning profiles, and memory/build-quota integrations.

## Highlights

- **Hyprland 0.57+ Lua configuration** with modular rules, animations, liquid-glass / desktop effects presets, VRR policy controls (`vrrctl`, `refresh-displays`, `sunshine-display`), and touchpad gestures.
- **Quickshell (`illogical-impulse`) UI** with searchable **Super+I** Settings, **Must-Have Tweaks** / System Tuning (`tweaksctl`), Lock & Power / Sleep toolkit (`sleepctl`), Font Profiles (`fontctl` + per-monitor Kitty sizing), Auto-EQ & Music Loudness (`music-eq`, `music-loudness`), DankCalendar integration, Dock & Workspace controls, and Memory / Build Quota panels.
- **Native Wayland Greeter (`greeter/`)** using `greetd` + `Quickshell.Services.Greetd` (`ii-greeter-sync`, `pc-unlock`).
- **Arch Linux installer (`./setup`)** supporting both `x86_64` and `aarch64` builds.

## Machine-Specific Overrides

This repository is intentionally generic. Keep machine-specific monitor layouts, personal ADB device catalogs, and private configs outside the repo:

- Monitor geometry: `~/.config/hypr/monitors.lua` or `~/.config/hypr/custom/monitors.lua`
- Wireless ADB device catalog: `~/.config/adbc/devices.json` (see `dots/.config/adbc/devices.example.json`)
- Extra game window classes: `~/.config/hypr/custom/game_classes.txt`
- Notes vault path: `NOTES_VAULT` / `NOTES_BRAIN_DIR` environment variables

## Quick Install (Arch Linux)

```bash
./setup install
```

See [PROFILE.md](PROFILE.md) and [`docs/`](docs/) for module documentation, architecture notes, and isolated regression tests (`tests/`).

## License & Upstream Attribution

This project is licensed under the **GNU General Public License v3.0** — see [LICENSE](LICENSE) and [`licenses/`](licenses/).

Based on [`end-4/dots-hyprland`](https://github.com/end-4/dots-hyprland) (GPL-3.0) with substantial modifications and additions maintained independently in this repository.
