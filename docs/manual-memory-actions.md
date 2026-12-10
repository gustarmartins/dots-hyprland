# Manual memory actions on a desktop

Open **Super+I → Memory Tools**. **Manual defaults** shows the selected
writeback mode, compressor tier, page age and page budget. The Recompress tile
runs the selected tier and page selection. Right-click cycles through Zstd 3,
9 and 15.

The **ZRAM writeback** tile shows the request its primary click will submit.
For example, **Idle · 900 s** uses that idle-age cutoff. **Auto · bypasses
guarded quota** can write after the guarded allowance is spent. The tooltip
shows how much of the allowance has been used. Holding right-click selects
the all-eligible pass regardless of the primary selection.

| What you want to do | Action | What it affects |
|---|---|---|
| Reclaim a running app’s private pages | Tick its rows in `vminfo --manager` and press **f**. **u** faults private pages back in. | The selected processes stay runnable. An app can touch pages again immediately. Swapped shared guest memory can remain after private `VmSwap` falls. |
| Pause an app while reclaiming memory | Select the app and press **p** to park. Use **o** to release the park. | The park holds the selected processes stopped until release. |
| Recompress pages already in ZRAM | Use **Recompress**, `memory-tools.sh recompress-run` or **r** in vminfo. | Eligible slots across the device. Process selections have no effect on this pass. |
| Write the widest eligible set to backing storage | Use **Auto** in Memory Tools, `writeback-auto`, or **w** with vminfo's initial Auto setting. | Native Auto marks eligible device-wide pages for writeback and can exceed the ordinary guarded boot allowance. Explicit idle, cold or huge selections use their own rules. |
| Write the existing swapped pages of one process to backing storage | Preview with `vminfo writeback pid PID --amount 1M --dry-run`. Remove `--dry-run` to submit the bounded pass. | The helper checks process identity, briefly stops the target and releases the stop it acquired. It reports backing writes separately from changes in RAM usage. |

**W** and **R** preview the actual helper request. Enter confirms, **e** edits
and **n** cancels. In the manager **x** sends SIGKILL to the checked identities.
**X** previews those identities and the signal before accepting Enter.
Independent page-out and fault-in jobs can overlap with a ZRAM writeback.
An overlapping target or a shared device lock can block a conflicting job.

Open **Last result** for the last completed bridge action, its origin, helper
arguments and exit code. `memory-tools.sh history` and
**CryoManager → Logs → Manual memory** retain the latest 64. Search for
`quota` to distinguish an exhausted boot allowance from a pass that found
no pages old enough to write. Use **;** in vminfo for per-process receipts.
