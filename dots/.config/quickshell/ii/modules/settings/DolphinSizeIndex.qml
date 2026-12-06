import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root
    objectName: "dolphinSizeIndex"
    spacing: 6
    property var state: ({})
    property string error: ""
    function run(args) {
        if (!command.running) {
            command.command = ["/usr/bin/dolphin-size-index"].concat(args)
            command.running = true
        }
    }
    Component.onCompleted: run(["status"])
    Process {
        id: command
        objectName: "indexCommand"
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: errors }
        onExited: (code, status) => {
            if (code === 0) {
                try { root.state = JSON.parse(output.text); root.error = "" }
                catch (_) { root.error = "Could not read the index status." }
            } else {
                root.error = errors.text.trim() || "Folder size index unavailable."
            }
        }
    }
    StyledText { text: "Dolphin folder sizes"; font.pixelSize: 22; font.weight: Font.Medium }
    SettingsButton {
        objectName: "indexMaster"
        text: root.state.enabled ? "Incremental index: On" : "Incremental index: Off"
        enabled: !command.running && root.state.enabled !== undefined
        onClicked: root.run([root.state.enabled ? "disable" : "enable"])
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: !!root.state.enabled
        StyledText {
            text: root.state.active ? (root.state.trees || 0) + " folders indexed in RAM" : "Ready when Dolphin opens a folder"
        }
        Flow {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: ["btrfs", "ext4", "ntfs3", "xfs", "tmpfs"]
                delegate: SettingsButton {
                    required property string modelData
                    objectName: "index-" + modelData
                    readonly property bool selected: !!(root.state.filesystems && root.state.filesystems[modelData])
                    text: modelData + (selected ? ": On" : ": Off")
                    enabled: !command.running
                    onClicked: root.run(["set", modelData, selected ? "off" : "on"])
                }
            }
        }
    }
    StyledText { visible: root.error.length > 0; text: root.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
}
