pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Singleton {
    id: root
    property var rules: []
    property bool refreshPending: false
    readonly property bool refreshing: query.running || refreshPending

    function refresh() {
        if (query.running) refreshPending = true;
        else query.running = true;
    }

    Process {
        id: query
        command: ["hyprctl", "-j", "workspacerules"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    root.rules = Array.isArray(parsed) ? parsed : [];
                } catch (error) {
                    root.rules = [];
                    console.warn("[WorkspaceRules] Could not read workspace assignments:", error);
                }
            }
        }
        onExited: {
            if (root.refreshPending) {
                root.refreshPending = false;
                Qt.callLater(root.refresh);
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded") root.refresh();
        }
    }

    // An exact rule makes an empty numbered workspace selectable before it exists.
    function assignedIds(monitor: HyprlandMonitor): var {
        if (!monitor?.name) return [];
        const owners = new Map();
        for (const rule of rules) {
            const id = Number(rule.workspaceString);
            if (rule.enabled !== false && /^[1-9][0-9]*$/.test(rule.workspaceString) && !owners.has(id))
                owners.set(id, rule.monitor ?? "");
        }
        const ids = new Set();
        for (const [id, owner] of owners) {
            if (owner === monitor.name) ids.add(id);
            else if (owner.startsWith("desc:")) {
                const prefix = owner.slice(5).trim();
                const matches = Hyprland.monitors.values.filter(m => prefix && m.description.startsWith(prefix));
                if (matches.length === 1 && matches[0] === monitor) ids.add(id);
            }
        }
        return Array.from(ids);
    }
}
