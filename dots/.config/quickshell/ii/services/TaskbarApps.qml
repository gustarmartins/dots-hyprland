pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import "root:/modules/common/functions/DockApps.js" as Apps

Singleton {
    id: root
    readonly property var ignored: Apps.patterns(Config.options.dock.ignoredAppRegexes)
    readonly property var apps: grouped(Config.options.dock.pinnedApps, ToplevelManager.toplevels.values)

    function forDock(groups) {
        const visible = groups.filter(app => !app.pinned || app.launchable || app.toplevels.length > 0);
        if (visible[0]?.appId === "SEPARATOR") visible.shift();
        return visible;
    }
    readonly property var dockApps: forDock(apps)

    function lookup(id) { return Apps.desktopEntry(id, DesktopEntries); }

    function grouped(pins, windows) {
        // Re-resolve StartupWMClass aliases when the desktop entry index changes.
        const entries = DesktopEntries.applications.values;
        return Apps.groups(pins, windows, ignored, lookup, win => HyprlandData.clientForToplevel(win)?.initialClass);
    }

    function isPinned(appId, pins = Config.options.dock.pinnedApps) {
        const wanted = Apps.key(appId, lookup);
        return pins.some(id => Apps.key(id, lookup) === wanted);
    }

    function togglePin(appId, output = "") {
        const custom = output ? DockPlacement.overrideFor(output).pinnedApps : null;
        const pins = DockPlacement.hasPinList(custom) ? custom : Config.options.dock.pinnedApps;
        const wanted = Apps.key(appId, lookup);
        const next = isPinned(appId, pins) ? pins.filter(id => Apps.key(id, lookup) !== wanted)
            : [...pins, Apps.identity(appId, lookup)];
        if (DockPlacement.hasPinList(custom))
            Config.options.dock.monitorOverrides = DockPlacement.updateOverride(output, {pinnedApps: next});
        else Config.options.dock.pinnedApps = next;
    }
}
