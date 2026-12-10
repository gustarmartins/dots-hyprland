pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import "root:/modules/common/functions/WorkspaceIdentity.js" as WorkspaceIdentity

Scope {
    id: root

    // Only the main shell owns the collector. Reuse CryoD's existing publication
    // notifications so a settings window never starts focus discovery.
    readonly property bool collectUsage: Config.ready && !GlobalStates.screenLocked && Config.options.dock.enable && Config.options.dock.usageSuggestions
        && Config.options.cryod.enabled && CryoDSession.wanted
    Process {
        id: collector
        command: ["/usr/bin/env", "PATH=" + Quickshell.env("HOME") + "/.local/bin:/usr/bin",
            "cryod-dock-usage", "collect"]
        running: root.collectUsage
        stdinEnabled: true
        onStarted: write("sample\n")
    }
    Connections {
        target: root.collectUsage ? CryoDSession : null
        function onFocusFileLoaded() {
            if (collector.running) collector.write("sample\n");
        }
    }

    readonly property bool solitaryRequested: outputs.instances.some(d => d.available && d.fullscreen && d.policy === "solitary")
    onSolitaryRequestedChanged: if (solitaryRequested) settledMonitors.restart(); else settledMonitors.stop()
    Timer {
        id: settledMonitors
        interval: 420
        onTriggered: if (root.solitaryRequested) Hyprland.refreshMonitors()
    }
    Connections {
        target: root.solitaryRequested ? Hyprland : null
        function onRawEvent(event) {
            if (["openlayer", "closelayer", "fullscreen", "activewindowv2"].includes(event.name))
                settledMonitors.restart();
        }
    }

    function instance(output) {
        const name = output || Hyprland.focusedMonitor?.name;
        return outputs.instances.find(instance => instance.output === name);
    }
    IpcHandler {
        target: "dock"
        function status(): string {
            return JSON.stringify(outputs.instances.map(d => ({
                output: d.output, edge: d.edge, alignment: d.alignment, pinned: d.pinned, temporary: d.temporary,
                fullscreen: d.fullscreen, policy: d.policy, visible: !!d.panel?.visible,
                revealed: !!d.panel?.reveal, barEdge: d.barEdge, sharedZone: d.sharedZone
            })));
        }
        function peek(output: string, seconds: int): bool {
            return root.instance(output)?.peek(seconds) ?? false;
        }
        function togglePin(output: string): bool {
            const instance = root.instance(output);
            if (!instance || !instance.available) return false;
            instance.togglePin();
            return true;
        }
    }

    Variants {
        id: outputs
        model: Quickshell.screens

        Scope {
            id: display
            required property ShellScreen modelData
            readonly property alias panel: panelLoader.item
            readonly property string output: modelData?.name ?? ""
            readonly property var prefs: DockPlacement.overrideFor(output)
            readonly property string edge: DockPlacement.edgeFor(output)
            readonly property bool vertical: edge === "left" || edge === "right"
            readonly property string alignment: prefs.alignment || Config.options.dock.alignment
            readonly property int thickness: Math.round(Math.max(32, Math.min(96, prefs.size || Config.options.dock.height)))
            readonly property int gap: DockPlacement.gap
            readonly property string policy: prefs.fullscreen || Config.options.dock.fullscreenPolicy
            readonly property bool savedPin: prefs.visibility ? prefs.visibility === "pinned" : Config.options.dock.pinnedOnStartup
            property var pinOverride: null
            readonly property bool pinned: pinOverride ?? savedPin
            readonly property bool hover: prefs.visibility === "hover" || Config.options.dock.hoverToReveal
            readonly property var monitor: HyprlandData.monitors.find(mon => mon.name === output)
            readonly property bool fullscreen: HyprlandData.monitorHasFullscreen(output)
            readonly property bool available: !!output && !!monitor && !GlobalStates.screenLocked && edge !== "hidden"
            readonly property bool temporary: peekTimer.running
            readonly property bool mapped: available && (temporary || !fullscreen ||
                (policy !== "hide" && (policy !== "solitary" || !DockPlacement.isSolitary(monitor))))
            readonly property bool forceVisible: temporary || (fullscreen && policy === "show")
                || (pinned && !(fullscreen && policy === "hover"))
            readonly property bool canHover: fullscreen && policy === "hover" || hover
            readonly property bool emptyWorkspace: !fullscreen && !!monitor && !HyprlandData.windowList.some(win =>
                win.monitor === monitor.id && win.mapped !== false && !win.hidden && WorkspaceIdentity.visibleOnMonitor(win, monitor))
            readonly property string barEdge: GlobalStates.barOpen && (!fullscreen ||
                (GlobalStates.superDown && Config.options.bar.autoHide.showWhenPressingSuper.enable))
                ? BarPlacement.edgeFor(output) : "hidden"
            readonly property int barDepth: DockPlacement.barDepth(barEdge)
            readonly property bool sharedEdge: edge === barEdge
            readonly property bool reserve: mapped && pinned && !fullscreen
            readonly property int reservedDepth: thickness + gap * 2
            readonly property int sharedZone: reserve && sharedEdge ? barDepth + reservedDepth : 0
            // When the dock owns a different edge, a non-reserving bar still
            // spans the physical output, including its auto-hide trigger.
            readonly property int barZone: reserve && !sharedEdge && barEdge !== "hidden" ? -1 : sharedZone
            property string reservationOwner: ""
            onBarZoneChanged: syncReservation()
            onOutputChanged: syncReservation()
            function syncReservation() {
                if (reservationOwner && reservationOwner !== output) DockPlacement.setBarZone(reservationOwner, 0);
                reservationOwner = output;
                DockPlacement.setBarZone(output, barZone);
            }
            Component.onDestruction: DockPlacement.setBarZone(reservationOwner, 0)
            readonly property string visibilityChoice: prefs.visibility || ""
            onVisibilityChoiceChanged: pinOverride = null
            onSavedPinChanged: pinOverride = null
            onAvailableChanged: if (!available) peekTimer.stop()

            function peek(seconds) {
                if (!available) return false;
                if (seconds <= 0) peekTimer.stop();
                else {
                    peekTimer.interval = Math.min(3600, seconds) * 1000;
                    peekTimer.restart();
                }
                return true;
            }
            function togglePin() { pinOverride = !pinned; }

            Timer { id: peekTimer }

            LazyLoader {
                id: panelLoader
                active: display.mapped
                component: DockSurface { placement: display }
            }

            // A pinned dock reserves a single edge. A co-located bar owns the
            // combined zone, so an auto-hiding bar keeps its physical edge.
            LazyLoader {
                active: display.reserve && !display.sharedEdge
                component: PanelWindow {
                    screen: display.modelData
                    anchors.left: display.edge === "left"
                    anchors.right: display.edge === "right"
                    anchors.top: display.edge === "top"
                    anchors.bottom: display.edge === "bottom"
                    implicitWidth: 1
                    implicitHeight: 1
                    exclusiveZone: display.reservedDepth
                    WlrLayershell.namespace: "quickshell:dock-reserve"
                    WlrLayershell.layer: WlrLayer.Overlay
                    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                    color: "transparent"
                    mask: Region {}
                }
            }
        }
    }
}
