pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings
import qs.services

ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 8

    readonly property var prefs: {
        let rows = {};
        for (const row of MemoryTools.preferences) rows[row.key] = row;
        return rows;
    }
    readonly property var tiers: [1, 2, 3]
    readonly property var tierColumns: ["INTERVAL", "IDLE_AGE", "BUDGET_MIB"]
    readonly property var writebackKeys: MemoryTools.preferences.filter(row => row.group === "Automatic writeback").map(row => row.key)
    property var edits: ({})
    readonly property var dirtyKeys: Object.keys(edits).filter(key => prefs[key] && String(prefs[key].value) !== String(edits[key].value))
    function edit(key, value) {
        let next = Object.assign({}, edits);
        if (String(value) === String(prefs[key].value)) delete next[key];
        else next[key] = {before: edits[key]?.before ?? prefs[key].value, value: value};
        edits = next;
    }
    function valid(key) {
        const row = prefs[key], value = edits[key]?.value;
        if (!row || value === undefined) return false;
        if (row.type === "bool") return typeof value === "boolean";
        return /^\d+$/.test(value) && Number.isSafeInteger(Number(value))
            && Number(value) >= (key.endsWith("_BUDGET_MIB") ? 1 : row.min ?? 0) && Number(value) <= (row.max ?? 2147483647);
    }
    function save() {
        let changes = {};
        for (const key of dirtyKeys) changes[key] = edits[key];
        MemoryTools.submit(["set-policy", JSON.stringify(changes)]);
    }
    Connections {
        target: MemoryTools
        function onApplied(args) { if (args[0] === "set-policy") root.edits = ({}); }
    }
    component Heading: StyledText { font.weight: Font.DemiBold; textFormat: Text.PlainText }
    component NumberBox: MaterialTextField {
        required property string setting
        readonly property var pref: root.prefs[setting]
        objectName: "autoField-" + setting
        Layout.fillWidth: true
        Layout.minimumWidth: 40
        Layout.preferredWidth: 80
        enabled: !!pref && !MemoryTools.busy
        selectByMouse: true
        leftPadding: 10
        rightPadding: 8
        background: Rectangle {
            radius: 8
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.color: parent.activeFocus ? Appearance.m3colors.m3primary : Appearance.m3colors.m3outlineVariant
            border.width: parent.activeFocus ? 2 : 1
        }
        Accessible.name: setting.startsWith("TIER") ? "Tier " + setting[4] + " " + (pref?.label ?? "") : (pref?.label ?? setting)
        text: String(root.edits[setting]?.value ?? pref?.value ?? "")
        onTextEdited: root.edit(setting, text)
        color: root.edits[setting] && !root.valid(setting) ? Appearance.m3colors.m3error : Appearance.m3colors.m3onSurface
    }

    Heading { text: "Automatic recompression" }
    StyledText {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: "Interval is the earliest repeat. Idle age selects pages. Batch limits the input processed in one pass."
        font.pixelSize: 12
    }
    ColumnLayout {
        Layout.fillWidth: true
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.preferredWidth: 54 }
            Repeater {
                model: ["Interval (s)", "Idle age (s)", "Batch (MiB)"]
                delegate: StyledText {
                    required property string modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 80
                    wrapMode: Text.WordWrap
                    text: modelData
                    font.pixelSize: 12
                }
            }
        }
        Repeater {
            model: root.tiers
            delegate: RowLayout {
                id: tier
                required property int modelData
                Layout.fillWidth: true
                Heading { text: "Tier " + tier.modelData; Layout.preferredWidth: 54 }
                Repeater {
                    model: root.tierColumns
                    delegate: NumberBox {
                        required property string modelData
                        setting: "TIER" + tier.modelData + "_" + modelData
                    }
                }
            }
        }
    }
    Heading { text: "Scheduled disk writeback"; visible: root.writebackKeys.length > 0 }
    Repeater {
        // Stable identities keep unsubmitted text and keyboard focus through a status refresh.
        model: ["WRITEBACK_ENABLED", "WRITEBACK_LOW_RATIO", "WRITEBACK_HIGH_RATIO", "WRITEBACK_COOLDOWN",
            "WRITEBACK_MAX_GPU_BUSY", "WRITEBACK_MAX_IO_STALL", "WRITEBACK_PASS_MIB", "WRITEBACK_BOOT_QUOTA_MIB", "WRITEBACK_IDLE_AGE"]
        delegate: RowLayout {
            id: wb
            required property string modelData
            readonly property var pref: root.prefs[modelData]
            Layout.fillWidth: true
            visible: !!pref
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: (wb.pref?.label ?? "") + (wb.pref?.unit ? " (" + wb.pref.unit + ")" : "")
            }
            NumberBox { visible: wb.pref?.type !== "bool"; setting: wb.modelData; Layout.fillWidth: false; Layout.preferredWidth: 100 }
            SettingsSwitch {
                visible: wb.pref?.type === "bool"
                enabled: !MemoryTools.busy
                checked: Boolean(root.edits[wb.modelData]?.value ?? wb.pref?.value)
                Accessible.name: wb.pref?.label ?? ""
                onToggled: root.edit(wb.modelData, checked)
            }
        }
    }
    RowLayout {
        SettingsButton {
            objectName: "saveAutomaticPolicy"
            text: root.dirtyKeys.length ? "Save edits (" + root.dirtyKeys.length + ")" : "Save edits"
            prominent: true
            enabled: !MemoryTools.busy && !MemoryTools.readError && root.dirtyKeys.length > 0 && root.dirtyKeys.every(key => root.valid(key))
            onClicked: root.save()
        }
        SettingsButton {
            text: "Discard edits"
            enabled: !MemoryTools.busy && Object.keys(root.edits).length > 0
            onClicked: root.edits = ({})
        }
    }
}
