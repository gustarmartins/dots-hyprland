//@ pragma UseQApplication
//@ pragma Env QS_DISABLE_DMABUF=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.sidebarRight

ShellRoot {
    id: fixture
    SidebarRight { id: sidebar }

    function find(item, match) {
        if (!item || !item.visible) return null;
        if (match(item)) return item;
        for (const child of item.children || []) {
            const hit = find(child, match);
            if (hit) return hit;
        }
        return null;
    }

    IpcHandler {
        target: "test"
        function open(output: string): void {
            sidebar.testWindow.screen = Quickshell.screens.find(s => s.name === output);
            GlobalStates.sidebarRightOpen = true;
        }
        function widenAwakeTile(): void {
            const tiles = Config.options.sidebar.quickToggles.android.toggles;
            Config.options.sidebar.quickToggles.android.toggles = tiles.map(tile =>
                tile.type === "idleInhibitor" ? Object.assign({}, tile, {size:2}) : tile);
        }
        function expandTile(): void {
            Config.options.sidebar.quickToggles.android.toggles = [{type:"vrr",column:0,row:0,size:5,height:3}];
        }
        function state(): string {
            return JSON.stringify({open:GlobalStates.sidebarRightOpen, watchers:Vrr.watchers, sleepWatchers:Idle.watchers, monitors:Vrr.monitors, error:Vrr.error});
        }
        function locate(value: string): string {
            const win = sidebar.testWindow;
            const item = fixture.find(win.contentItem.Window.window.contentItem, i => i.objectName === value || i.text === value);
            if (!item) return "null";
            const at = win.mapFromItem(item, item.width / 2, item.height / 2);
            return JSON.stringify({x:at.x, y:at.y, width:item.width, height:item.height, text:item.displayText ?? item.text ?? ""});
        }
    }
}
