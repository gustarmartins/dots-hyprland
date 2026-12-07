pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var state: ({})
    property var profile: ({})
    property bool hardwareLeased: false
    property bool panelLeased: false
    readonly property bool needsRestore: !enabled && (hardwareLeased || panelLeased || state.leased === true || state.reason === "restore-pending")
    readonly property bool hardwareEnabled: typeof profile.hardware === "boolean" ? profile.hardware : hardwareLeased
    property string error: ""
    property string request: ""
    property string executable: Quickshell.env("HOME") + "/.local/bin/focus-mode.sh"
    property string runtimePath: "/run/cryod"
    property string performancePath: "/run/focus-mode"
    property string preferencesPath: "/var/lib/cryod-desktop"
    property bool fresh: false
    readonly property bool enabled: state.enabled === true
    readonly property bool active: fresh && state.active === true
    readonly property bool available: fresh && state.available === true
    readonly property bool busy: control.running
    readonly property string statusText: busy ? "Applying…" : !fresh ? "Waiting for CryoD"
        : !enabled ? (needsRestore ? "Restore pending" : "Off")
        : active ? "CPU priority active" : state.reason === "external-setting-preserved" ? "Custom CPU settings"
        : state.reason === "no-isolated-focused-workload" ? "On · app not eligible"
        : state.reason === "native-policy-paused" ? "On · effects paused"
        : state.reason === "selected-scope-shared" ? "On · shared scope"
        : state.reason === "selected-window-gone" ? "CPU inactive · reselect window"
        : state.reason === "selected-scope-ineligible" ? "On · selected scope ineligible"
        : state.reason === "cpu-controller-unavailable" ? "CPU controller unavailable"
        : state.reason === "restore-pending" ? "Restore pending"
        : state.reason === "waiting-for-active-session" ? "Waiting for an active desktop session"
        : state.reason === "cpu-read-failed" ? "CPU settings could not be read"
        : state.reason === "cpu-write-failed" ? "CPU settings could not be applied"
        : state.reason === "receipt-unavailable" ? "CPU settings could not be saved"
        : state.reason === "recovery-required" ? "CPU settings need recovery"
        : "CPU priority unconfirmed"

    function clearStatus() {
        expiry.stop();
        fresh = false;
        state = {};
    }
    function setEnabled(value) { submit(value ? "on" : "off"); }
    function setHardwareEnabled(value) { submit(value ? "hardware-on" : "hardware-off"); }
    function submit(value) {
        if (busy) return;
        error = "";
        request = value;
        control.running = true;
    }
    IpcHandler {
        target: "cryodPerformance"
        function status(): string {
            return JSON.stringify({schema: 1, enabled: root.enabled, cpuActive: root.active,
                fresh: root.fresh, status: root.statusText, hardwareRequested: root.hardwareEnabled,
                hardwareLeased: root.hardwareLeased, busy: root.busy, error: root.error});
        }
    }
    Process {
        id: control
        command: [root.executable, root.request]
        stderr: StdioCollector { onStreamFinished: if (text.trim()) root.error = text.trim() }
        onExited: (code, status) => {
            if (code !== 0 && !root.error) root.error = "Performance could not apply the change.";
            stateFile.reload(); hardwareFile.reload(); profileFile.reload();
        }
    }
    FileView {
        id: stateFile
        path: root.runtimePath + "/status.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const value = JSON.parse(text());
                const state = value.native?.focus_performance;
                if (state?.schema !== 1 || typeof state.enabled !== "boolean") throw new Error("Incomplete focus status");
                root.state = state;
                // Publish freshness once per sample. A transient false disables an
                // open ComboBox and Qt dismisses it before the next binding update.
                const age = Date.now() - value.timestamp * 1000;
                root.fresh = Number.isFinite(age) && age >= 0 && age < 15000;
                if (root.fresh) {
                    expiry.interval = Math.max(1, Math.ceil(15000 - age));
                    expiry.restart();
                } else expiry.stop();
            } catch (_) { root.clearStatus(); }
        }
        onLoadFailed: root.clearStatus()
    }
    FileView {
        id: hardwareFile
        path: root.state.uid == null ? "" : root.performancePath + "/hardware-" + root.state.uid + ".json"
        // This opt-in marker normally does not exist while hardware tuning is off.
        printErrors: false
        watchChanges: true
        onPathChanged: root.hardwareLeased = false
        onFileChanged: reload()
        onLoaded: {
            try { root.hardwareLeased = JSON.parse(text()).schema === 1; }
            catch (_) { root.hardwareLeased = false; }
        }
        onLoadFailed: error => {
            root.hardwareLeased = false;
            if (error !== FileViewError.FileNotFound)
                console.warn("Performance hardware state:", FileViewError.toString(error));
        }
    }
    FileView {
        id: profileFile
        path: root.state.uid == null ? "" : root.preferencesPath + "/performance-" + root.state.uid + ".json"
        printErrors: false
        watchChanges: true
        onPathChanged: root.profile = ({})
        onFileChanged: reload()
        onLoaded: {
            try {
                const value = JSON.parse(text());
                root.profile = value.schema === 1 && value.uid === root.state.uid ? value : {};
            } catch (_) { root.profile = ({}); }
        }
        onLoadFailed: root.profile = ({})
    }
    FileView {
        path: root.state.uid == null ? "" : root.performancePath + "/panel-hardware-" + root.state.uid + ".json"
        printErrors: false
        watchChanges: true
        onPathChanged: root.panelLeased = false
        onFileChanged: reload()
        onLoaded: {
            try { root.panelLeased = Object.keys(JSON.parse(text())).length > 0; }
            catch (_) { root.panelLeased = true; }
        }
        onLoadFailed: root.panelLeased = false
    }
    Timer {
        id: expiry
        onTriggered: root.fresh = false
    }
}
