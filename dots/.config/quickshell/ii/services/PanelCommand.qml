import QtQuick
import Quickshell
import Quickshell.Io

Process {
    id: root
    required property string script
    property var request: ({})
    property string error: ""
    signal finished(var request, var result)
    function submit(value) {
        if (running) return false;
        error = "";
        request = value;
        command = ["/usr/bin/python3", "-B", script];
        running = true;
        return true;
    }
    stdinEnabled: true
    onStarted: write(JSON.stringify(request) + "\n")
    stdout: StdioCollector { id: output }
    stderr: StdioCollector { id: diagnostic }
    onExited: (code, status) => {
        let value = {};
        try { value = JSON.parse(output.text); }
        catch (_) { error = diagnostic.text.trim() || "Backend returned no data"; }
        if (value.error || code !== 0) error = value.error || error || "Backend request failed";
        finished(request, value);
    }
}
