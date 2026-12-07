pragma Singleton
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

/**
 * OS-like sleep, auto-sleep (AC / Battery), lid, Keep awake, and Sleep & Hibernation Doctor
 * service backed by ~/.local/bin/sleepctl and root-owned /usr/local/libexec/dots-hyprland/sleepctl-apply.
 */
Singleton {
    id: root

    readonly property string sleepctlPath: Quickshell.env("HOME") + "/.local/bin/sleepctl"
    readonly property string sleepctlApplyPath: "/usr/local/libexec/dots-hyprland/sleepctl-apply"

    // User sleep policy & live power state
    property bool inhibit: false
    property int acSleepMinutes: 0
    property int batterySleepMinutes: 15
    property string lidOnAc: "ignore"
    property string lidOnBattery: "suspend"
    property string acSleepAction: "suspend"
    property string batterySleepAction: "suspend-then-hibernate"
    property int hibernateDelayMinutes: 30
    property string criticalBatteryAction: "hibernate"
    property bool hasBattery: false
    property bool onAc: true
    property string powerSource: "ac"
    property int effectiveSleepMinutes: 0
    property string effectiveLidAction: "ignore"
    property string effectiveSleepAction: "suspend"
    property bool inhibitorActive: false
    property string inhibitorWhat: ""
    property bool hypridleActive: false
    property var capabilities: ({
        canSuspend: true,
        canHibernate: false,
        canSuspendThenHibernate: false,
        canHybridSleep: false,
        memSleepActive: "",
        memSleepSupported: [],
        diskActive: "",
        diskModes: [],
        states: []
    })
    property bool ready: false
    property bool busy: false
    property string error: ""
    property int watchers: 0

    // Sleep & Hibernation Doctor, repairs & hardware verification tests (lazy / explicit)
    property var doctor: null
    property bool doctorLoading: false
    property string doctorError: ""
    property bool repairBusy: false
    property string repairMessage: ""
    property string repairError: ""
    property bool testBusy: false
    property string activeTestKind: ""
    property var testResult: null
    property string testError: ""
    property string reportMessage: ""

    readonly property var timeoutModes: [
        { value: 0, label: "Never" },
        { value: 5, label: "5 minutes" },
        { value: 10, label: "10 minutes" },
        { value: 15, label: "15 minutes" },
        { value: 30, label: "30 minutes" },
        { value: 60, label: "1 hour" },
        { value: 120, label: "2 hours" }
    ]

    readonly property var lidModes: [
        { value: "ignore", label: "Stay awake" },
        { value: "suspend", label: "Sleep" },
        { value: "suspend-then-hibernate", label: "Sleep then hibernate" },
        { value: "hibernate", label: "Hibernate" }
    ]

    readonly property var sleepActionModes: [
        { value: "suspend", label: "Sleep (RAM)" },
        { value: "suspend-then-hibernate", label: "Sleep then hibernate" },
        { value: "hibernate", label: "Hibernate (disk)" }
    ]

    readonly property var hibernateDelayModes: [
        { value: 0, label: "Off" },
        { value: 15, label: "15 minutes" },
        { value: 30, label: "30 minutes" },
        { value: 60, label: "1 hour" },
        { value: 120, label: "2 hours" },
        { value: 180, label: "3 hours" }
    ]

    readonly property var criticalBatteryModes: [
        { value: "hibernate", label: "Hibernate (save session)" },
        { value: "suspend", label: "Sleep (RAM)" },
        { value: "poweroff", label: "Shut down" }
    ]

    function formatMinutes(minutes) {
        if (minutes <= 0) return "Never";
        if (minutes === 60) return "1 hour";
        if (minutes % 60 === 0) return (minutes / 60) + " hours";
        return minutes + " min";
    }

    function actionLabel(action) {
        if (action === "ignore") return "Stay awake";
        if (action === "suspend") return "Sleep";
        if (action === "suspend-then-hibernate") return "Sleep then hibernate";
        if (action === "hibernate") return "Hibernate";
        if (action === "poweroff") return "Shut down";
        return String(action || "Sleep");
    }

    function formatGiB(bytes) {
        const n = Number(bytes || 0);
        return (n / 1073741824).toFixed(1) + " GiB";
    }

    function accept(text) {
        const trimmed = (text || "").trim();
        if (!trimmed) {
            if (!root.ready) root.error = "Sleep helper is unavailable";
            return;
        }
        try {
            const value = JSON.parse(trimmed);
            if (value.error) {
                root.error = value.error;
                return;
            }
            if (typeof value.keepAwake === "boolean") {
                root.inhibit = value.keepAwake;
                if (Persistent.ready)
                    Persistent.states.idle.inhibit = value.keepAwake;
            }
            if (typeof value.acSleepMinutes === "number")
                root.acSleepMinutes = value.acSleepMinutes;
            if (typeof value.batterySleepMinutes === "number")
                root.batterySleepMinutes = value.batterySleepMinutes;
            if (typeof value.lidOnAc === "string")
                root.lidOnAc = value.lidOnAc;
            if (typeof value.lidOnBattery === "string")
                root.lidOnBattery = value.lidOnBattery;
            if (typeof value.acSleepAction === "string")
                root.acSleepAction = value.acSleepAction;
            if (typeof value.batterySleepAction === "string")
                root.batterySleepAction = value.batterySleepAction;
            if (typeof value.hibernateDelayMinutes === "number")
                root.hibernateDelayMinutes = value.hibernateDelayMinutes;
            if (typeof value.criticalBatteryAction === "string")
                root.criticalBatteryAction = value.criticalBatteryAction;
            if (typeof value.hasBattery === "boolean")
                root.hasBattery = value.hasBattery;
            if (typeof value.onAc === "boolean")
                root.onAc = value.onAc;
            if (typeof value.powerSource === "string")
                root.powerSource = value.powerSource;
            if (typeof value.effectiveSleepMinutes === "number")
                root.effectiveSleepMinutes = value.effectiveSleepMinutes;
            if (typeof value.effectiveLidAction === "string")
                root.effectiveLidAction = value.effectiveLidAction;
            if (typeof value.effectiveSleepAction === "string")
                root.effectiveSleepAction = value.effectiveSleepAction;
            if (typeof value.inhibitorActive === "boolean")
                root.inhibitorActive = value.inhibitorActive;
            if (typeof value.inhibitorWhat === "string")
                root.inhibitorWhat = value.inhibitorWhat;
            if (typeof value.hypridleActive === "boolean")
                root.hypridleActive = value.hypridleActive;
            if (value.capabilities && typeof value.capabilities === "object")
                root.capabilities = value.capabilities;
            root.ready = true;
            root.error = "";
        } catch (e) {
            root.error = "Could not read sleep policy";
        }
    }

    function refresh() {
        if (!readProc.running && !root.busy)
            readProc.running = true;
    }

    function runMutation(args) {
        if (root.busy) return;
        root.busy = true;
        root.error = "";
        writeProc.command = [root.sleepctlPath].concat(args);
        writeProc.running = true;
    }

    function load() {}

    function requestSync() {
        powerSyncTimer.restart();
    }

    function sync() {
        runMutation(["sync"]);
    }

    function schedulePowerSync() {
        powerSyncTimer.restart();
    }

    function toggleInhibit(active = null) {
        const next = active !== null ? Boolean(active) : !root.inhibit;
        runMutation(["set", "--keep-awake", next ? "on" : "off"]);
    }

    function setAcSleep(minutes) {
        runMutation(["set", "--ac", String(minutes)]);
    }

    function setBatterySleep(minutes) {
        runMutation(["set", "--battery", String(minutes)]);
    }

    function setLidOnAc(action) {
        runMutation(["set", "--lid-ac", String(action)]);
    }

    function setLidOnBattery(action) {
        runMutation(["set", "--lid-battery", String(action)]);
    }

    function setAcSleepAction(action) {
        runMutation(["set", "--ac-action", String(action)]);
    }

    function setBatterySleepAction(action) {
        runMutation(["set", "--battery-action", String(action)]);
    }

    function setHibernateDelay(minutes) {
        runMutation(["set", "--hibernate-delay", String(minutes)]);
    }

    function setCriticalBatteryAction(action) {
        runMutation(["set", "--critical-action", String(action)]);
    }

    function triggerSleepAction(kind) {
        Quickshell.execDetached([root.sleepctlPath, "action", String(kind)]);
    }

    // Read-only diagnostic scan (never invokes pkexec or mutates files)
    function refreshDoctor() {
        if (doctorProc.running) return;
        root.doctorLoading = true;
        root.doctorError = "";
        doctorProc.running = true;
    }

    function runRepair(commandArgs) {
        if (root.repairBusy || root.testBusy || !commandArgs || !commandArgs.length) return;
        root.repairBusy = true;
        root.repairError = "";
        root.repairMessage = "";
        repairProc.command = ["/usr/bin/pkexec", root.sleepctlApplyPath].concat(commandArgs);
        repairProc.running = true;
    }

    function syncSystemPolicy() {
        const lidAcSystem = root.lidOnAc === "ignore" ? "suspend" : root.lidOnAc;
        const lidBatSystem = root.lidOnBattery === "ignore" ? "suspend" : root.lidOnBattery;
        runRepair([
            "sync-system-policy",
            "--hibernate-delay", String(root.hibernateDelayMinutes),
            "--hibernate-on-ac", "yes",
            "--lid-battery", lidBatSystem,
            "--lid-ac", lidAcSystem
        ]);
    }

    function setWakeup(device, enable, persist) {
        const args = ["set-wakeup", String(device), enable ? "enable" : "disable"];
        if (persist) args.push("--persist");
        runRepair(args);
    }

    function runHardwareTest(kind, seconds) {
        if (root.testBusy || root.repairBusy) return;
        root.testBusy = true;
        root.activeTestKind = String(kind);
        root.testError = "";
        root.testResult = null;
        testProc.command = [
            "/usr/bin/pkexec", root.sleepctlApplyPath,
            "test", String(kind), "--seconds", String(seconds || 15)
        ];
        testProc.running = true;
    }

    function exportReport() {
        if (reportProc.running) return;
        root.reportMessage = "";
        reportProc.running = true;
    }

    Process {
        id: readProc
        command: [root.sleepctlPath, "status"]
        stdout: StdioCollector { id: readStdout }
        onExited: (code, status) => {
            if (code === 0 && readStdout.text.trim().length > 0) {
                root.accept(readStdout.text);
            } else if (!root.ready) {
                root.error = "Sleep helper is unavailable";
            }
        }
    }

    Process {
        id: writeProc
        stdout: StdioCollector { id: writeStdout }
        onExited: (code, status) => {
            root.busy = false;
            if (writeStdout.text.trim().length > 0)
                root.accept(writeStdout.text);
            root.refresh();
        }
    }

    Process {
        id: doctorProc
        command: [root.sleepctlPath, "doctor", "--json"]
        stdout: StdioCollector { id: doctorStdout }
        stderr: StdioCollector { id: doctorStderr }
        onExited: (code, status) => {
            root.doctorLoading = false;
            const raw = doctorStdout.text.trim();
            if (code === 0 && raw.length > 0) {
                try {
                    root.doctor = JSON.parse(raw);
                    root.doctorError = "";
                    return;
                } catch (e) {
                    root.doctorError = "Could not parse Sleep Doctor output.";
                    return;
                }
            }
            root.doctorError = doctorStderr.text.trim() || "Sleep Doctor helper is unavailable.";
        }
    }

    Process {
        id: repairProc
        stdout: StdioCollector { id: repairStdout }
        stderr: StdioCollector { id: repairStderr }
        onExited: (code, status) => {
            root.repairBusy = false;
            const raw = repairStdout.text.trim();
            let parsed = null;
            if (raw.length > 0) {
                try { parsed = JSON.parse(raw); } catch (_) {}
            }
            if (code === 0 && parsed && parsed.ok !== false) {
                root.repairMessage = parsed.message || "Applied sleep repair.";
                root.repairError = "";
            } else if (code === 126 || code === 127) {
                root.repairError = "Administrator authentication was cancelled.";
            } else {
                root.repairError = (parsed && parsed.error) || repairStderr.text.trim() || ("Repair failed (exit " + code + ").");
            }
            root.refresh();
            root.refreshDoctor();
        }
    }

    Process {
        id: testProc
        stdout: StdioCollector { id: testStdout }
        stderr: StdioCollector { id: testStderr }
        onExited: (code, status) => {
            root.testBusy = false;
            root.activeTestKind = "";
            const raw = testStdout.text.trim();
            let parsed = null;
            if (raw.length > 0) {
                try { parsed = JSON.parse(raw); } catch (_) {}
            }
            if (parsed) {
                root.testResult = parsed;
                root.testError = parsed.ok ? "" : (parsed.error || parsed.message || "Hardware test failed.");
            } else if (code === 126 || code === 127) {
                root.testError = "Administrator authentication was cancelled.";
            } else {
                root.testError = testStderr.text.trim() || ("Hardware test failed (exit " + code + ").");
            }
            root.refresh();
            root.refreshDoctor();
        }
    }

    Process {
        id: reportProc
        command: [root.sleepctlPath, "report"]
        stdout: StdioCollector { id: reportStdout }
        stderr: StdioCollector { id: reportStderr }
        onExited: (code, status) => {
            const raw = reportStdout.text.trim();
            if (code === 0 && raw.length > 0) {
                try {
                    const data = JSON.parse(raw);
                    root.reportMessage = "Saved Sleep Study report to " + data.path;
                    return;
                } catch (_) {}
            }
            root.reportMessage = reportStderr.text.trim() || "Could not export Sleep Study report.";
        }
    }

    Timer {
        interval: 4000
        repeat: true
        running: root.watchers > 0
        onTriggered: root.refresh()
    }

    onWatchersChanged: if (watchers > 0) refresh()

    // Re-apply policy immediately whenever AC power is plugged in or unplugged.
    Connections {
        target: UPower
        function onOnBatteryChanged() {
            powerSyncTimer.restart();
        }
    }

    Timer {
        id: powerSyncTimer
        interval: 350
        repeat: false
        onTriggered: root.sync()
    }

    Component.onCompleted: root.sync()
}
