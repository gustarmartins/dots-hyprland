//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.services
import qs.modules.settings
import qs.modules.ii.sidebarRight.quickToggles
import qs.modules.ii.sidebarRight.quickToggles.androidStyle

ShellRoot {
    id: fixture
    property bool opened: false
    TestEvent { id: input }
    Window {
        id: win
        width: 700; height: 850; visible: true
        Component.onCompleted: requestActivate()
        AndroidMemoryToolsToggle {
            id: tile
            buttonIndex: 0; buttonData: ({type:"memoryTools"}); expandedSize: true
            baseCellWidth: 80; baseCellHeight: 65; cellSize: 2; cellSpacing: 4
            onOpenMenu: fixture.opened = true
        }
        AndroidGpuMemoryToggle {
            id: gpu; x: 175
            buttonIndex: 1; buttonData: ({type:"gpuMemory"}); expandedSize: true
            baseCellWidth: 80; baseCellHeight: 65; cellSize: 2; cellSpacing: 4
            onOpenMenu: fixture.opened = true
        }
        AndroidZramWritebackToggle {
            x: 10; y: 95
            buttonIndex: 2; buttonData: ({type:"zramWriteback"}); expandedSize: true
            baseCellWidth: 80; baseCellHeight: 65; cellSize: 2; cellSpacing: 4
            onOpenMenu: fixture.opened = true
        }
        AndroidZramRecompressToggle {
            x: 185; y: 95
            buttonIndex: 3; buttonData: ({type:"zramRecompress"}); expandedSize: true
            baseCellWidth: 80; baseCellHeight: 65; cellSize: 2; cellSpacing: 4
            onOpenMenu: fixture.opened = true
        }
        AndroidMemoryCompactToggle {
            x: 10; y: 175
            buttonIndex: 4; buttonData: ({type:"memoryCompact"}); expandedSize: true
            baseCellWidth: 80; baseCellHeight: 65; cellSize: 2; cellSpacing: 4
            onOpenMenu: fixture.opened = true
        }
        AndroidMemoryDropCachesToggle {
            x: 185; y: 175
            buttonIndex: 5; buttonData: ({type:"dropCaches"}); expandedSize: true
            baseCellWidth: 80; baseCellHeight: 65; cellSize: 2; cellSpacing: 4
            onOpenMenu: fixture.opened = true
        }
        Loader {
            id: settings
            anchors.fill: parent
            active: false
            sourceComponent: CatalogPage {
                query: "incompressible"
                onNavigate: page => { pageId = page; query = ""; }
            }
        }
        Loader {
            anchors.fill: parent
            active: fixture.opened
            onLoaded: { item.show = true; item.forceActiveFocus(); }
            sourceComponent: PolicyDialog { page: "memoryTools"; onDismiss: fixture.opened = false }
        }
    }
    function find(item, predicate) {
        if (!item?.visible) return null;
        if (predicate(item)) return item;
        for (const child of item.children ?? []) {
            const match = find(child, predicate);
            if (match) return match;
        }
        return null;
    }
    function named(name) { return find(win.contentItem, item => item.objectName === name); }
    function click(item) {
        return !!item?.enabled && item.width > 0 && input.mouseClick(item, item.width/2, item.height/2, Qt.LeftButton, Qt.NoModifier, 0);
    }
    function option(label) { return click(find(win.contentItem, item => item.itemLabel === label)); }
    function type(text) {
        const field = named("memoryValue");
        if (!click(field)) return false;
        input.keyClick(Qt.Key_A, Qt.ControlModifier, 0);
        for (const char of text) input.keyClick(char.charCodeAt(0), Qt.NoModifier, 0);
        return true;
    }
    property bool openedReceipt: false
    property int step: 0
    readonly property var families: [
        ["Writeback", "zramWriteback"], ["Recompress", "zramRecompress"],
        ["Compact", "memoryCompact"], ["Caches", "dropCaches"]]
    property int family: 0
    property int remaining: 128
    Timer {
        interval: 420; repeat: true; running: true
        onTriggered: {
            if (--fixture.remaining < 0) { console.log("MEMORY_FAIL step", fixture.step, MemoryTools.response, MemoryTools.readError, MemoryTools.watchers, fixture.named("memorySelection")?.currentText); stop(); return; }
            let ok = false;
            switch (fixture.step) {
            case 0: ok = MemoryTools.actions.length === 5 && fixture.click(tile); break;
            case 1: ok = fixture.click(fixture.named("memorySection")); break;
            case 2: ok = fixture.option("Preferences"); break;
            case 3: ok = fixture.named("memoryValue")?.text === "256" && fixture.type("0"); break;
            case 4: ok = !fixture.named("memorySave")?.enabled && fixture.type("512"); break;
            case 5: ok = fixture.click(fixture.named("memorySave")); break;
            case 6: ok = MemoryTools.response === "Saved PASS" && fixture.click(fixture.named("memorySelection")); break;
            case 7: ok = fixture.option("Page type"); break;
            case 8: ok = fixture.click(fixture.named("memoryChoice")); break;
            case 9: ok = fixture.option("incompressible"); break;
            case 10: ok = fixture.click(fixture.named("memorySave")); break;
            case 11: ok = MemoryTools.response === "Saved PAGES" && fixture.click(fixture.named("memoryGroup")); break;
            case 12: ok = fixture.option("Recompression"); break;
            case 13: ok = fixture.click(fixture.named("memoryBool")); break;
            case 14: ok = fixture.click(fixture.named("memorySave")); break;
            case 15: ok = MemoryTools.response === "Saved AUTO" && fixture.click(fixture.named("memorySection")); break;
            case 16: ok = fixture.option("Run an action"); break;
            case 17: ok = fixture.click(fixture.named("memoryGroup")); break;
            case 18: ok = fixture.option("GPU"); break;
            case 19: ok = fixture.named("memorySelection")?.currentText === "Evict VRAM" && fixture.click(fixture.named("memoryRun")); break;
            case 20: if (fixture.named("memoryCancel-test-op-42")?.enabled) { input.keyClick(Qt.Key_Escape, Qt.NoModifier, 0); ok = true; } break;
            case 21: ok = !fixture.opened && fixture.click(fixture.named("memoryManage-gpuMemory")); break;
            case 22: ok = fixture.click(fixture.named("memoryCancel-test-op-42")); break;
            case 23: ok = !MemoryTools.operations.length && MemoryTools.response === "Cancellation confirmed" && fixture.click(fixture.named("memoryGroup")); break;
            case 24: ok = fixture.option(fixture.families[fixture.family][0]); break;
            case 25: ok = fixture.click(fixture.named("memoryRun")); break;
            case 26: if (fixture.named("memoryCancel-test-op-42")?.enabled) { input.keyClick(Qt.Key_Escape, Qt.NoModifier, 0); ok = true; } break;
            case 27: ok = !fixture.opened && fixture.click(fixture.named("memoryManage-" + fixture.families[fixture.family][1])); break;
            case 28: ok = fixture.click(fixture.named("memoryCancel-test-op-42")); break;
            case 29:
                if (!MemoryTools.operations.length && MemoryTools.response === "Cancellation confirmed") {
                    if (!fixture.openedReceipt) {
                        fixture.openedReceipt = fixture.click(fixture.named("lastMemoryReceipt"));
                        break;
                    }
                    if (!fixture.find(win.contentItem, item => item.text === "Partial result · exit 130")) break;
                    fixture.openedReceipt = false;
                    if (++fixture.family < fixture.families.length) fixture.step = 23; else ok = true;
                }
                break;
            case 30: ok = fixture.click(fixture.named("memoryToolsMaster")); break;
            case 31: if (!MemoryTools.enabled && !fixture.named("memorySection")) { input.keyClick(Qt.Key_Escape,Qt.NoModifier,0); ok = true; } break;
            case 32: if (!fixture.opened) { settings.active = true; ok = true; } break;
            case 33: ok = fixture.click(fixture.find(win.contentItem, item => item.text === "Open" && typeof item.clicked === "function")); break;
            case 34: if (settings.item.pageId === "memoryTools" && fixture.named("memoryToolsMaster")) { settings.active = false; win.visible = false; ok = true; } break;
            case 35: if (MemoryTools.watchers === 0) { console.log("MEMORY_UI_PASS"); stop(); } break;
            }
            if (ok) fixture.step++;
        }
    }
}
