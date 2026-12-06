import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    required property bool requested
    property var state: ({})
    property string errorMessage: ""
    readonly property bool busy: worker.running
    readonly property bool ready: state.enabled !== undefined
    readonly property bool integrationEnabled: !!state.enabled
    readonly property string helper: Quickshell.shellPath("scripts/dankcalendar.py")

    function refresh() {
        if (requested && !busy) {
            worker.command = ["python3", helper, "status"];
            worker.running = true;
        }
    }
    function setOption(key, value) {
        if (!ready || busy) return;
        errorMessage = "";
        worker.command = ["python3", helper, "set", key, value ? "on" : "off"];
        worker.running = true;
    }
    onRequestedChanged: if (requested) Qt.callLater(refresh)
    Component.onCompleted: Qt.callLater(refresh)

    Process {
        id: worker
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: errors }
        onExited: (code, status) => {
            if (code === 0) {
                try {
                    root.state = JSON.parse(output.text);
                } catch (error) {
                    root.state = ({});
                    root.errorMessage = "Could not read DankCalendar settings.";
                }
            } else {
                root.errorMessage = errors.text.trim() || "Could not update DankCalendar settings.";
                if (command[2] === "set") Qt.callLater(root.refresh);
                else root.state = ({});
            }
        }
    }
}
