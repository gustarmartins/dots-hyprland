# Automatic music EQ

Super+I → Audio → Automatic music EQ controls `music-eq.service`.
The master switch stops/starts the watcher and hides its feature UI when off.
`music-eq status` reports service state, active output device profile, live
selection rationale, MusicBrainz cache status, and available hardware sinks.
`music-eq disable` stops the watcher and restores the prior preset if it still
owns the current selection.

## Modular architecture (James Control parity)

The engine lives in `dots/.local/lib/music-eq/`:

- `styles.py` — 11 canonical musical styles (`Rock`, `Electronic`, `Vocal pop`,
  `Synth pop`, `Disco`, `K-pop`, `Anime`, `Latin`, `Rap`, `Acoustic`,
  `Atmospheric`), ~140 genre/tag tokens, curated offline artist priors, and
  local osu! beatmap/folder metadata recovery when an MP3 lacks tags.
- `musicbrainz.py` — HTTPS-only MusicBrainz recording tag lookup (1.1 s rate
  limit, strict version/duration/album disambiguation, 30-day local disk cache
  under `~/.cache/music-eq/musicbrainz-cache.json`, automatic offline backoff).
  No AI/Gemini background calls are made.
- `catalog.py` — Modular device profiles, optional multi-mode preset catalogs
  (e.g. ANC ON/OFF), pool selection (`smart`, `daily`, `drc`, `genres`,
  `artists`, `sessions`, `spatial`, or `collection:<name>`) with `Prefer` vs
  `Only`, spatial exclusion by default, and the `SmartSelection` cascade.

### Selection precedence

1. Exact local recording `file_rules` (Jukebox / mpv `file://` paths).
2. User’s remembered preset for this exact song + device (`remember-song`).
3. Explicit `tracks` rule (exact artist + title, preserving version suffixes).
4. User’s remembered preset for this artist + device (`remember-artist`).
5. Reviewed listening sessions & artist tracks (when present in the device catalog).
6. Song style from player genre / MusicBrainz recording tags / reviewed offline
   recording tags (specific recording tags override broad `"pop"` tags), resolved
   via the device’s `style_presets` or preset catalog.
7. Artist session or explicit `artist_rules`.
8. Curated offline artist style fallback (when `artists` is enabled).
9. Explicit `genre_rules` (when `genres` is enabled).
10. Device `fallback` (Daily baseline). When MusicBrainz returns recording tags
    shortly after a Daily fallback load, the watcher refines immediately without
    waiting out the same-song cooldown.

### Starting with your own preset list

Any user can enable Automatic music EQ in **Super+I → Audio → Automatic music EQ**,
click **+ Add output**, select either a physical PipeWire sink or **Any audio
output (`*`)**, choose a **Daily baseline** EasyEffects preset, and optionally
map any of the 11 musical styles to their own presets. No device-specific rules
or personal files are required in this repository.

## Dependencies & behavior

Dependencies: EasyEffects with its local command socket, Python 3,
`python-gobject`, Playerctl GI bindings, WirePlumber (`wpctl`), PipeWire
(`pw-dump`), a user D-Bus session, and systemd. No API keys or streaming
credentials are needed.

- **Auto-switch on output change (`device_baseline`, default on)**: When you
  switch audio outputs (hotplug, wake from sleep, or selecting another sink)
  while no music player is active — including games, browsers, or idle — `music-eq`
  automatically loads the active output profile's Daily baseline (configured
  `fallback` or catalog `is_daily` entry, adapted to the active headset mode).
  A manual preset pick on that output is held until you switch to another output
  or start a song in a tracked player.
- Preserves final `limiter#0` output gain when present and snapshots exposed live controls
  before the first automatic change.
- Manual preset selections survive pause/resume, metadata gaps, player
  reconnects, and daemon restarts within the login session; they expire on a
  genuinely different song, source, or output device profile (or when clicking
  **Resume on this song**).
- Timed pause (`music-eq pause 30` / **Pause 30 min** in Super+I) holds the
  current preset without disabling the service and resumes automatically when
  the timer expires or when clicking **Resume AutoEQ**.
- **User-configurable Low-Latency app policy (`low_latency_apps`, per-device
  `low_latency_preset`, `low_latency_quantum`, `low_latency_rate`)**: When any
  configured app (defaults to `osu!`; add/remove any app in Super+I or via
  `music-eq add-low-latency-app`) outputs audio while no music player is
  playing, `music-eq` switches to that output device's zero-lookahead EQ
  preset, `__direct__` (routes the app's PipeWire stream directly to the
  hardware sink, skipping EasyEffects completely), or `__bypass__` (EasyEffects
  global bypass), and optionally applies that device's `low_latency_quantum`
  and `low_latency_rate` via `pw-metadata` (never overriding manually pinned
  clock settings). On app exit, PipeWire clock settings, stream links, and the
  prior preset/Daily baseline are restored cleanly.
- **Eden / Eglantine EQ** in Super+I → Audio saves a preset for the selected
  output and headset mode. While the emulator plays, that preset takes priority
  on the shared EasyEffects output. A manual selection holds for the current
  game session. Normal selection resumes when the game stops. Choose **(Off)**
  to clear the rule for that mode. The CLI equivalent is
  `music-eq set-device-pref DEVICE_ID emulator_preset PRESET`.
- When `effect_input.spatial-surround` is idle with no running `mpv` stream,
  `music-eq` invokes `mpv-spatial release`.

## Validation

```sh
python -m unittest discover -s tests -p "test_music_eq*.py"
dbus-run-session -- python tests/music_eq_mpris.py
python tests/settings_catalog.py
xvfb-run -a -s '-screen 0 1400x950x24' dbus-run-session -- python tests/settings_ui.py
```
