pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root
    required property var overrides
    signal edited(var next)
    readonly property var screens: Quickshell.screens
    readonly property var outputs: Array.from(new Set([...screens.map(s => s.name),
        ...overrides.map(row => row?.output).filter(Boolean)]))
    property string selection: ""
    readonly property string output: outputs.includes(selection) ? selection : outputs[0] || ""
    readonly property var screenInfo: screens.find(s => s.name === output)
    readonly property var row: overrides.find(r => r?.output === output) || {}
    readonly property string edge: DockPlacement.edgeFor(output)
    readonly property string barEdge: BarPlacement.edgeFor(output)
    readonly property string align: row.alignment || Config.options.dock.alignment
    property string feedback: ""
    onOutputChanged: feedback = ""
    spacing: 10

    function update(key, value) {
        if (output) edited(DockPlacement.updateOverride(output, {[key]: value}));
    }

    component Field: ColumnLayout {
        id: field
        required property string label
        required property string key
        required property var choices
        Layout.fillWidth: true
        spacing: 3
        StyledText { text: field.label; font.pixelSize: Appearance.font.pixelSize.small }
        SettingsComboBox {
            Layout.fillWidth: true
            Accessible.name: field.label + " on " + root.output
            objectName: "dock-output-" + field.key
            model: field.choices
            textRole: "label"
            currentIndex: Math.max(0, model.findIndex(c => c.value === (root.row[field.key] ?? "")))
            onActivated: index => root.update(field.key, model[index].value)
        }
    }

    SettingsComboBox {
        Layout.fillWidth: true
        Accessible.name: "Display to customize"
        objectName: "dock-output-select"
        model: root.outputs.map(name => {
            const s = root.screens.find(screen => screen.name === name);
            return {label: name + (s?.model ? " · " + s.model : !s ? " (disconnected)" : ""), value: name};
        })
        textRole: "label"
        currentIndex: root.outputs.indexOf(root.output)
        onActivated: index => root.selection = root.outputs[index]
    }
    GridLayout {
        Layout.fillWidth: true
        columns: width >= 380 ? 2 : 1
        columnSpacing: 18
        Rectangle {
            id: map
            readonly property real aspect: root.screenInfo ? root.screenInfo.width / Math.max(1, root.screenInfo.height) : 16 / 9
            Layout.preferredWidth: Math.min(root.width, 310, Math.max(78, aspect * 128))
            Layout.preferredHeight: 128
            objectName: "dock-layout-preview"
            radius: 12
            color: Appearance.m3colors.m3surfaceContainerLowest
            border.width: 1
            border.color: Appearance.m3colors.m3outlineVariant
            Accessible.name: "Layout preview. QS bar " + root.barEdge + ", dock " + root.edge + ", " + root.align
            readonly property int pad: 8
            Rectangle {
                readonly property bool vertical: ["left", "right"].includes(root.barEdge)
                visible: root.barEdge !== "hidden"
                width: vertical ? 4 : parent.width - 2 * map.pad
                height: vertical ? parent.height - 2 * map.pad : 4
                x: root.barEdge === "right" ? parent.width - width - map.pad : map.pad
                y: root.barEdge === "bottom" ? parent.height - height - map.pad : map.pad
                radius: 2
                color: Appearance.m3colors.m3outline
            }
            Rectangle {
                readonly property bool vertical: ["left", "right"].includes(root.edge)
                readonly property int inset: root.edge === root.barEdge ? 15 : map.pad
                readonly property int leftInset: root.barEdge === "left" ? 16 : map.pad
                readonly property int rightInset: root.barEdge === "right" ? 16 : map.pad
                readonly property int topInset: root.barEdge === "top" ? 16 : map.pad
                readonly property int bottomInset: root.barEdge === "bottom" ? 16 : map.pad
                visible: root.edge !== "hidden"
                width: vertical ? 11 : 55
                height: vertical ? 55 : 11
                x: vertical ? (root.edge === "left" ? inset : parent.width - width - inset)
                    : root.align === "start" ? leftInset : root.align === "end" ? parent.width - width - rightInset : (parent.width - width + leftInset - rightInset) / 2
                y: !vertical ? (root.edge === "top" ? inset : parent.height - height - inset)
                    : root.align === "start" ? topInset : root.align === "end" ? parent.height - height - bottomInset : (parent.height - height + topInset - bottomInset) / 2
                radius: 6
                color: Appearance.m3colors.m3primary
                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Grid {
                    anchors.centerIn: parent
                    columns: parent.vertical ? 1 : 4
                    spacing: 4
                    Repeater { model: 4; Rectangle { width: 5; height: 5; radius: 2; color: Appearance.m3colors.m3onPrimary } }
                }
            }
            MouseArea {
                anchors.fill: parent
                enabled: !!root.output
                cursorShape: Qt.PointingHandCursor
                onClicked: event => {
                    const distances = [event.y, width - event.x, height - event.y, event.x];
                    const edge = ["top", "right", "bottom", "left"][distances.indexOf(Math.min(...distances))];
                    const position = edge === "left" || edge === "right" ? event.y / height : event.x / width;
                    const alignment = position < 1/3 ? "start" : position > 2/3 ? "end" : "center";
                    root.edited(DockPlacement.updateOverride(root.output, {edge, alignment}));
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            StyledText {
                Layout.fillWidth: true
                text: root.edge === "hidden" ? "Dock hidden" : "Dock · " + root.edge + " " + root.align
                font.weight: Font.DemiBold
            }
            StyledText {
                Layout.fillWidth: true
                text: root.barEdge === "hidden" ? "QS bar hidden" : "QS bar · " + root.barEdge
                color: Appearance.m3colors.m3onSurfaceVariant
            }
            StyledText {
                Layout.fillWidth: true
                text: "Click an edge in the preview to place the dock."
                wrapMode: Text.WordWrap
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.m3colors.m3onSurfaceVariant
            }
        }
    }
    GridLayout {
        Layout.fillWidth: true
        columns: width >= 460 ? 3 : width >= 310 ? 2 : 1
        rowSpacing: 6; columnSpacing: 10
        Field {
            key: "edge"; label: "Edge"
            choices: [{value:"", label:"Default · " + (Config.options.dock.edge)}, {value:"auto", label:"Opposite bar"},
                {value:"top", label:"Top"}, {value:"right", label:"Right"}, {value:"bottom", label:"Bottom"},
                {value:"left", label:"Left"}, {value:"hidden", label:"Hidden"}]
        }
        Field {
            key: "alignment"; label: "Alignment"
            choices: [{value:"", label:"Default · " + (Config.options.dock.alignment)}, {value:"start", label:"Start"}, {value:"center", label:"Center"}, {value:"end", label:"End"}]
        }
        Field {
            key: "visibility"; label: "Visibility"
            choices: [{value:"", label:"Default · " + (Config.options.dock.pinnedOnStartup ? "pinned" : Config.options.dock.hoverToReveal ? "hover" : "empty workspace")}, {value:"hover", label:"Reveal on hover"}, {value:"pinned", label:"Start pinned"}]
        }
        Field {
            key: "fullscreen"; label: "Fullscreen"
            choices: [{value:"", label:"Default · " + (Config.options.dock.fullscreenPolicy)}, {value:"hide", label:"Hide"},
                {value:"solitary", label:"Hide for solitary"}, {value:"hover", label:"Reveal on hover"}, {value:"show", label:"Always visible"}]
        }
        Field {
            key: "windows"; label: "Running windows"
            choices: [{value:"", label:"Default · " + (Config.options.dock.windowScope === "all" ? "all displays" : "this display")}, {value:"all", label:"All displays"}, {value:"display", label:"This display"}]
        }
        Field {
            key: "size"; label: "Dock size"
            choices: [{value:"", label:"Default · " + (Config.options.dock.height + " px")}, {value:36, label:"Compact · 36 px"},
                {value:48, label:"Medium · 48 px"}, {value:64, label:"Large · 64 px"}, {value:80, label:"Extra large · 80 px"}]
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 8
        SettingsButton {
            text: "Show for one minute"
            objectName: "dock-peek"
            enabled: !!root.screenInfo && root.edge !== "hidden" && !peek.running
            onClicked: { root.feedback = ""; peek.output = root.output; peek.running = true; }
        }
        SettingsButton {
            text: DockPlacement.hasPinList(root.row.pinnedApps) ? "Use shared pins" : "Customize pins here"
            enabled: !!root.output
            onClicked: root.update("pinnedApps", DockPlacement.hasPinList(root.row.pinnedApps) ? undefined : Array.from(Config.options.dock.pinnedApps))
        }
    }
    Process {
        id: peek
        property string output
        command: ["timeout", "4", "/usr/bin/qs", "-c", "ii", "ipc", "call", "dock", "peek", output, "60"]
        stdout: StdioCollector { id: peekReply }
        onExited: code => {
            if (output === root.output) root.feedback = code === 0 && peekReply.text.trim() === "true"
                ? "Visible for one minute on " + output + "." : "The dock is unavailable on " + output + ".";
        }
    }
    StyledText {
        visible: root.feedback.length > 0
        text: root.feedback
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
    }
    Loader {
        Layout.fillWidth: true
        active: DockPlacement.hasPinList(root.row.pinnedApps)
        sourceComponent: DockPinEditor {
            pins: root.row.pinnedApps ?? []
            onEdited: next => root.update("pinnedApps", next)
        }
    }
}
