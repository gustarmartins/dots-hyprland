import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common.widgets

ColumnLayout {
    id: root
    spacing: 8
    property var state: null
    property string problem: ""
    function apply(action, value) { worker.submit({action: action, value: value}); }
    Component.onCompleted: apply("status", false)
    PanelCommand {
        id: worker
        script: Quickshell.shellPath("scripts/eglantine-profile-panel.py")
        onFinished: (req, data) => {
            if (error) {
                root.problem = error;
                if (req.action !== "status") root.apply("status", false);
            } else {
                root.state = data;
                if (req.action !== "status") root.problem = "";
            }
        }
    }
    RowLayout {
        Switch {
            text: "Enable Eglantine game profile"
            enabled: !!root.state?.installed && !worker.running
            checked: root.state?.enabled ?? false
            onClicked: root.apply("enabled", checked)
        }
        Button { text: "Refresh"; enabled: !worker.running; onClicked: { root.problem = ""; root.apply("status", false); } }
    }
    StyledText {
        Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText
        text: !root.state ? "Reading profile…" : !root.state.installed ? "VMscope game profile is unavailable on this machine."
            : !root.state.enabled ? "Off" : root.state.service !== "active" ? "Service " + root.state.service
            : !root.state.tier ? "Waiting for current status" : root.state.playing || root.state.armed
            ? (root.state.playing ? "Game running" : "Prepared for launch") + (root.state.tier === "pressured" ? " · memory under pressure" : " · normal memory policy")
            : "Waiting for Eglantine"
    }
    ColumnLayout {
        visible: root.state?.enabled ?? false
        CheckBox {
            text: "Adjust memory policy during play"
            checked: root.state?.options?.vm ?? true
            enabled: !worker.running
            onClicked: root.apply("vm", checked)
        }
        CheckBox {
            text: "Give the dedicated game scope higher CPU priority"
            checked: root.state?.options?.cpu ?? true
            enabled: !worker.running
            onClicked: root.apply("cpu", checked)
        }
    }
    StyledText {
        Layout.fillWidth: true
        visible: text.length > 0
        text: (root.state?.controlLines ?? []).join("\n")
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
    }
    StyledText {
        Layout.fillWidth: true; visible: root.problem.length > 0
        text: root.problem; textFormat: Text.PlainText; wrapMode: Text.WordWrap
    }
}
