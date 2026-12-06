import QtQuick
import "root:/modules/common/functions/WorkspaceIdentity.js" as WorkspaceIdentity
import Quickshell.Hyprland
import qs.modules.common
import qs.services

QtObject {
    id: root
    property HyprlandMonitor monitor
    readonly property int activeWorkspace: monitor?.activeWorkspace?.id ?? 1
    readonly property bool monitorOnly: Config.options.bar.workspaces.monitorOnly
    readonly property int pageSize: Math.max(1, Config.options.bar.workspaces.shown)
    readonly property var assignedIds: monitorOnly ? WorkspaceRules.assignedIds(monitor) : []
    readonly property bool singleUnassignedOutput: monitorOnly && !assignedIds.length
        && Hyprland.monitors.values.length === 1 && Hyprland.monitors.values[0] === monitor
    readonly property var localIds: {
        if (!monitorOnly || !monitor?.name) return [];
        // The current owner wins if a workspace was moved or a display unplugged.
        const ids = new Set(assignedIds);
        if (singleUnassignedOutput) {
            const start = Math.floor((Math.max(1, activeWorkspace) - 1) / pageSize) * pageSize + 1;
            for (let i = 0; i < pageSize; i++) ids.add(start + i);
        }
        for (const ws of Hyprland.workspaces.values) {
            if (!ws || ws.id <= 0) continue;
            if (ws.monitor?.name === monitor.name) ids.add(ws.id);
            else ids.delete(ws.id);
        }
        if (monitor.activeWorkspace?.id > 0) ids.add(monitor.activeWorkspace.id);
        return Array.from(ids).sort((a, b) => a - b);
    }
    readonly property int group: monitorOnly
        ? Math.floor(Math.max(0, localIds.indexOf(activeWorkspace)) / pageSize)
        : Math.floor((activeWorkspace - 1) / pageSize)
    readonly property var workspaceIds: monitorOnly
        ? localIds.slice(group * pageSize, (group + 1) * pageSize)
        : Array.from({length: pageSize}, (_, i) => group * pageSize + i + 1)
    readonly property int shownCount: workspaceIds.length
    readonly property int activeIndex: workspaceIds.indexOf(activeWorkspace)
    readonly property var occupied: {
        const ids = new Set();
        for (const workspace of Hyprland.workspaces.values)
            if (workspace) ids.add(workspace.id);
        return Array.from({length: shownCount}, (_, index) => ids.has(root.getWorkspaceIdAt(index)));
    }
    readonly property var biggestWindow: Array.from({length: shownCount}, (_, index) =>
        HyprlandData.biggestWindowForWorkspace(root.getWorkspaceIdAt(index)))
    // Each bar must judge its own active workspace, independent of keyboard focus.
    readonly property bool currentWorkspaceNotFake: !!biggestWindow[activeIndex]
    readonly property int fakeWorkspace: currentWorkspaceNotFake ? -9999 : activeWorkspace
    readonly property var specialWorkspace: HyprlandData.monitors.find(mon => mon.id === root.monitor?.id)?.specialWorkspace
    readonly property string specialWorkspaceName: specialWorkspace?.name?.replace(/^special:/, "") ?? ""
    readonly property bool specialWorkspaceActive: WorkspaceIdentity.address(specialWorkspace) !== "" && specialWorkspaceName !== ""

    function getWorkspaceIdAt(index) {
        return workspaceIds[index] ?? -1;
    }
}
