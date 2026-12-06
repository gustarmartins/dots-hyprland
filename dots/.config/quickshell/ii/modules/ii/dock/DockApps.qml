pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.services

Item {
    id: root
    objectName: "dock-app-list"
    required property var placement
    required property int cell
    required property int inward
    readonly property bool vertical: placement.vertical
    readonly property var entries: {
        const local = (placement.prefs.windows || Config.options.dock.windowScope) === "display";
        const pins = placement.prefs.pinnedApps;
        if (!local && !DockPlacement.hasPinList(pins)) return TaskbarApps.dockApps;
        const windows = ToplevelManager.toplevels.values;
        return TaskbarApps.forDock(TaskbarApps.grouped(pins ?? Config.options.dock.pinnedApps, local ? windows.filter(win => {
            const client = HyprlandData.clientForToplevel(win);
            return client ? client.monitor === placement.monitor?.id : win.screens.includes(placement.modelData);
        }) : windows));
    }
    readonly property int naturalLength: entries.reduce((total, entry) => total + (entry.appId === "SEPARATOR" ? 9 : cell), 0)
    property Item hoveredButton: null
    property Item previewButton: null
    readonly property bool previewOpen: !!previewButton?.app?.toplevels?.length

    function hover(button, entered) {
        if (entered) hoveredButton = button;
        else if (hoveredButton === button) hoveredButton = null;
        previewDelay.restart();
    }
    function dismiss() {
        previewDelay.stop();
        previewButton = null;
    }
    Timer {
        id: previewDelay
        interval: root.hoveredButton && !root.previewButton ? 260 : 140
        onTriggered: {
            if (root.hoveredButton?.app?.toplevels?.length) root.previewButton = root.hoveredButton;
            else if (!previews.item?.hovered) root.previewButton = null;
        }
    }

    ListView {
        id: list
        anchors.fill: parent
        orientation: root.vertical ? ListView.Vertical : ListView.Horizontal
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: root.naturalLength > (root.vertical ? height : width)
        onMovementStarted: root.dismiss()
        model: ScriptModel { objectProp: "appId"; values: root.entries }
        delegate: Item {
            id: slot
            required property var modelData
            readonly property bool separator: modelData.appId === "SEPARATOR"
            width: separator && !root.vertical ? 9 : root.cell
            height: separator && root.vertical ? 9 : root.cell
            Loader {
                anchors.fill: parent
                sourceComponent: slot.separator ? divider : appButton
            }
            Component { id: divider; Item { DockSeparator { vertical: root.vertical; cell: root.cell } } }
            Component {
                id: appButton
                DockAppButton {
                    app: slot.modelData
                    appList: root
                    size: root.cell
                    inward: root.inward
                }
            }
        }
        displaced: Transition { NumberAnimation { properties: "x,y"; duration: WorkspaceMotion.duration; easing.type: Easing.OutCubic } }
        add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: WorkspaceMotion.duration } }
        WheelHandler {
            enabled: list.interactive && !root.vertical
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const delta = event.pixelDelta.x || event.pixelDelta.y || (event.angleDelta.x || event.angleDelta.y) * root.cell / 120;
                list.contentX = Math.max(0, Math.min(list.contentWidth - list.width, list.contentX - delta));
                root.dismiss();
                event.accepted = true;
            }
        }
    }

    Loader {
        id: previews
        active: root.previewOpen
        sourceComponent: DockPreview {
            button: root.previewButton
            inward: root.inward
            onHoveredChanged: if (!hovered) previewDelay.restart()
            onSelected: root.dismiss()
        }
    }
}
