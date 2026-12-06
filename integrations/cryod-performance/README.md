# Performance panel backend

The Quickshell panel uses the desktop daemon’s existing focus status, workload inspection, Heavy history assessment and Heavy policy transactions. The installed focus-mode helper owns the Performance master and the combined high-clock and DMA latency preference. Opening a panel reads state. A saved classification grants no scheduling or freezer permission.

## December 3 panel and native changes

The Performance, Memory Tools and Build Quota pickers stay inside the sidebar surface. Larger lists support search, natural name sorting, scrolling and keyboard selection. Build lists retain the selected usage order by default. Performance status accepts each fresh CryoD sample in one update so a status-file replacement keeps an open picker enabled.

The current native project contains the window-target implementation and the installer-owned hardware helper. The public helper accepts an unprivileged `capabilities` query. Hardware changes work with an enabled legacy focus daemon when the updated helper is installed. Pinning still requires the native window-target protocol. The panel can browse driver choices on older installations and identifies which controls support writes. While viewing a CPU policy, it reads the selected governor from sysfs every three seconds. The helper compares the current value before applying or restoring a request. Build Quota retains ownership of build CPU placement and pauses.

Saved classifications can also use a closed application. QuickShell passes the selected desktop entry to the native launcher's read-only `--inspect-installed` operation. The helper verifies the definition and launch descriptor again before committing the Heavy rule. An installation that predates the new inspection command can still use existing rules and registered live windows.

## Earlier release inputs

The source patch targets the desktop release capture at CryoManager commit `287ddd5162b0d50112d751d186e7b277a400fcf9`. This is the historical patch for that capture. Subsequent staged releases already contain its window-target work. It also applies to the sealed freezer RC source `ec584f4ae` and its bound installer `7a823d9f8`. Pair it with the panel’s Python module at the following destination.

| Input in dots-hyprland | Destination |
| --- | --- |
| `integrations/cryod-performance/native.patch` | Apply at the CryoManager source root |
| `dots/.config/quickshell/ii/scripts/focus_panel.py` | Copy to `native/desktop/focus_panel.py` in that capture |

The patch adds the module to the build manifest and validation. The privileged helper imports the release-owned copy from its own directory. The Quickshell copy supplies unprivileged hardware discovery. The client selects the Arch public entry points when installed and otherwise uses the local runtime. Panel writes use the helper’s runtime lock and require noninteractive permission for `focus-mode-apply panel`. The release owner must qualify the changed local and Arch payloads and bind their new identities through the existing installer workflow.

The daemon advertises `window_target_version = 1`. On an older daemon the panel retains follow-focus CPU priority, the existing hardware switch and Heavy classifications. It shows the driver’s available choices and gates the new actions on backend support.

A pin includes the daemon generation, producer epoch, first continuous window sequence and slot, app ID, PID and process birth. The daemon resolves the pin through the authenticated window feed and its existing isolated-leaf CPU lease. An exited or unverified window retires that lease. A second window process in the scope makes a pin ineligible. Clearing the pin returns to follow-focus. Master off clears the pin and retires owned settings.

The CPU governor applies to a kernel cpufreq policy. The panel shows its logical CPUs, frequency domain and advertised limits. CPU boost applies system-wide. An AMD workload profile applies to the selected card and may require manual DPM. A lease records the device identity, previous values and requested values before writing. Restoration checks the same device and current values. A custom GPU profile and a userspace-controlled CPU clock retain their existing settings. The independent high-clock lease and custom GPU profiles cannot claim the card together.

## Qualification

`tests/policy_panels_ui.py` clicks the production tiles and dialogs on a private Qt display with fixture backends. Pass `--legacy-focus` for the older focus protocol and `--legacy-helper` for hardware readback without panel writes. `tests/test_policy_panels.py` exercises hardware ownership on disposable files and the installed Build Quota dispatcher against private policy and queue state. Set `CRYOD_HEAVY_STORE_FIXTURE` to the upstream `heavy_policy_store_fixture` binary to include the native Heavy rule storage test.

`tests/cryod_window_target.c` feeds the patched release decoder inventories from a disposable process and checks the native target matcher. Coverage includes window reordering, shared scopes, reusing an exited window’s address, a missing inventory, a publisher change and legacy focus-history semantics. Build it with the patched `native/desktop` and `app/src/main/cpp` include directories, `-D_GNU_SOURCE` and `-ljson-c`.
