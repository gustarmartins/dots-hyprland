//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.modules.settings
import qs.services
import qs.modules.ii.sidebarRight.quickToggles
import qs.modules.ii.sidebarRight.quickToggles.androidStyle

ShellRoot {
    id: fixture
    property string page: ""
    readonly property bool legacy: Quickshell.env("WIDGET_TEST_LEGACY") === "1"
    TestEvent { id: input }
    Window {
        id: win
        width: 720; height: 900; visible: true
        Component.onCompleted: requestActivate()
        AndroidFocusModeToggle {
            id: performance
            buttonIndex: 0; buttonData: ({type:"focusMode"}); expandedSize:false
            baseCellWidth:88; baseCellHeight:72; cellSize:1; cellSpacing:4
            onOpenMenu: fixture.page = "performance"
        }
        AndroidBuildQuotaToggle {
            id: quota; x:100
            buttonIndex:1; buttonData:({type:"buildQuota"}); expandedSize:true
            baseCellWidth:88; baseCellHeight:72; cellSize:2; cellSpacing:4
            onOpenMenu: fixture.page = "buildQuota"
        }
        Loader {
            id: settings
            anchors.fill: parent
            active: false
            sourceComponent: CatalogPage {
                query: "gpu governor"
                onNavigate: page => { pageId = page; query = ""; }
            }
        }
        Loader {
            anchors.fill:parent
            active:fixture.page !== ""
            onLoaded: { item.show = true; item.forceActiveFocus(); }
            sourceComponent: PolicyDialog { page:fixture.page; onDismiss:fixture.page = "" }
        }
    }
    function find(item, predicate) {
        if (!item || !item.visible) return null;
        if (predicate(item)) return item;
        for (const child of item.children ?? []) {
            const result = find(child,predicate);
            if (result) return result;
        }
        return null;
    }
    function named(name) { return find(win.contentItem,i => i.objectName === name); }
    function button(name) { return find(win.contentItem,i => i.text === name && typeof i.clicked === "function"); }
    function click(item) {
        if (!item || !item.enabled || item.width <= 0) return false;
        return input.mouseClick(item,item.width/2,item.height/2,Qt.LeftButton,Qt.NoModifier,0);
    }
    function option(label) {
        return click(find(win.contentItem,i => i.itemLabel === label));
    }
    property bool awaitingRefresh: false
    property bool brieflyStale: false
    Connections {
        target: FocusMode
        function onFreshChanged() { if (fixture.awaitingRefresh && !FocusMode.fresh) fixture.brieflyStale = true; }
    }
    property int targetStep: 0
    property int installedStep: 0
    property int reportStep: 0
    property int sortStep: 0
    property int pickerStep: 0
    property int step: 0
    property int ticks: 0
    Timer {
        interval: 400; repeat:true; running:true
        onTriggered: {
            if (++fixture.ticks > 105) { console.log("POLICY_FAIL step",fixture.step, fixture.pickerStep, fixture.named("policyChoices")?.count,fixture.named("policyChoices")?.contentY,JSON.stringify(fixture.named("quotaJobPicker")?.model),fixture.named("quotaResult")?.text,fixture.named("quotaJobPicker")?.popup.visible); stop(); return; }
            let ok = false;
            switch (fixture.step) {
            case 0: ok = BuildQuota.statusText === "On · adaptive" && fixture.click(performance); break;
            case 1: ok = fixture.click(fixture.named("performanceMaster")); break;
            case 2:
                if (!FocusMode.enabled) break;
                if (fixture.targetStep < 1 && fixture.named("graphicsOverview")?.value !== "Another service owns the latency request") {
                    if (fixture.ticks % 10 === 0) console.log("Graphics readback", fixture.named("graphicsOverview")?.value, fixture.named("performanceTarget")?.text, fixture.page);
                    break;
                }
                if (fixture.legacy || fixture.targetStep === 7) {
                    ok = fixture.click(fixture.named("performanceWindow")); break;
                }
                if (!fixture.targetStep && fixture.click(fixture.named("performanceWindow"))) fixture.targetStep++;
                else if (fixture.targetStep === 1 && fixture.option("Game · PID 21")) fixture.targetStep++;
                else if (fixture.targetStep === 2 && fixture.named("performancePriority")?.value === "Active for game") {
                    fixture.page = ""; fixture.targetStep++;
                } else if (fixture.targetStep === 3 && fixture.click(performance)) fixture.targetStep++;
                else if (fixture.targetStep === 4 && fixture.named("performanceTarget")?.text === ((FocusMode.state.app_target_version === 1 ? "Selected app · " : "Selected window · ") + "game")) {
                    console.log("VERIFY_EXITED_PIN"); fixture.targetStep++;
                } else if (fixture.targetStep === 5 && fixture.named("performancePriority")?.value === "Inactive · selected run ended"
                        && fixture.click(fixture.button("Follow keyboard focus"))) fixture.targetStep++;
                else if (fixture.targetStep === 6 && fixture.named("performanceTarget")?.text === "Following keyboard focus") fixture.targetStep++;
                break;
            case 3: ok = fixture.option("Editor · PID 22"); break;
            case 4:
                if (fixture.legacy) ok = fixture.button("Classify registered app")?.enabled;
                else ok = fixture.named("performanceTarget")?.text === ((FocusMode.state.app_target_version === 1 ? "Selected app · " : "Selected window · ") + "editor") && fixture.click(fixture.named("performanceDetails"));
                break;
            case 5: ok = fixture.button("Classify registered app")?.enabled; break;
            case 6: ok = fixture.click(fixture.button("Classify registered app")); break;
            case 7: ok = fixture.click(fixture.named("classificationCategory")); break;
            case 8: ok = fixture.option("game"); break;
            case 9: ok = fixture.click(fixture.button("Save rule")); break;
            case 10: {
                const picker = fixture.named("installedAppPicker");
                if (fixture.installedStep === 0 && !!fixture.find(win.contentItem,i => i.text === "Rule saved") && fixture.click(picker))
                    fixture.installedStep++;
                else if (fixture.installedStep === 1 && picker?.popup.opened) {
                    const search = fixture.find(win.contentItem, i => i.placeholderText === "Search");
                    if (search && fixture.click(search)) {
                        for (const ch of "private music") input.keyClick(ch.toUpperCase().charCodeAt(0),Qt.NoModifier,0);
                        fixture.installedStep++;
                    }
                } else if (fixture.installedStep === 2 && fixture.named("policyChoices")?.count === 1) {
                    input.keyClick(Qt.Key_Return,Qt.NoModifier,0);
                    fixture.installedStep++;
                } else if (fixture.installedStep === 3 && picker?.displayText === "private.music.desktop" && fixture.click(fixture.button("Save rule")))
                    fixture.installedStep++;
                else if (fixture.installedStep === 4 && !!fixture.find(win.contentItem,i => i.text === "Rule saved"))
                    ok = fixture.click(fixture.named("performanceSection"));
                break;
            }
            case 11: ok = fixture.option("Hardware controls"); break;
            case 12: ok = fixture.click(fixture.named("performanceDevice")); break;
            case 13: {
                const picker = fixture.named("performanceDevice");
                const list = fixture.find(win.contentItem, i => i.objectName === "policyChoices");
                const search = fixture.find(win.contentItem, i => i.placeholderText === "Search");
                if (!picker?.popup.opened || !search || !list) break;
                if (!fixture.awaitingRefresh && !FocusMode.state.fixturePulse) {
                    fixture.awaitingRefresh = true;
                    console.log("VERIFY_OPEN_REFRESH");
                }
                if (!FocusMode.state.fixturePulse || fixture.brieflyStale) break;
                fixture.awaitingRefresh = false;
                if (fixture.pickerStep === 0 && list.count === 35 && list.model[2].label === "CPU policy 2") {
                    input.mouseWheel(list, list.width/2, list.height/2, Qt.NoButton, Qt.NoModifier, 0, -480, 0);
                    fixture.pickerStep++;
                } else if (fixture.pickerStep === 1 && list.contentY > 0) {
                    fixture.click(search);
                    input.keyClick(Qt.Key_0,Qt.NoModifier,0);
                    fixture.pickerStep++;
                } else if (fixture.pickerStep === 2 && list.count === 4) {
                    input.keyClick(Qt.Key_Return,Qt.NoModifier,0);
                    ok = true;
                }
                break;
            }
            case 14: ok = fixture.click(fixture.named("hardwareValue")); break;
            case 15: ok = fixture.option("performance"); break;
            case 16:
                if (Quickshell.env("WIDGET_TEST_READONLY") === "1") {
                    if (fixture.named("hardwareValue")?.currentText === "performance" && !fixture.button("Apply to hardware").enabled)
                        fixture.step = 18;
                } else ok = fixture.click(fixture.button("Apply to hardware"));
                break;
            case 17:
                if (fixture.find(win.contentItem,i => i.text === "Owned request")) {
                    if (fixture.find(win.contentItem,i => i.text === "powersave")) ok = true;
                    else console.log("VERIFY_EXTERNAL_GOVERNOR");
                }
                break;
            case 18: input.keyClick(Qt.Key_Escape,Qt.NoModifier,0); ok = !fixture.page; break;
            case 19: ok = fixture.click(quota); break;
            case 20: ok = fixture.click(fixture.named("quotaPage")); break;
            case 21: ok = fixture.option("Running builds"); break;
            case 22:
                const boost = fixture.named("quotaBoost");
                const sort = fixture.named("quotaSort");
                if (fixture.sortStep === 0 && sort?.currentText === "Most CPU time" && fixture.click(sort)) fixture.sortStep++;
                else if (fixture.sortStep === 1 && fixture.option("Most RAM in use")) fixture.sortStep++;
                else if (fixture.sortStep === 2)
                    ok = sort?.sortKey === "ram" && boost && !boost.enabled
                        && fixture.named("quotaJobPicker").count === 2 && fixture.click(fixture.named("quotaJobPicker"));
                break;
            case 23: ok = fixture.option("Private compile · PID 42"); break;
            case 24: {
                const result = fixture.named("quotaResult");
                const plain = result?.getText(0, result.length) ?? "";
                ok = plain.includes("Test & <Release>") && plain.includes("Total CPU time")
                    && plain.includes("1 min 15 s") && plain.includes("CPU IDs")
                    && !plain.includes("cgroup") && fixture.click(fixture.named("quotaBoost"));
                break;
            }
            case 25: {
                const result = fixture.named("quotaResult");
                const plain = result?.getText(0, result.length) ?? "";
                if (plain.includes("BUILD / PROJECT")) { console.log("POLICY_FAIL terminal table in report"); stop(); break; }
                if (fixture.reportStep === 0 && plain.includes("Build CPU cap removed") && plain.includes("Test & <Release>")
                    && plain.includes("1 min 15 s") && plain.includes("1.5 MiB") && fixture.click(fixture.named("quotaJobPicker"))) fixture.reportStep++;
                else if (fixture.reportStep === 1 && fixture.option("All builds · shared defaults")) fixture.reportStep++;
                else if (fixture.reportStep === 2) {
                    const cpus = fixture.find(win.contentItem,i => i.from === 1 && i.to === 1024);
                    if (cpus) {
                        cpus.value = 12;
                        if (fixture.click(fixture.button("Limit logical CPUs"))) fixture.reportStep++;
                    }
                }
                else if (fixture.reportStep === 3) ok = plain.includes("CPU limit saved") && plain.includes("No active builds found.")
                    && plain.includes("12 logical CPUs.") && !plain.includes("Peak RAM");
                break;
            }
            case 26: ok = fixture.click(fixture.named("quotaPage")); break;
            case 27: ok = fixture.option("Build queue"); break;
            case 28: ok = fixture.click(fixture.named("quotaQueuePicker")); break;
            case 29: ok = fixture.option("Finished fixture · succeeded · 11111111"); break;
            case 30: ok = !fixture.named("quotaCancel").enabled && fixture.click(fixture.button("Show result")); break;
            case 31: ok = fixture.named("quotaResult")?.text.includes("succeeded"); break;
            case 32: input.keyClick(Qt.Key_Escape,Qt.NoModifier,0); ok = !fixture.page; break;
            case 33: settings.active = true; ok = true; break;
            case 34: ok = fixture.click(fixture.button("Open")); break;
            case 35: if (fixture.named("performanceMaster") && settings.item.pageId === "performance") {
                settings.item.query = "queue dispatch"; ok = true;
            } break;
            case 36: ok = fixture.click(fixture.button("Open")); break;
            case 37: if (fixture.named("quotaPage") && settings.item.pageId === "buildQuota") {
                settings.active = false; win.visible = false; ok = true;
            } break;
            case 38: if (BuildQuota.watchers === 0) { console.log("POLICY_UI_PASS"); stop(); } break;
            }
            if (ok) { fixture.step++; console.log("policy test step",fixture.step); }
        }
    }
}
