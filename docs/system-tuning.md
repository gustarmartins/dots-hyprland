# System tuning

Super+I → System tuning shows optional Arch Linux profiles. Each card compares a live value or a configuration check with the profile. “Detected” describes the check. A distribution package, administrator or another tool can supply the same value. “Different” is a valid configuration. “Partial” means part of the check matches. Choose profiles individually.

| Profile | When it makes sense |
|---|---|
| Realtime group privileges | Investigate xruns and inspect the actual data thread before granting broad realtime and locked-memory limits. PipeWire can already obtain realtime scheduling through existing process limits, the portal or RTKit. Uses only the `realtime` group so `systemd-logind` audio ACLs stay intact. [PipeWire realtime module](https://docs.pipewire.org/page_module_rt.html) |
| PipeWire clock, resampling and dither | Tune for the rates, buffer sizes and sample formats used by a particular interface. Greater resampling quality can increase CPU demand. Applying or removing an audio profile interrupts playback. |
| osu! stream rule | An opt-in experiment for a matching game stream. Check the negotiated graph and stream properties, audio errors and frame times on that machine. |
| USB audio, HID and HDA power | Useful for repeatable wake-related dropouts. The profile includes all matching devices in both USB classes and Intel HDA power saving. Prefer a device-specific rule for one faulty peripheral. [USB power management](https://docs.kernel.org/driver-api/usb/power-management.html) |
| NTSYNC, GameMode, memory maps and file limits | Check runner support and the limiting resource per game. Arch already raised its default map count and hard open-file limit; the file-limit profile only raises the hard limit so `select()`-based programs stay safe. [Arch map-count change](https://archlinux.org/news/increasing-the-default-vmmax_map_count-value/) |
| Split locks, watchdog and hardware timer access | These affect protection, freeze diagnosis or power use across the machine. Reserve changes for a diagnosed workload. [Kernel sysctls](https://docs.kernel.org/admin-guide/sysctl/kernel.html) · [Lockup detectors](https://docs.kernel.org/admin-guide/lockup-watchdogs.html) |
| Transparent huge pages | The profile requests huge pages for advised mappings. Those allocations can still reclaim and compact memory synchronously. Measure latency under the intended memory load. [Kernel THP guidance](https://docs.kernel.org/admin-guide/mm/transhuge.html) |
| Kernel preemption and scheduling services | Review kernel support, existing services and their ownership. Changing the boot option affects future boots. |
| TCP BBR and fq pacing | Pairs BBR with `sch_fq` pacing for TCP senders without setting an unconfigured CAKE bottleneck bandwidth or enabling server-side TCP Fast Open on clients. Measure latency under load before changing it. [Linux TCP controls](https://docs.kernel.org/networking/ip-sysctl.html) |
| Storage queues | Compare supported alternatives per drive during a representative I/O workload. The local profile uses none for NVMe. CachyOS's published rule uses kyber. [Linux I/O scheduler selection](https://docs.kernel.org/block/switching-sched.html) · [CachyOS rule](https://github.com/CachyOS/CachyOS-Settings/blob/master/usr/lib/udev/rules.d/60-ioschedulers.rules) |
| TRIM and package-cache maintenance | Check discard support and existing schedules. Cache retention affects the versions available for offline downgrade. |
| Swap readahead and dirty memory | Compare swap activity, storage latency and throughput against the current VM policy. Fixed byte limits interact with existing tuners and available memory. |

## Actions and history

The scanner runs as the signed-in user when the page opens or refreshes. The Arch setup installs the system action helper under `/usr/local/libexec/dots-hyprland`. System actions request authorization for that executable. A files-only installation can inspect profiles and use the three user audio profiles.

For new actions, `journalctl -t dots-tweaks` shows the profile, action and whether the helper finished or failed, subject to journal retention and read permissions. Refresh the panel for observed state. The earlier helper printed its result to the settings process. Older privileged invocations may be present under the journal identifier `pkexec`.

Replaced files can have backups in `/var/lib/dots-tweaks/backups` or `~/.local/state/dots-tweaks/backups`. A removal button performs the named operation. Removing a boot rule can leave the running kernel or a device using its existing value. Some profiles touch multiple files, limits or group memberships and lack automatic restoration of the previous state. Inspect backups and effective state before changing a profile that overlaps an existing configuration.
