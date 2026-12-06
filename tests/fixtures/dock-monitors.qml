//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.bar
import qs.modules.ii.verticalBar
import qs.modules.ii.overview
import qs.modules.ii.dock
import qs.modules.settings
import "modules/settings/SettingsCatalog.js" as Catalog

ShellRoot {
    id: fixture
    Overview {}
    Bar {}
    VerticalBar {}
    LazyLoader { id: dock; active: Config.ready && Config.options.dock.enable; component: Dock {} }
    FloatingWindow {
        id: settings
        visible: false
        implicitWidth: 720; implicitHeight: 600
        CatalogPage { id: page; anchors.fill: parent; pageId: "workspaces" }
    }
    function find(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        for (const child of item.children ?? []) {
            const result = find(child, name);
            if (result) return result;
        }
        return null;
    }
    IpcHandler {
        target: "test"
        function set(path: string, json: string): string {
            const [group, key] = path.split(".");
            const next = JSON.parse(decodeURIComponent(json));
            Config.options[group][key] = next;
            Config.flushPendingWrites();
            return JSON.stringify({input: next, value: Config.options[group][key]});
        }
        function lock(locked: bool): void { GlobalStates.screenLocked = locked; }
        function showSettings(show: bool): void { settings.visible = show; }
        function choose(output: string, field: string, value: string): string {
            const editor = fixture.find(page, "dock-output-select");
            if (!editor) return "no display editor";
            const index = editor.model.findIndex(row => row.value === output);
            if (index < 0) return "output missing: " + JSON.stringify(editor.model);
            editor.activated(index);
            const combo = fixture.find(page, "dock-output-" + field);
            if (!combo) return "missing field: " + field;
            const which = combo.model.findIndex(row => String(row.value) === value.slice(1));
            if (which < 0) return "missing value " + value + " in " + JSON.stringify(combo.model);
            combo.activated(which);
            return "ok";
        }
        function press(name: string): bool {
            const button = fixture.find(page, name);
            if (!button?.enabled || !button.visible) return false;
            button.clicked();
            return true;
        }
        function state(): string {
            const picker = fixture.find(page, "dock-fetch-open")?.parent?.parent;
            return JSON.stringify({source: picker?.source, ids: picker?.candidates?.map(e => e.id),
                status: picker?.status, pins: Config.options.dock.pinnedApps, ready: Config.ready});
        }
        function geometry(output: string): string {
            const d = dock.item?.instance(output);
            const panel = d?.panel;
            if (!panel) return "null";
            const hit = panel.mask.item;
            const list = fixture.find(panel.contentItem, "dock-app-list");
            return JSON.stringify({mask: [hit.x, hit.y, hit.width, hit.height],
                bar: d.barDepth, lane: panel.lane, progress: panel.progress,
                ids: list.entries.map(e => e.appId), preview: list.previewOpen, solitary: d.monitor?.solitary, blockers: d.monitor?.solitaryBlockedBy,
                policy: d.policy, yielding: DockPlacement.isSolitary(d.monitor)});
        }
        function openOverview(output: string): void {
            const p = dock.item?.instance(output)?.panel;
            fixture.find(p?.contentItem, "dock-overview")?.clicked();
        }
        function closeOverview(): void { GlobalStates.overviewOpen = false; }
        function motion(): string {
            return JSON.stringify({duration: WorkspaceMotion.duration, glass: WorkspaceMotion.isLiquidGlass,
                spring: WorkspaceMotion.isSpringyStyle, fast: WorkspaceMotion.isFastStyle});
        }
        function appPoint(output: string, app: string): string {
            const panel = dock.item?.instance(output)?.panel;
            const list = fixture.find(panel?.contentItem, "dock-app-list");
            const button = fixture.find(list, "dock-app-" + app);
            if (!button) return "null";
            const pos = panel.mapFromItem(button, button.width / 2, button.height / 2);
            return JSON.stringify([pos.x, pos.y]);
        }
    }
}
