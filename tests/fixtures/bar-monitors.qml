//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.bar
import qs.modules.ii.onScreenDisplay
import qs.modules.ii.wallpaperSelector
import qs.modules.ii.mediaControls
import qs.modules.ii.verticalBar
import qs.modules.settings
import "modules/settings/SettingsCatalog.js" as Catalog

ShellRoot {
    Bar {}
    VerticalBar {}
    MediaControls {}
    OnScreenDisplay {}
    WallpaperSelector {}
    FloatingWindow {
        visible: true
        implicitWidth: 650
        implicitHeight: 340
        SettingRow {
            id: row
            width: parent.width
            setting: Catalog.entries.find(e => e.path === "bar.monitorOverrides")
        }
    }
    function findChild(item, name) {
        if (item.objectName === name) return item;
        for (const child of item.children ?? []) {
            const match = findChild(child, name);
            if (match) return match;
        }
        return null;
    }
    id: fixture
    IpcHandler {
        target: "test"
        function setEnabled(enabled: bool): void { Config.options.bar.perMonitor = enabled; }
        function superDown(held: bool): void { GlobalStates.superDown = held; }
        function brightness(): string {
            return JSON.stringify(Brightness.monitors.map(m => ({
                name: m.screen?.name, ready: m.ready, value: m.brightness, ddc: m.isDdc
            })));
        }
        function setBrightness(output: string, value: real): void {
            Brightness.monitors.find(m => m.screen?.name === output)?.setBrightness(value);
        }
        function osd(visible: bool): void { GlobalStates.osdVolumeOpen = visible; }
        function tray(output: string): string {
            const bar = GlobalFocusGrab.persistent.find(w => w.screen.name === output);
            const target = bar && fixture.findChild(bar.contentItem, "test-tray-item");
            if (!target) return "null";
            const pos = bar.mapFromItem(target, target.width / 2, target.height / 2);
            return JSON.stringify({
                x:Math.round(pos.x + (bar.anchors.left ? 0 : bar.screen.width - bar.width)),
                y:Math.round(pos.y + (bar.anchors.top ? 0 : bar.screen.height - bar.height)),
                shown:!!target.testMenu?.visible, host:target.testMenu?.anchor.window?.screen?.name,
                edge:target.testMenu?.edge
            });
        }
        function toggleMedia(output: string): void {
            GlobalStates.toggleMediaFromBar(Quickshell.screens.find(s => s.name === output));
        }
        function pushWindows(push: bool): void { Config.options.bar.autoHide.pushWindows = push; }
        function lock(locked: bool): void { GlobalStates.screenLocked = locked; }
        function choose(output: string, field: string, value: string): bool {
            const combo = fixture.findChild(row, "bar-monitor-" + field + ":" + output);
            if (!row.visible || !combo?.enabled) return false;
            const index = combo.choices.findIndex(choice => choice.value === value);
            if (index < 0) return false;
            combo.activated(index);
            return true;
        }
        function editDuringSave(output: string, edge: string): bool {
            Config.options.bar.autoHide.hoverRegionWidth += 1;
            Config.writeConfig();
            return choose(output, "edge", edge);
        }
        function hoveredSlot(output: string): int {
            const bar = GlobalFocusGrab.persistent.find(w => w.screen.name === output);
            const strip = bar && fixture.findChild(bar.contentItem, "test-workspaces");
            return strip?.containsMouse ? strip.testModel.getWorkspaceIdAt(strip.hoverIndex) : -1;
        }
        function workspaceSlots(output: string): string {
            const bar = GlobalFocusGrab.persistent.find(w => w.screen.name === output);
            const strip = bar && fixture.findChild(bar.contentItem, "test-workspaces");
            if (!strip) return "[]";
            return JSON.stringify(strip.testModel.workspaceIds.map((id, i) => {
                const offset = (i + 0.5) * strip.workspaceButtonWidth;
                const pos = bar.mapFromItem(strip, strip.vertical ? strip.width / 2 : offset,
                    strip.vertical ? offset : strip.height / 2);
                const x = pos.x + (bar.anchors.left ? 0 : bar.screen.width - bar.width);
                const y = pos.y + (bar.anchors.top ? 0 : bar.screen.height - bar.height);
                return {id, x: Math.round(x), y: Math.round(y)};
            }));
        }
        function localWorkspaces(enabled: bool): void { Config.options.bar.workspaces.monitorOnly = enabled; }
        function resourcePoint(output: string): string {
            const bar = GlobalFocusGrab.persistent.find(w => w.screen.name === output);
            const target = bar && fixture.findChild(bar.contentItem, "test-resources");
            if (!target || !bar.mustShow) return "null";
            const p = bar.mapFromItem(target, target.width / 2, target.height / 2);
            // This fixture calls the method on a bottom bar. Coordinates are output-local.
            const y = bar.screen.height - bar.height + p.y;
            return y < bar.screen.height - 4 && p.y > 0 ? JSON.stringify({x: Math.round(p.x), y: Math.round(y)}) : "null";
        }
        function state(): string {
            return JSON.stringify({
                ready: Config.ready,
                editorVisible: row.visible && Config.ready,
                outputs: Quickshell.screens.map(s => {
                    const combo = fixture.findChild(row, "bar-monitor-edge:" + s.name);
                    return {name:s.name, editor:!!combo, enabled:combo?.enabled,
                        edge:BarPlacement.edgeFor(s.name), fullscreen:HyprlandData.monitorHasFullscreen(s.name),
                        snapshot:HyprlandData.monitors.find(m => m.name === s.name)?.activeWorkspace?.id};
                }),
                bars: GlobalFocusGrab.persistent.map(w => ({
                    output: w.screen.name, visible: w.visible, revealed: w.mustShow,
                    autoHide: w.autoHide, zone: w.exclusiveZone,
                    mask: [w.mask.item.x, w.mask.item.y, w.mask.item.width, w.mask.item.height],
                    size: [w.width, w.height]
                }))
            });
        }
    }
}
