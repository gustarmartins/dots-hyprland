pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root
    readonly property string script: Quickshell.shellPath("scripts/memory-panel.py")
    readonly property bool enabled: Config.options.sidebar.quickToggles.memoryToolsEnabled
    property int watchers: 0
    property int revision: 0
    property var pending: []
    property var preferences: []
    property var actions: []
    property var operations: []
    property var recent: []
    property string historyError: ""
    property string response: ""
    property string readError: ""
    signal applied(var args)
    readonly property bool busy: writer.running || pending.length > 0
    readonly property string statusText: !enabled ? "Controls off" : readError ? "Status unavailable"
        : operations.length ? operations.length + (operations.length === 1 ? " operation" : " operations") : "Actions & preferences"

    component Request: Process {
        id: request
        signal received(var result)
        function invoke(args) {
            command = ["/usr/bin/python3", "-B", root.script].concat(args);
            running = true;
        }
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: diagnostic }
        onExited: (code, status) => {
            let result;
            try { result = JSON.parse(output.text); }
            catch (_) { result = {ok:false, error:diagnostic.text.trim() || "Memory Tools returned no status."}; }
            if (!result || typeof result !== "object" || (code !== 0 && result.ok))
                result = {ok:false, error:"Memory Tools request failed."};
            received(result);
        }
    }

    function update(result) {
        if (typeof result.historyError === "string") root.historyError = result.historyError;
        for (const field of ["preferences", "actions", "operations", "recent"]) {
            const entries = result[field];
            // Qt can pass lists through the Process signal as QML sequences.
            if (!entries || typeof entries !== "object" || typeof entries.length !== "number")
                continue;
            const values = Array.from(entries);
            if (JSON.stringify(root[field]) !== JSON.stringify(values)) {
                root[field] = values;
                if (field === "recent" && values.length && root.operations.length === 0 && root.response.startsWith("Started "))
                    root.response = "";
            }
        }
    }
    function refresh() {
        if (!enabled || watchers <= 0 || reader.running || writer.running) return;
        reader.requestRevision = revision;
        reader.invoke(["status"]);
    }
    function submit(args) {
        if (writer.running || pending.length > 0) {
            pending = pending.concat([args]);
            return true;
        }
        revision++;
        response = "";
        writer.invoke(args);
        return true;
    }
    function nextRequest() {
        if (writer.running || pending.length === 0) return;
        const args = pending[0];
        pending = pending.slice(1);
        revision++;
        writer.invoke(args);
    }
    function run(id) { return submit(["run", id]); }
    Request {
        id: reader
        property int requestRevision: 0
        onReceived: result => {
            if (!root.enabled || requestRevision !== root.revision) return;
            root.readError = result.ok ? "" : (result.error || result.message || "Status unavailable.");
            if (result.ok) root.update(result);
        }
    }
    Request {
        id: writer
        onReceived: result => {
            root.response = result.error || result.message || (result.ok ? "" : "Request failed.");
            if (result.ok) { root.readError = ""; root.update(result); root.applied(command.slice(3)); }
            else Qt.callLater(root.refresh);
            if (root.pending.length) Qt.callLater(root.nextRequest);
        }
    }
    onWatchersChanged: if (watchers > 0) refresh()
    onEnabledChanged: if (enabled) refresh()
    Timer {
        running: root.enabled && root.watchers > 0
        interval: root.operations.length ? 1500 : 12000
        repeat: true
        onTriggered: root.refresh()
    }
}
