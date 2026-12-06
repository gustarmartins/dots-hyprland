//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import "modules/ii/sidebarRight/quickToggles/TileGrid.js" as TileGrid
import qs.modules.ii.sidebarRight.quickToggles
import qs.modules.ii.sidebarRight.quickToggles.androidStyle

ShellRoot {
    id: fixture
    property bool opened: false
    TestEvent { id: input }
    Window {
        id: win
        width: 650; height: 850; visible: true
        Component.onCompleted: requestActivate()
        Repeater {
            model: TileGrid.layout(Config.options.sidebar.quickToggles.android.toggles, Config.options.sidebar.quickToggles.android.columns, 7).tiles.filter(row => row.type === "memoryTools")
            delegate: AndroidToggleDelegateChooser {
                startingIndex: 0; baseCellWidth: 66; baseCellHeight: 64; spacing: 4; columns: 8
                onOpenPolicyDialog: page => { if (page === "memoryTools") fixture.opened = true; }
            }
        }
        Loader {
            anchors.fill:parent
            active:fixture.opened
            onLoaded: { item.show = true; item.forceActiveFocus(); }
            sourceComponent: PolicyDialog { page:"memoryTools"; onDismiss:fixture.opened=false }
        }
    }
    function find(node, key, value) {
        if (!node?.visible) return null;
        if (node[key] === value) return node;
        for (const child of node.children ?? []) {
            const hit = find(child,key,value);
            if (hit) return hit;
        }
        return null;
    }
    function item(name) { return find(win.contentItem,"objectName",name); }
    function option(name) { return find(win.contentItem,"itemLabel",name); }
    function click(node) {
        return !!node?.enabled && node.width > 0 && input.mouseClick(node,node.width/2,node.height/2,Qt.LeftButton,Qt.NoModifier,0);
    }
    property int step: -1
    property int attempts: 0
    Timer {
        interval: 420; repeat: true; running: true
        onTriggered: {
            if (++fixture.attempts > 52) { console.log("ADAPTER_UI_FAIL",fixture.step,MemoryTools.watchers,MemoryTools.preferences.length,MemoryTools.actions.length,MemoryTools.response,MemoryTools.readError,fixture.item("memorySection")?.width); stop(); return; }
            let ok = false;
            switch (fixture.step) {
            case -1: ok = fixture.click(fixture.item("controlTile-memoryTools")); break;
            case 0:
                ok = JSON.stringify(MemoryTools.preferences.map(row => row.key)) === JSON.stringify(JSON.parse(Quickshell.env("EXPECTED_KEYS")))
                    && JSON.stringify(MemoryTools.actions.map(row => row.id)) === JSON.stringify(JSON.parse(Quickshell.env("EXPECTED_ACTIONS")))
                    && fixture.click(fixture.item("memorySection")); break;
            case 1: ok = fixture.click(fixture.option("Preferences")); break;
            case 2: ok = fixture.click(fixture.item("memorySelection")); break;
            case 3: ok = fixture.click(fixture.option("Idle page age")); break;
            case 4:
                if (fixture.click(fixture.item("memoryValue"))) {
                    input.keyClick(Qt.Key_A, Qt.ControlModifier, 0);
                    for (const key of [Qt.Key_1,Qt.Key_2,Qt.Key_3,Qt.Key_4]) input.keyClick(key,Qt.NoModifier,0);
                    ok = true;
                }
                break;
            case 5: ok = fixture.click(fixture.item("memorySave")); break;
            case 6: if (MemoryTools.preferences.find(p => p.key === "AGE_IDLE")?.value === 1234) { win.visible = false; ok = true; } break;
            case 7: if (!MemoryTools.watchers) { console.log("ADAPTER_UI_PASS"); stop(); } break;
            }
            if (ok) fixture.step++;
        }
    }
}
