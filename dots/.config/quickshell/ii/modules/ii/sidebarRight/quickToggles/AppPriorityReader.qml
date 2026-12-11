import QtQuick
import Quickshell.Io
import qs.services

// Refresh only the app inventory and its CPU lease while the App priority page is open.
Item {
    id: root
    visible: false
    required property bool watching
    required property string script
    property var pending: null
    property string message: ""
    signal observed(var data, var request)

    property bool ready: false
    property bool queued: false
    property int revision: 0
    property string inventoryKey: ""
    property string windowState: ""
    readonly property string cpuKey: JSON.stringify([FocusMode.fresh, FocusMode.enabled, FocusMode.state.daemon_generation,
        FocusMode.state.pid, FocusMode.state.scope, FocusMode.state.reason, FocusMode.state.scope_detail, FocusMode.state.leased])

    function refresh() {
        if (!ready || !watching) return;
        if (reader.running || writer.running) queued = true;
        else if (!delay.running) delay.start();
    }
    function change(request) {
        if (pending || !writer.submit(request)) return;
        revision++;
        pending = request;
        message = "";
    }
    Component.onCompleted: { ready = true; refresh(); }
    onWatchingChanged: {
        if (watching) refresh();
        else { delay.stop(); expiry.stop(); queued = false; inventoryKey = ""; if (!writer.running) pending = null; }
    }
    onCpuKeyChanged: refresh()
    FileView {
        path: root.watching ? FocusMode.runtimePath + "/focus.json" : ""
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const f = JSON.parse(text());
                // Sequence and timestamps advance even when the selectable rows stay identical.
                const key = JSON.stringify([f.uid, f.daemon_generation, f.epoch, f.enabled, f.fresh, f.windows]);
                if (key !== root.inventoryKey || (f.fresh && root.windowState === "stale")) {
                    root.inventoryKey = key;
                    root.refresh();
                }
            } catch (_) { root.refresh(); }
        }
        onLoadFailed: root.refresh()
    }
    FileView {
        path: root.watching && FocusMode.state.uid !== undefined
                ? FocusMode.performancePath + "/target-" + FocusMode.state.uid + ".json" : ""
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.refresh()
        onLoadFailed: root.refresh()
    }
    Timer {
        id: delay
        interval: 75
        onTriggered: {
            if (!root.watching) return;
            if (writer.running || !reader.submit({action:"priority", version:root.revision})) root.queued = true;
        }
    }
    Timer { id: expiry; onTriggered: root.refresh() }
    PanelCommand {
        id: writer
        script: root.script
        onFinished: (req, data) => {
            if (error) { root.message = error; root.pending = null; }
            if (!root.watching) { root.pending = null; return; }
            root.queued = false;
            delay.restart();
        }
    }
    PanelCommand {
        id: reader
        script: root.script
        onFinished: (req, data) => {
            if (!root.watching) return;
            if (req.version === root.revision && !writer.running) {
                const point = error ? {windows:[], windowState:"unavailable", targetState:"unavailable", errors:[error]} : data;
                root.windowState = point.windowState;
                root.observed(point, root.pending);
                root.pending = null;
                expiry.stop();
                if (point.windowState === "current" && point.validForMs > 0) {
                    expiry.interval = Math.min(60000, point.validForMs + 1); expiry.start();
                }
            }
            if (root.queued || req.version !== root.revision) {
                root.queued = false; root.refresh();
            }
        }
    }
}
