# Desktop feature integration

Super+I is the settings entry point for new desktop features. Provide a master
switch that stops background work owned by the integration, separate controls
for useful features, and a searchable settings destination. Hide optional feature
controls while disabled. Account setup, credentials and service infrastructure
belong in their owning application/helper; expose concise status and shortcuts.

Requests often start from the home directory. Inspect both this repository and the live
configuration before editing. Apply scoped changes to each, preserving unrelated
differences and other work. Do not publish account data, tokens or mail contents.

Treat task-specific Hyprland focus/activation guards as temporary. Revert your
own guards when the work finishes, restoring the exact previous settings while
preserving user configuration and concurrent changes.

Run relevant tests under `tests/`. QML UI tests use a disposable home and private
D-Bus session; keep them separate from the real desktop and mail accounts.

# Public repository privacy & git hygiene

This repository is public and must stay generic so any user can configure it for
their own machine. Keep personal/work-specific overrides in the private `arch-sync`
repo or untracked `~/.config` / environment variables — never in `dots-hyprland`.

- **Rewritten `origin/main` baseline (`57c4b42b`, 2026-12-02):** `origin/main` was
  history-scrubbed with `git-filter-repo` and stale pre-scrub branches/tags were
  deleted. **Never merge or push pre-scrub branches** (such as `bed00a21`, old
  `laptop`/`a810c691`, or un-rebased desktop clones) into `origin/main` — doing so
  would re-leak scrubbed history. Always transplant clean changes onto the new
  `origin/main` (e.g. a fresh branch off `origin/main` + scoped diff/cherry-pick).
- **Author email:** Keep commits in this repo on the GitHub noreply identity
  `gustarmartins <45127556+gustarmartins@users.noreply.github.com>`. Never commit
  with personal Gmail/Hotmail addresses.
- **Do not commit or re-introduce:**
  - Employer/company-specific tooling, alerts, or names (e.g. `CompanyPasswordAlerts.qml`,
    `docs/company-password-alerts.md`, `tests/company_password_ui.py`,
    `tests/test_password_audit.py`, or any work-specific scripts).
  - Real device hardware serials, monitor EDID serials, personal monitor models,
    personal hostnames, real personal LAN/Tailscale IPs, or personal names in
    scripts, configs, docs, tests, or skills.
  - Hardcoded `/home/<user>` paths — use `$HOME`, `Path.home()`, `~`, or `@HOME@`.
  - Backup snapshots (`*.bak`, `*.bak-*`, `*.old`).
- **Pre-push check:** Before pushing to `origin/main`, verify the commit ancestor
  includes `57c4b42b` (no pre-scrub history merged) and grep staged diffs for
  secrets, personal emails, hardcoded `/home/<user>` paths, real device/monitor
  serials, personal hostnames, and employer names.
