pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings

ColumnLayout {
    id: root
    spacing: 8
    readonly property bool hasTiers: MemoryTools.preferences.some(entry => entry.key === "TIER1_INTERVAL")
    property string selectedPage: ""
    readonly property string page: selectedPage || (hasTiers ? "Automatic policy" : "Run an action")
    readonly property var latest: MemoryTools.recent[0]
    property bool showReceipt: false
    MemoryToolsWatch { active: root.visible && (root.Window.window?.visible ?? false) }

    component Info: StyledText {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
    }
    component Section: Info { font.weight: Font.DemiBold }
    RowLayout {
        Layout.fillWidth: true
        Info { text: "Memory Tools"; font.pixelSize: 18 }
        SettingsButton {
            id: managerButton
            objectName: "memoryToolsOpenCryoManager"
            readonly property var desktopEntry: DesktopEntries.applications.values.find(entry =>
                entry.id === "com.mekki.cryomgr" || entry.id === "com.mekki.cryomgr.desktop")
            visible: MemoryTools.enabled && !!managerButton.desktopEntry
            text: "Open CryoManager"
            onClicked: managerButton.desktopEntry?.execute()
        }
        Switch {
            objectName: "memoryToolsMaster"
            text: "Panel controls"
            checked: MemoryTools.enabled
            onToggled: Config.setNestedValue("sidebar.quickToggles.memoryToolsEnabled", checked)
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: MemoryTools.enabled
        spacing: 8

        Section { text: "Current operations"; visible: MemoryTools.operations.length > 0 }
        Repeater {
            model: MemoryTools.operations
            delegate: RowLayout {
                id: operation
                required property var modelData
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Info { text: operation.modelData.label + " · " + operation.modelData.state }
                    Info { text: operation.modelData.detail ?? ""; visible: text.length > 0; font.pixelSize: 12 }
                }
                SettingsButton {
                    objectName: "memoryCancel-" + operation.modelData.id
                    text: "Cancel"
                    Accessible.name: "Cancel " + operation.modelData.label
                    enabled: operation.modelData.canCancel === true && !MemoryTools.busy
                    onClicked: MemoryTools.submit(["cancel", operation.modelData.id])
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            PolicyPicker {
                visible: !root.hasTiers
                id: section; title: "Memory tools"
                objectName: "memorySection"
                model: root.hasTiers ? ["Automatic policy", "Run an action", "Preferences"] : ["Run an action", "Preferences"]
                currentIndex: model.indexOf(root.page)
                onActivated: i => root.selectedPage = model[i]
                Accessible.name: "Memory Tools section"
            }
            RowLayout {
                visible: root.hasTiers
                Layout.fillWidth: true
                Repeater {
                    model: [["Automatic policy", "Policy"], ["Run an action", "Actions"], ["Preferences", "Manual defaults"]]
                    delegate: SettingsButton {
                        required property var modelData
                        objectName: "memoryPage-" + modelData[0]
                        text: modelData[1]
                        prominent: root.page === modelData[0]
                        Accessible.name: modelData[0]
                        onClicked: root.selectedPage = modelData[0]
                    }
                }
            }
            SettingsButton {
                text: "Refresh"
                onClicked: MemoryTools.refresh()
            }
        }
        Info {
            text: MemoryTools.response || MemoryTools.readError
            visible: text.length > 0
            Accessible.role: Accessible.AlertMessage
        }
        SettingsButton {
            objectName: "lastMemoryReceipt"
            visible: !!root.latest
            text: root.latest ? "Last result · " + Qt.formatTime(new Date(root.latest.unix * 1000), "hh:mm:ss") + " · " + root.latest.title : ""
            onClicked: root.showReceipt = !root.showReceipt
        }
        Info { visible: root.showReceipt && !!root.latest; text: root.latest?.detail ?? "" }
        Info { visible: MemoryTools.historyError.length > 0; text: MemoryTools.historyError }

        AutomaticMemoryPolicy { visible: root.page === "Automatic policy" }
        ColumnLayout {
            visible: root.hasTiers && root.page === "Run an action"
            Layout.fillWidth: true
            Repeater {
                model: Array.from(new Set(MemoryTools.actions.map(row => row.group)))
                delegate: ColumnLayout {
                    id: actionGroup
                    required property string modelData
                    Layout.fillWidth: true
                    Section { text: actionGroup.modelData }
                    Repeater {
                        model: MemoryTools.actions.filter(row => row.group === actionGroup.modelData)
                        delegate: RowLayout {
                            id: actionRow
                            required property var modelData
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true
                                Info { text: actionRow.modelData.label }
                                Info { text: actionRow.modelData.description ?? ""; visible: text.length > 0; font.pixelSize: 12 }
                            }
                            SettingsButton {
                                objectName: "runMemoryAction-" + actionRow.modelData.id
                                text: "Run"
                                Accessible.name: actionRow.modelData.label
                                enabled: actionRow.modelData.available && !MemoryTools.busy && !MemoryTools.readError
                                onClicked: MemoryTools.run(actionRow.modelData.id)
                            }
                        }
                    }
                }
            }
        }
        readonly property bool legacyActions: !root.hasTiers && root.page === "Run an action"
        readonly property var entries: legacyActions ? MemoryTools.actions : (editing ? MemoryTools.preferences.filter(row => !root.hasTiers || !row.group.startsWith("Automatic")) : [])
        id: controls
        readonly property var groups: Array.from(new Set(entries.map(entry => entry.group)))
        property string selectedGroup: ""
        readonly property string group: groups.includes(selectedGroup) ? selectedGroup : (groups[0] ?? "")
        property string selectedKey: ""
        readonly property var rows: entries.filter(entry => entry.group === group)
        readonly property var selection: rows.find(entry => (entry.key ?? entry.id) === selectedKey) ?? rows[0] ?? null
        readonly property bool editing: root.page === "Preferences"
        PolicyPicker {
            id: groupPicker; alphabetical: true; title: "Groups"
            objectName: "memoryGroup"
            visible: controls.groups.length > 1
            model: controls.groups
            Accessible.name: controls.editing ? "Preference group" : "Action group"
            displayText: controls.group
            currentIndex: controls.groups.indexOf(controls.group)
            onActivated: i => controls.selectedGroup = model[i]
        }
        PolicyPicker {
            id: itemPicker; alphabetical: true; title: "Actions and preferences"
            objectName: "memorySelection"
            visible: controls.rows.length > 0
            model: controls.rows
            textRole: "label"
            Accessible.name: controls.editing ? "Preference to edit" : "Action to run"
            displayText: controls.selection?.label ?? ""
            currentIndex: controls.rows.findIndex(row => (row.id ?? row.key) === (controls.selection?.id ?? controls.selection?.key))
            onActivated: i => controls.selectedKey = model[i].key ?? model[i].id
        }
        Info { text: controls.selection?.description ?? ""; visible: text.length > 0 }
        SettingsButton {
            visible: !controls.editing && !!controls.selection
            objectName: "memoryRun"
            enabled: controls.selection?.available === true && !MemoryTools.busy && !MemoryTools.readError
            text: "Run action"
            prominent: true
            Accessible.name: "Run " + (controls.selection?.label ?? "action")
            onClicked: MemoryTools.run(controls.selection.id)
        }

        ColumnLayout {
            id: editor
            Layout.fillWidth: true
            visible: controls.editing && !!controls.selection
            readonly property var pref: controls.editing ? controls.selection : null
            readonly property string kind: pref?.type ?? ""
            readonly property bool isBool: ["bool", "boolean"].includes(kind)
            readonly property bool isChoice: options.length > 0
            readonly property bool numeric: ["int", "integer", "number"].includes(kind)
            readonly property var options: Array.from(pref?.choices ?? [],
                item => typeof item === "object" ? item : {value:item, label:String(item)})
            property string draft: ""
            readonly property string saved: String(pref?.value ?? "")
            readonly property string key: pref?.key ?? ""
            onSavedChanged: draft = saved
            onKeyChanged: draft = saved
            readonly property bool validNumber: /^-?\d+$/.test(draft) && Number.isSafeInteger(Number(draft))
                && (pref?.min == null || Number(draft) >= pref.min)
                && (pref?.max == null || Number(draft) <= pref.max)
                && (!pref?.step || (Number(draft) - (pref.min ?? 0)) % pref.step === 0)
            RowLayout {
                Layout.fillWidth: true
                PolicyPicker {
                    objectName: "memoryChoice"
                    title: editor.pref?.label ?? "Preference value"
                    visible: editor.isChoice && !editor.isBool
                    Accessible.name: editor.pref?.label ?? ""
                    model: editor.options
                    textRole: "label"
                    displayText: editor.options.find(row => String(row.value) === editor.draft)?.label ?? editor.draft
                    currentIndex: editor.options.findIndex(row => String(row.value) === editor.draft)
                    onActivated: i => editor.draft = String(model[i].value)
                }
                Switch {
                    objectName: "memoryBool"
                    visible: editor.isBool
                    Accessible.name: editor.pref?.label ?? ""
                    text: checked ? "On" : "Off"
                    checked: ["true", "1"].includes(editor.draft.toLowerCase())
                    onToggled: editor.draft = ["0", "1"].includes(editor.saved)
                        ? (checked ? "1" : "0") : String(checked)
                }
                MaterialTextField {
                    objectName: "memoryValue"
                    Layout.fillWidth: true
                    visible: !editor.isChoice && !editor.isBool
                    Accessible.name: editor.pref?.label ?? ""
                    inputMethodHints: editor.numeric ? Qt.ImhFormattedNumbersOnly : Qt.ImhNone
                    text: editor.draft
                    onTextEdited: editor.draft = text
                    onAccepted: if (save.enabled) save.clicked()
                }
                StyledText { text: editor.pref?.unit ?? ""; visible: text.length > 0 }
                SettingsButton {
                    id: save
                    objectName: "memorySave"
                    enabled: !!editor.pref && editor.saved !== editor.draft && (!editor.numeric || editor.validNumber)
                        && !MemoryTools.busy && !MemoryTools.readError
                    text: "Save"
                    prominent: true
                    onClicked: MemoryTools.submit(["set", editor.pref.key, editor.draft])
                }
            }
            Info {
                visible: editor.numeric && !editor.validNumber
                text: "Enter a whole number"
                    + (editor.pref?.min != null ? " from " + editor.pref.min : "")
                    + (editor.pref?.max != null ? " up to " + editor.pref.max : "")
                    + ((editor.pref?.step ?? 1) > 1 ? " in steps of " + editor.pref.step : "") + "."
            }
        }
    }
}
