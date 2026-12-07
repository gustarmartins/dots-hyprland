import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import QtQuick.Window
import qs.modules.common
import qs.services
import qs.modules.common.widgets
import qs.modules.settings

ColumnLayout {
    id: root
    spacing: 8
    property var snapshot: ({})
    property var inspection: ({})
    property bool reviewingRules: false
    property string selection: ""
    property bool detailsOpen: false
    readonly property var pinnedRow: windows.find(row => matchesTarget(row.window, snapshot.target))
    readonly property var targetWindow: snapshot.target
    readonly property bool targetKnown: snapshot.target !== undefined
    readonly property bool targetLost: FocusMode.fresh && FocusMode.state.reason === "selected-window-gone"
    readonly property string priorityText: {
        const state = FocusMode.state;
        if (!FocusMode.fresh || !FocusMode.enabled || FocusMode.busy) return FocusMode.statusText;
        if (root.targetLost) return "Inactive · selected window unavailable";
        if (FocusMode.active) {
            if (!root.targetKnown) return "Checking priority recipient…";
            if (root.targetWindow) {
                if (!root.pinnedRow || state.pid !== root.targetWindow.pid ||
                    state.daemon_generation !== root.targetWindow.generation ||
                    state.reason === "focused-cpu-boost") return "Checking selected window…";
                return "Active for " + root.targetWindow.app;
            }
            const owner = root.windows.find(row => row.window.pid === state.pid
                && row.window.generation === state.daemon_generation);
            return "Active for " + (owner?.window.app ?? ("PID " + state.pid));
        }
        if (state.reason === "selected-scope-shared") return "Inactive · apps share a CPU group";
        if (["no-isolated-focused-workload", "selected-scope-ineligible"].includes(state.reason)) {
            switch (state.scope_detail) {
                case "process-identity-unavailable": return "Inactive · executable could not be verified";
                case "process-identity-changed": return "Inactive · window process changed";
                case "multiple-process-trees": return "Inactive · apps share a CPU group";
                default: return "Inactive · app needs its own CPU group";
            }
        }
        return FocusMode.statusText;
    }
    property string ruleId: ""
    property var installedSelection: null
    readonly property var ruleSelector: installedSelection?.selector ?? selector
    readonly property var installedApps: section.currentIndex !== 1 ? [] :
        Array.from(DesktopEntries.applications.values).filter(entry => !entry.runInTerminal && entry.command.length)
            .map(entry => ({id:entry.id, label:entry.name + " · " + entry.id, entry:entry}))
    property string deviceId: ""
    property string requestedValue: ""
    property string message: ""
    property bool failed: false
    readonly property var windows: snapshot.windows ?? []
    readonly property var window: windows.find(w => w.key === selection)?.window
    readonly property var rules: snapshot.rules ?? []
    readonly property var rule: rules.find(r => r.id === ruleId)
    readonly property var devices: snapshot.devices ?? []
    readonly property var device: devices.find(d => d.id === deviceId)
    readonly property bool hardwareShown: visible && (Window.window?.visible ?? false) && FocusMode.enabled && section.currentIndex === 2
    readonly property string currentSetting: governor.path && governor.observed ? governor.observed : (device?.current ?? "")
    readonly property var selector: inspection.identity?.application_selector
    readonly property bool supported: FocusMode.state.window_target_version === 1
    readonly property bool editable: !FocusMode.busy && !worker.running
    readonly property bool usable: FocusMode.fresh && FocusMode.enabled && !FocusMode.busy && !worker.running
    property string script: Quickshell.shellPath("scripts/performance-panel.py")
    function submit(action, fields = {}) {
        if (worker.submit(Object.assign({action:action}, fields))) { message = ""; failed = false; }
    }
    function matchesTarget(w, target) {
        if (!w || !target || w.pid !== target.pid || w.app !== target.app ||
            String(w.birth) !== String(target.birth) || w.generation !== target.generation) return false;
        if (target.instance) return w.instance === target.instance;
        return w.slot === target.slot && String(w.first) === String(target.first) && String(w.epoch) === String(target.epoch);
    }
    function refresh() {
        if (FocusMode.enabled || FocusMode.needsRestore || reviewingRules) worker.submit({action:"snapshot"});
    }
    function inspectSelection() {
        inspection = {};
        if (window && detailsOpen) submit("inspect", {window:window});
    }
    function choose(row) {
        if (!row) return;
        if (supported && row.window.slot && !matchesTarget(row.window, snapshot.target)) {
            submit(row.window.instance && FocusMode.state.app_target_version === 1 ? "pin-app" : "pin", {window:row.window});
        } else {
            selection = row.key;
            detailsOpen = true;
            inspectSelection();
        }
    }
    function readable(value) {
        return String(value || "Unknown").replace(/[-_]/g, " ");
    }
    function matchingRule(selector) {
        return rules.find(row => Object.keys(selector).every(key => row.selector[key] === selector[key])
            && Object.keys(row.selector).length === Object.keys(selector).length);
    }
    function editRule(row) {
        ruleId = row?.id ?? "";
        category.chosenIndex = category.model.indexOf(row?.category ?? "unknown");
        classification.chosenIndex = classification.model.indexOf(row?.override ?? "inherit");
    }
    FileView {
        id: governor
        property string observed: ""
        path: root.hardwareShown && root.device?.kind === "cpu" ? root.device.governorPath ?? "" : ""
        printErrors: false
        onPathChanged: observed = ""
        onLoadFailed: observed = ""
        onLoaded: {
            const value = text().trim();
            if (value !== (observed || root.device?.current)) root.requestedValue = "";
            observed = value;
        }
    }
    Timer {
        // sysfs governor writes by cpupower do not reliably produce inotify events.
        interval: 3000
        running: governor.path.length > 0
        repeat: true
        onTriggered: governor.reload()
    }
    Component.onCompleted: refresh()
    Connections {
        target: FocusMode
        function onEnabledChanged() {
            if (FocusMode.enabled) root.refresh();
            else { root.snapshot = {}; root.inspection = {}; root.selection = ""; root.installedSelection = null; }
        }
    }
    PanelCommand {
        id: worker
        script: root.script
        onFinished: (req, data) => {
            if (error) { root.message = error; root.failed = true; return; }
            if (!FocusMode.enabled && !FocusMode.needsRestore && !root.reviewingRules) return;
            if (req.action === "snapshot") {
                root.snapshot = data;
                root.requestedValue = "";
                if (root.installedSelection) root.editRule(root.matchingRule(root.installedSelection.selector));
                else if (root.ruleId && !root.rule) root.editRule(null);
                root.inspection = {};
                if (data.target) root.selection = root.pinnedRow?.key ?? "";
                else if (root.supported || !root.window) root.selection = root.windows.find(w => w.focused)?.key ?? "";
                if (section.currentIndex === 0) root.inspectSelection();
            } else if (req.action === "inspect-installed") {
                root.installedSelection = {selector:data.selector, manifest:req.manifest};
                root.editRule(root.matchingRule(data.selector));
            } else if (req.action === "inspect") {
                if (JSON.stringify(req.window) === JSON.stringify(root.window)) root.inspection = data;
                if (!root.ruleId) root.editRule(null);
            } else {
                root.message = data.message ?? "";
                root.refresh();
            }
        }
    }
    component Info: StyledText { Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText }
    component Reading: RowLayout {
        required property string label
        required property string value
        property color accent: Appearance.m3colors.m3onSurface
        Layout.fillWidth: true
        spacing: 12
        Info { text: parent.label; color: Appearance.m3colors.m3onSurfaceVariant }
        Info { text: parent.value; color: parent.accent; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignRight }
    }
    RowLayout {
        Layout.fillWidth: true
        MaterialSymbol { text: "speed"; iconSize: 24; color: Appearance.m3colors.m3primary }
        Info { text: "Performance"; font.pixelSize: 20; font.weight: Font.DemiBold }
        SettingsButton {
            objectName: "performanceMaster"
            text: FocusMode.needsRestore ? "Retry restore" : FocusMode.enabled ? "Turn off" : "Turn on"
            enabled: !FocusMode.busy && !worker.running && (FocusMode.available || FocusMode.enabled || FocusMode.needsRestore)
            onClicked: FocusMode.setEnabled(!FocusMode.enabled && !FocusMode.needsRestore)
        }
    }
    Info {
        visible: !FocusMode.enabled
        text: FocusMode.statusText
    }
    SettingsButton {
        visible: !FocusMode.enabled
        text: root.reviewingRules ? "Close saved classifications" : "Manage saved app classifications"
        enabled: root.editable
        onClicked: {
            root.reviewingRules = !root.reviewingRules;
            if (root.reviewingRules) { section.chosenIndex = 1; root.refresh(); }
        }
    }
    PolicyPicker {
        id: section; title: "Performance controls"
        objectName: "performanceSection"
        visible: FocusMode.enabled
        model: ["App priority", "Saved classifications", "Hardware controls"]
        Accessible.name: "Performance controls"
        onActivated: {
            if (currentIndex === 0) root.inspectSelection();
            if (currentIndex === 2) BuildQuota.refresh();
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: FocusMode.enabled && section.currentIndex === 0
        spacing: 8
        Info {
            objectName: "performanceTarget"
            font.pixelSize: 18
            font.weight: Font.DemiBold
            text: !root.targetKnown ? "Reading selection…" : root.targetWindow
                ? "Selected window · " + root.targetWindow.app : "Following keyboard focus"
        }
        Reading {
            objectName: "performancePriority"
            label: "CPU priority"
            value: root.priorityText
            accent: value.startsWith("Active for ") ? Appearance.m3colors.m3primary : Appearance.m3colors.m3onSurface
        }
        Info {
            color: Appearance.m3colors.m3onSurfaceVariant
            visible: root.targetKnown && root.supported
            text: root.targetLost ? "Open the app, then refresh the list and select its current window."
                : root.targetWindow ? "Priority stays with this running selection when you switch windows."
                : "Choose a running window to keep CPU priority there when focus moves."
        }
        PolicyPicker {
            id: windowPicker; alphabetical: true
            title: root.supported ? "Choose a window for CPU priority" : "Inspect a running app"
            objectName: "performanceWindow"
            model: root.windows
            textRole: "label"
            currentIndex: root.windows.findIndex(w => w.key === (root.supported ? root.pinnedRow?.key : root.selection))
            displayText: !root.supported ? "Inspect a running app…" : root.targetWindow ? "Change selected window…" : "Choose a running window…"
            enabled: root.usable && count > 0
            onActivated: i => root.choose(root.windows[i])
        }
        Info {
            visible: !root.supported || (!root.windows.length && !worker.running)
            color: Appearance.m3colors.m3onSurfaceVariant
            text: !root.supported ? "This CryoD version supports keyboard focus only."
                                  : "No running windows are available. Refresh to check again."
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            SettingsButton {
                text: "Follow keyboard focus"
                visible: !!root.snapshot.target
                enabled: root.usable
                onClicked: root.submit("follow")
            }
            SettingsButton { text: "Refresh"; enabled: !worker.running; onClicked: root.refresh() }
            SettingsButton {
                objectName: "performanceDetails"
                text: root.detailsOpen ? "Hide details" : "App details"
                visible: !!root.window || root.detailsOpen
                enabled: root.editable
                onClicked: {
                    root.detailsOpen = !root.detailsOpen;
                    if (root.detailsOpen) root.inspectSelection();
                }
            }
        }
        Reading {
            label: "System GPU / latency boost"
            value: !root.targetKnown ? "Reading…" : !FocusMode.hardwareLeased
                ? (FocusMode.hardwareEnabled ? "Requested" : "Off")
                : root.snapshot.latencyUnit === "active" && root.snapshot.gpuMode === "high"
                    ? "Applied at last refresh" : "Requested · unconfirmed"
        }
        Reading { visible: root.detailsOpen && FocusMode.active; label: "Priority owner"; value: "PID " + (FocusMode.state.pid ?? "") }
        Info {
            visible: root.detailsOpen && FocusMode.state.leased === true
            text: FocusMode.state.scope ?? ""
            color: Appearance.m3colors.m3onSurfaceVariant
        }
        Reading {
            visible: root.detailsOpen && FocusMode.state.leased === true
            label: "CPU weight / utilization floor"
            value: root.snapshot.cpu?.scope && root.snapshot.cpu.scope === FocusMode.state.scope
                ? root.snapshot.cpu.weight + " / " + root.snapshot.cpu.clamp : "Readback unavailable"
        }
        ColumnLayout {
            visible: root.detailsOpen && !!root.inspection.identity
            Layout.fillWidth: true
            Reading { label: "Workload"; value: root.readable(root.inspection.identity?.grouping) }
            Reading { label: "Registered app"; value: root.selector?.app_id ?? "Unverified" }
            Reading { label: "Heavy model"; value: root.readable(root.inspection.assessment?.category) + " / " + root.readable(root.inspection.assessment?.override) }
            Reading { label: "Observation permission"; value: root.inspection.consent?.consent_current
                ? root.readable(root.inspection.consent.consent?.observe?.reason) : "Unconfirmed" }
            Reading {
                visible: root.inspection.consent?.consent_current === true
                label: "Background CPU priority"
                value: root.readable(root.inspection.consent?.consent?.cpu_deprioritize?.reason)
            }
            Info {
                text: [root.inspection.identity?.reason, root.inspection.assessment?.reason].filter(Boolean).map(root.readable).join(" · ")
                visible: text.length > 0
                color: Appearance.m3colors.m3onSurfaceVariant
            }
        }
        SettingsButton {
            visible: root.detailsOpen && !!root.selector
            text: "Classify registered app"
            enabled: root.usable && !!root.selector && !!root.snapshot.revision
            onClicked: {
                root.installedSelection = null;
                root.editRule(root.matchingRule(root.selector)); section.chosenIndex = 1;
            }
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: (FocusMode.enabled || root.reviewingRules) && section.currentIndex === 1
        Info { text: "Classifications tell CryoD how to treat an app across launches. Choose a running window under App priority to assign CPU priority." }
        PolicyPicker {
            objectName: "installedAppPicker"
            title: "Installed applications"
            alphabetical: true
            model: root.installedApps
            textRole: "label"
            currentIndex: -1
            displayText: root.installedSelection?.selector.app_id ?? "Choose an installed application"
            enabled: root.editable
            onActivated: i => {
                root.installedSelection = null;
                root.inspection = {};
                root.editRule(null);
                const manifest = CryoDAppLaunch.manifest(model[i].entry);
                if (manifest) root.submit("inspect-installed", {manifest:manifest});
            }
        }
        PolicyPicker {
            id: rulePicker; alphabetical: true; title: "Saved classifications"
            model: [{id:"",label:root.ruleSelector ? "Selected app · " + root.ruleSelector.app_id : "Choose an existing rule"}].concat(root.rules)
            textRole: "label"
            currentIndex: model.findIndex(r => r.id === root.ruleId)
            enabled: root.editable
            onActivated: i => { if (i) root.installedSelection = null; root.editRule(i ? root.rules[i-1] : null); }
        }
        Info { text: "App category" }
        PolicyPicker { id: category; title: "App category"; objectName: "classificationCategory"; model: ["unknown","game","social","other"]; enabled: root.editable }
        Info { text: "Heavy classification · Inherit uses the app’s legacy Heavy flag. Auto uses observations." }
        PolicyPicker { id: classification; title: "Heavy classification"; model: ["inherit","auto","always","never"]; enabled: root.editable }
        Info { text: root.snapshot.revision ? (root.snapshot.adopted ? "Saved rules adopted by CryoD" : "Saved rules awaiting adoption") : "Rules unavailable" }
        RowLayout {
            SettingsButton {
                text: "Save rule"
                enabled: root.editable && !!root.snapshot.revision && (!!root.rule || (!root.ruleId && (!!root.installedSelection || (!!root.selector && !!root.window))))
                onClicked: root.submit("rule", Object.assign({revision:root.snapshot.revision, category:category.currentText,
                    override:classification.currentText}, root.installedSelection ?? (root.rule ? {id:root.ruleId} : {window:root.window,selector:root.selector})))
            }
            SettingsButton {
                text: "Remove rule"; enabled: root.editable && !!root.rule
                onClicked: root.submit("remove", {revision:root.snapshot.revision,id:root.ruleId})
            }
            SettingsButton { text: "Refresh"; enabled: !worker.running; onClicked: root.refresh() }
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: FocusMode.enabled && section.currentIndex === 2
        Reading {
            label: "GPU and latency boost"
            value: FocusMode.hardwareLeased || FocusMode.hardwareEnabled ? "Requested" : "Off"
            accent: FocusMode.hardwareLeased ? Appearance.m3colors.m3primary : Appearance.m3colors.m3onSurface
        }
        Reading { visible: !!root.snapshot.gpuMode; label: "GPU clock mode"; value: root.snapshot.gpuMode ?? "" }
        Reading { visible: !!root.snapshot.latencyUnit; label: "DMA latency service"; value: root.snapshot.latencyUnit ?? "" }
        SettingsButton {
            text: FocusMode.hardwareEnabled ? "Disable hardware boost" : "Enable hardware boost"
            enabled: root.usable && (FocusMode.hardwareEnabled || !Object.keys(root.snapshot.leases ?? {}).some(k => k.startsWith("gpu:")))
            onClicked: FocusMode.setHardwareEnabled(!FocusMode.hardwareEnabled)
        }

        PolicyPicker {
            objectName: "performanceDevice"
            title: "CPU policies and GPUs"; alphabetical: true
            model: root.devices; textRole: "label"
            currentIndex: root.devices.findIndex(d => d.id === root.deviceId)
            displayText: currentIndex < 0 ? "Select a CPU policy or GPU" : currentText
            enabled: root.usable
            onActivated: i => { root.deviceId = root.devices[i].id; root.requestedValue = ""; }
        }
        Reading {
            visible: !!root.device
            label: root.device?.kind === "cpu" ? "Governor" : root.device?.kind === "gpu" ? "GPU profile" : "System CPU boost"
            value: root.device?.names?.[root.currentSetting] ?? root.currentSetting
            accent: Appearance.m3colors.m3primary
        }
        Reading {
            visible: root.device?.kind === "cpu"
            label: "Driver / policy CPUs"
            value: (root.device?.driver ?? "") + " / " + (root.device?.cpus ?? "")
        }
        Reading {
            visible: root.device?.kind === "cpu"
            label: "Frequency limits"
            value: Number(root.device?.minimum ?? 0)/1000 + "–" + Number(root.device?.maximum ?? 0)/1000 + " MHz"
        }
        Reading {
            visible: root.device?.kind === "cpu" && BuildQuota.known
            label: "Build CPU policy"
            value: BuildQuota.statusText
        }
        PolicyPicker {
            id: valuePicker; title: "Hardware setting"
            objectName: "hardwareValue"
            model: (root.device?.choices ?? []).map(v => ({value:v,label:root.device?.names?.[v] ?? v}))
            textRole: "label"
            currentIndex: model.findIndex(row => row.value === root.requestedValue)
            displayText: currentIndex < 0 ? "Choose a hardware setting" : currentText
            enabled: root.editable && count > 0
            onActivated: i => root.requestedValue = model[i].value
        }
        Info {
            visible: root.device?.kind === "cpu"
            text: root.requestedValue === "schedutil" || (!root.requestedValue && root.currentSetting === "schedutil")
                ? "Schedutil follows scheduler demand. An active CryoD utilization floor can raise frequency within this policy."
                : root.requestedValue === "performance" || (!root.requestedValue && root.currentSetting === "performance")
                ? "Performance requests the policy’s maximum frequency. Build CPU limits still apply."
                : "All workloads on these policy CPUs share the selected governor."
            color: Appearance.m3colors.m3onSurfaceVariant
        }
        Reading {
            visible: !!root.snapshot.leases?.[root.deviceId]
            label: "Owned request"
            value: root.snapshot.leases?.[root.deviceId]?.after ?? ""
        }
        Info {
            visible: !!root.device && !root.snapshot.hardwarePanel
            text: root.device?.kind === "cpu" ? "This installation provides governor readback. Use cpupower for changes."
                : "This installation provides readback for this control. Panel writes require the updated CryoD helper."
            color: Appearance.m3colors.m3onSurfaceVariant
        }
        Info {
            visible: root.device?.kind === "gpu" && root.snapshot.hardwarePanel
            text: FocusMode.hardwareLeased ? "Turn off the high-clock boost before changing the GPU profile."
                : "Applying a GPU profile selects manual clock mode."
        }
        RowLayout {
            SettingsButton {
                text: "Apply to hardware"
                enabled: root.usable && root.snapshot.hardwarePanel === true && !!root.device && valuePicker.currentIndex >= 0
                    && (root.currentSetting !== root.requestedValue || (root.device.kind === "gpu" && root.device.dpm !== "manual"))
                    && !root.snapshot.leases?.[root.deviceId] && !(root.device.kind === "gpu" && FocusMode.hardwareLeased)
                onClicked: root.submit("hardware", {id:root.deviceId,before:root.currentSetting,dpm:root.device.dpm,
                    value:root.requestedValue})
            }
            SettingsButton {
                text: "Restore previous"
                enabled: root.usable && !!root.snapshot.leases?.[root.deviceId]
                onClicked: root.submit("restore", {id:root.deviceId})
            }
            SettingsButton { text: "Refresh"; enabled: !worker.running; onClicked: root.refresh() }
        }
    }
    Info {
        color: root.failed || FocusMode.error || root.snapshot.errors?.length ? Appearance.m3colors.m3error : Appearance.m3colors.m3primary
        text: [FocusMode.error, root.message, ...(root.snapshot.errors ?? [])].filter(Boolean).join("\n")
        visible: text.length > 0
    }
}
