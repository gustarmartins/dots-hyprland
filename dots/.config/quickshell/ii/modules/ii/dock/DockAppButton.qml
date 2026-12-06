pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

DockButton {
    id: root
    objectName: "dock-app-" + app.appId
    required property var app
    required property var appList
    readonly property var entry: {
        const entries = DesktopEntries.applications.values;
        return DesktopEntries.heuristicLookup(app.appId);
    }
    readonly property bool activeApp: app.toplevels.some(win => win?.activated)
    readonly property int count: app.toplevels.length
    label: entry?.name || app.appId
    showLabel: count === 0
    onHoveredChanged: if (appList) appList.hover(root, hovered)
    function launch() {
        if (entry && !CryoDAppLaunch.launch(entry)) entry.execute();
    }
    onClicked: {
        appList.dismiss();
        if (!count) { launch(); return; }
        const active = app.toplevels.findIndex(win => win?.activated);
        app.toplevels[(active + 1) % count]?.activate();
    }
    middleClickAction: () => launch()
    altAction: () => TaskbarApps.togglePin(app.appId, appList.placement.output)

    contentItem: Item {
        IconImage {
            id: icon
            anchors.centerIn: parent
            implicitSize: Math.round(root.size * 0.72)
            readonly property string themeIcon: root.entry?.icon || AppSearch.guessIcon(root.app.appId)
            source: themeIcon === "image-missing" ? "" : Quickshell.iconPath(themeIcon, true)
            visible: source.toString().length > 0
            layer.enabled: Config.options.dock.monochromeIcons
            layer.effect: MultiEffect {
                saturation: -1
                colorization: 0.65
                colorizationColor: Appearance.liquidGlass.barForegroundColor
            }
        }
        MaterialSymbol {
            anchors.centerIn: parent
            visible: !icon.visible
            text: "apps"
            iconSize: Math.round(root.size * 0.62)
            color: Appearance.liquidGlass.barForegroundColor
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            spacing: 2
            Repeater {
                model: Math.min(3, root.count)
                Rectangle {
                    required property int index
                    width: index === 0 && root.activeApp ? 10 : 3
                    height: 3
                    radius: 2
                    color: root.activeApp ? Appearance.m3colors.m3primary : Appearance.liquidGlass.barSubtleForegroundColor
                    Behavior on width { NumberAnimation { duration: WorkspaceMotion.duration } }
                }
            }
        }
    }
}
