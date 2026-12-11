//@ pragma UseQApplication
import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.modules.ii.sidebarRight.quickToggles

ShellRoot {
    id: trial
    TestEvent { id: input }
    Window {
        id: win
        width: 640; height: 840; visible: true
        Component.onCompleted: requestActivate()
        PerformancePanel { id: panel; width: win.width }
    }
    function locate(item, test) {
        if (!item || !item.visible) return null;
        if (test(item)) return item;
        for (const child of item.children ?? []) {
            const found = locate(child, test);
            if (found) return found;
        }
        return null;
    }
    function click(item) { return item && item.enabled && input.mouseClick(item, item.width/2, item.height/2, Qt.LeftButton, Qt.NoModifier, 0); }
    function named(name) { return locate(win.contentItem, i => i.objectName === name); }
    function option() { return locate(win.contentItem, i => !!i.itemLabel && i.itemLabel.startsWith("osu!")); }

    property int step: 0
    property int ticks: 0
    Timer {
        interval: 100; repeat: true; running: true
        onTriggered: {
            if (++trial.ticks > 230) {
                console.error("PRIORITY_FAIL", trial.step, panel.priority.windowState, panel.priority.targetState, panel.priorityText);
                stop(); Qt.quit(); return;
            }
            const picker = trial.named("performanceWindow");
            switch (trial.step) {
                case 0:
                    if (panel.priority.windowState === "current" && panel.windows.length === 0 && picker && !picker.enabled) {
                        console.log("TRIAL_LAUNCH"); trial.step++;
                    }
                    break;
                case 1:
                    if (panel.windows.some(r => r.window.app === "osu!") && trial.click(picker)) trial.step++;
                    break;
                case 2:
                    if (trial.click(trial.option())) trial.step++;
                    break;
                case 3:
                    if (panel.priorityText === "Active for osu!" && trial.named("performanceKernel")?.value === "10000 / max"
                            && panel.selectionHint.includes("Focused window")) { console.log("TRIAL_HIDE"); trial.step++; }
                    break;
                case 4:
                    if (panel.priorityText === "Active for osu!" && panel.selectionHint.includes("Window off screen")) {
                        console.log("TRIAL_WITHDRAW"); trial.step++;
                    }
                    break;
                case 5:
                    if (panel.priority.targetState === "waiting-window" && panel.priorityText.includes("app’s window")) {
                        console.log("TRIAL_RECREATE"); trial.step++;
                    }
                    break;
                case 6:
                    if (panel.priorityText === "Active for osu!" && panel.selectionHint.includes("Visible window")) {
                        console.log("TRIAL_EXIT"); trial.step++;
                    }
                    break;
                case 7:
                    if (panel.priority.targetState === "ended" && panel.priorityText.includes("selected run ended") &&
                            panel.windows.some(r => r.window.app === "osu!" && r.window.pid !== panel.targetWindow.pid) && trial.click(picker)) trial.step++;
                    break;
                case 8:
                    if (trial.click(trial.option())) trial.step++;
                    break;
                case 9:
                    if (panel.priorityText === "Active for osu!" && panel.priority.cpu?.pid === panel.targetWindow.pid) {
                        console.log("TRIAL_SHORT_LEASE"); trial.step++;
                    }
                    break;
                case 10:
                    if (panel.priority.windowState === "stale" && !picker.enabled && panel.selectionHint.includes("current desktop window list")) {
                        console.log("TRIAL_RECOVER"); trial.step++;
                    }
                    break;
                case 11:
                    if (panel.priorityText === "Active for osu!" && trial.click(locate(win.contentItem, i => i.text === "Follow keyboard focus"))) trial.step++;
                    break;
                case 12:
                    if (panel.priority.targetState === "follow" && trial.named("performanceTarget")?.text === "Following keyboard focus") {
                        panel.visible = false; console.log("TRIAL_CLOSED"); trial.step++;
                    }
                    break;
                case 13:
                    console.log("PRIORITY_PASS"); stop(); break;
            }
        }
    }
}
