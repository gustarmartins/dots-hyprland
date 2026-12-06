pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var state: ({})
    property int watchers: 0
    property string script: Quickshell.shellPath("scripts/build-quota-panel.py")
    readonly property bool known: typeof state.enabled === "boolean"
    readonly property bool enabled: state.enabled === true
    readonly property string statusText: !known ? "Status unavailable" : !enabled ? "Off"
        : state.strategy === "fixed" ? "On · reserve " + state.policy.reserve_cores + " cores" : "On · adaptive"
    readonly property string error: reader.error
    property bool refreshQueued: false
    function refresh() {
        if (reader.running) { refreshQueued = true; return; }
        refreshQueued = false;
        reader.submit({action:"status"});
    }
    PanelCommand {
        id: reader
        script: root.script
        onFinished: (request, result) => {
            root.state = error ? {} : result;
            if (root.refreshQueued) Qt.callLater(root.refresh);
        }
    }
    component PolicyFile: FileView {
        required property string filename
        path: root.watchers > 0 ? Quickshell.env("HOME") + "/.config/cryomanager/" + filename : ""
        printErrors: false
        watchChanges: root.watchers > 0
        onFileChanged: if (root.watchers > 0) root.refresh()
    }
    PolicyFile { filename: "build-quota.json" }
    PolicyFile { filename: "build-budget-disabled" }
    onWatchersChanged: if (watchers > 0) refresh()
    Timer { interval: 15000; repeat: true; running: root.watchers > 0 && root.enabled; onTriggered: root.refresh() }
}
