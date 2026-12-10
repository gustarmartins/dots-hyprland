# Eglantine game profile

Open **Super+I → Eglantine game profile** to enable or disable automatic VMscope selection. Turning the profile off stops its watcher and restores the VM and CPU values it still owns. Memory tuning and dedicated game-scope CPU priority have separate switches. **Refresh** reads the current game, memory tier and effective kernel values. The page shows the requested value when it differs and identifies settings that VMscope released following an independent change.

The page requires the installed `eglantine-vmscope` helper and system service, the VM Atlas catalog entry and noninteractive authorization for the selected administrative action. `vmscope eglantine status` gives the full readback. Eglantine’s launcher, the native CryoD service and Build Quota retain ownership of their own settings.
