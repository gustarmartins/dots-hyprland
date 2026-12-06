pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root
    required property var overrides
    signal edited(var next)
    spacing: 10

    // Keep saved outputs editable even while unplugged.
    readonly property var outputs: {
        const names = new Set(Quickshell.screens.map(screen => screen.name));
        for (const row of overrides ?? []) {
            if (row?.output) names.add(row.output);
        }
        return Array.from(names);
    }

    function update(output, key, value) {
        const rows = Array.from(overrides ?? []);
        const index = rows.findIndex(row => row?.output === output);
        const entry = Object.assign({output}, index < 0 ? {} : rows[index]);
        if (value) entry[key] = value;
        else delete entry[key];
        if (entry.edge || entry.visibility) {
            if (index < 0) rows.push(entry);
            else rows[index] = entry;
        } else if (index >= 0) {
            rows.splice(index, 1);
        }
        edited(rows);
    }

    component Choice: SettingsComboBox {
        required property string output
        required property string field
        required property string selected
        required property var choices
        objectName: "bar-monitor-" + field + ":" + output
        Layout.fillWidth: true
        model: choices
        textRole: "label"
        currentIndex: Math.max(0, choices.findIndex(c => c.value === selected))
        onActivated: index => root.update(output, field, choices[index].value)
    }

    Repeater {
        model: ScriptModel { values: root.outputs }
        delegate: ColumnLayout {
            id: row
            required property string modelData
            readonly property var display: Quickshell.screens.find(s => s.name === modelData)
            readonly property var entry: root.overrides.find(r => r?.output === modelData)
            readonly property string inheritedEdge: BarPlacement.defaultFor(modelData)
            Layout.fillWidth: true
            spacing: 4
            StyledText {
                Layout.fillWidth: true
                text: row.display?.model ? row.display.model + " · " + row.modelData
                    : row.modelData + (row.display ? "" : " (disconnected)")
                textFormat: Text.PlainText
                wrapMode: Text.WrapAnywhere
            }
            GridLayout {
                Layout.fillWidth: true
                columns: width >= 360 ? 2 : 1
                columnSpacing: 8
                Choice {
                    output: row.modelData
                    field: "edge"
                    selected: row.entry?.edge ?? ""
                    Accessible.name: "Bar position on " + output
                    choices: [
                        {value: "", label: "Default (" + row.inheritedEdge + ")"},
                        {value: "top", label: "Top"}, {value: "bottom", label: "Bottom"},
                        {value: "left", label: "Left"}, {value: "right", label: "Right"},
                        {value: "hidden", label: "Hidden"}
                    ]
                }
                Choice {
                    output: row.modelData
                    field: "visibility"
                    selected: row.entry?.visibility ?? ""
                    enabled: (row.entry?.edge || row.inheritedEdge) !== "hidden"
                    Accessible.name: "Bar visibility on " + output
                    choices: [
                        {value: "", label: Config.options.bar.autoHide.enable ? "Default (hover)" : "Default (always visible)"},
                        {value: "hover", label: "Reveal on hover"}, {value: "always", label: "Always visible"}
                    ]
                }
            }
        }
    }
}
