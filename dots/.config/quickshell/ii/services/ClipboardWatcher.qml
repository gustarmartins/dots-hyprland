import QtQuick
import Quickshell
import Quickshell.Io

Process {
    id: watcher
    required property string mimeType
    required property string cliphistBinary
    property bool captureEnabled: false
    signal stored()

    command: [
        "/usr/bin/python3",
        Quickshell.shellPath("scripts/clipboard/watch.py"),
        "--mime-type",
        mimeType,
        "--cliphist",
        cliphistBinary
    ]
    // Only a completion marker reaches QML; clipboard data goes directly to
    // cliphist. Refresh after storage finishes, including image copies.
    stdout: SplitParser {
        onRead: (line) => {
            if (line === "stored") watcher.stored()
        }
    }
    property Timer retry: Timer {
        interval: 2000
        onTriggered: if (watcher.captureEnabled) watcher.running = true
    }
    onCaptureEnabledChanged: {
        if (!captureEnabled) {
            retry.stop()
            running = false
        }
    }
    onRunningChanged: {
        if (!running && captureEnabled) retry.restart()
    }
}
