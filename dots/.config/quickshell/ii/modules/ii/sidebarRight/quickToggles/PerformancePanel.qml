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
    property var priority: ({})
    readonly property bool priorityShown: visible && (Window.window?.visible ?? false)
            && FocusMode.enabled && section.currentIndex === 0
    property bool reviewingRules: false
    property string selection: ""
    property bool detailsOpen: false
    readonly property var pinnedRow: windows.find(row => matchesTarget(row.window, priority.target))
    readonly property var targetWindow: priority.target
    readonly property bool targetKnown: priority.target !== undefined && priority.targetState !== "unavailable"
    readonly property bool appPins: FocusMode.state.app_target_version === 1
    readonly property string selectionHint: {
        if (!targetKnown) return "Reading the current selection from CryoD."
        if (!targetWindow) return appPins ? "Choose a running app to apply CPU priority for this run."
                : "Choose a window to keep its CPU priority when focus moves."
        switch (priority.targetState) {
            case "previous-daemon": return "CryoD restarted. Choose the current run of " + targetWindow.app + "."
            case "ended": return "PID " + targetWindow.pid + " ended. " + (windows.some(row => row.window.app === targetWindow.app)
                    ? "A new run of " + targetWindow.app + " is available to select." : "Choose the new run after relaunch.")
            case "changed": return "The window or process group changed. Choose its current entry."
            case "waiting-window": return "PID " + targetWindow.pid + " is running. CryoD is waiting for its window."
            case "unverified": return "CryoD could not confirm the selected process."
            case "waiting-inventory": return "Waiting for a current desktop window list."
        }
        if (!pinnedRow) return "Waiting for the selected window."
        const location = pinnedRow.focused ? "Focused window" : pinnedRow.visible === true ? "Visible window"
                : pinnedRow.visible === false ? "Window off screen" : "Window reported"
        return "PID " + targetWindow.pid + " · " + location + (targetWindow.instance
                ? " · Priority follows this run across focus changes." : " · Priority stays with this window.")
    }
    readonly property bool kernelMatched: !!priority.cpu?.scope && priority.cpu.scope === FocusMode.state.scope
            && priority.cpu.pid === FocusMode.state.pid && priority.cpu.generation === FocusMode.state.daemon_generation
    readonly property bool recipientMatched: FocusMode.active && root.targetKnown && (root.targetWindow
            ? !!root.pinnedRow && FocusMode.state.pid === root.targetWindow.pid
                && FocusMode.state.daemon_generation === root.targetWindow.generation && FocusMode.state.reason === "selected-window-cpu-boost"
            : FocusMode.state.reason === "focused-cpu-boost")
    readonly property string priorityText: {
        const state = FocusMode.state;
        if (!FocusMode.fresh || !FocusMode.enabled || FocusMode.busy) return FocusMode.statusText;
        if (appPriority.pending) return appPriority.pending.action === "follow" ? "Requesting keyboard focus…"
                : "Requesting priority for " + appPriority.pending.window.app + "…";
        if (!root.targetKnown) return "Reading CPU recipient…";
        if (root.targetWindow) {
            switch (root.priority.targetState) {
                case "ended": return "Inactive · selected run ended";
                case "previous-daemon": return "Inactive · selection from an earlier CryoD session";
                case "changed": return "Inactive · window identity changed";
                case "waiting-window": return "Waiting for the app’s window";
                case "unverified": return "Process identity unconfirmed";
                case "waiting-inventory": return "Waiting for a current window list";
            }
        }
        if (state.reason === "selected-window-gone") return "Waiting for CryoD to check the selection…";
        if (FocusMode.active) {
            if (root.targetWindow) {
                if (!root.recipientMatched) return "Waiting for CryoD to switch CPU priority…";
                return "Active for " + root.targetWindow.app;
            }
            if (!root.recipientMatched) return "Waiting for keyboard focus…";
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
    property string directValue: ""
    property string message: ""
    property bool failed: false
    readonly property var windows: priority.windows ?? []
    readonly property var window: windows.find(w => w.key === selection)?.window
    readonly property var rules: snapshot.rules ?? []
    readonly property var rule: rules.find(r => r.id === ruleId)
    readonly property var devices: snapshot.devices ?? []
    readonly property var device: devices.find(d => d.id === deviceId)
    readonly property bool isCpu: device?.kind === "cpu" || device?.kind === "boost"
    readonly property bool sharedCpu: isCpu && CpuHardwareDraft.view.available !== false
    readonly property var cpuKnob: CpuHardwareDraft.view.devices?.[deviceId]
    readonly property string requestedValue: sharedCpu
            ? (CpuHardwareDraft.view.changes ?? []).find(row => row.key === cpuKnob?.key)?.value ?? "" : directValue
    readonly property var graphics: snapshot.graphics
    readonly property bool graphicsRequested: graphics?.requested ?? FocusMode.hardwareEnabled
    readonly property string graphicsStatus: {
        if (!graphics) return "Ownership unconfirmed";
        if (graphics.latencyOwner === "external") return "Another service owns the latency request";
        if (graphics.verified) return "Applied at last refresh";
        if (graphics.leased) return "Boost lease present · effects unconfirmed";
        return graphics.requested ? "Saved · no active boost" : "Off";
    }
    readonly property bool hardwareShown: visible && (Window.window?.visible ?? false) && FocusMode.enabled && section.currentIndex === 2
    readonly property string currentSetting: governor.path && governor.observed ? governor.observed : (device?.current ?? "")
    readonly property var selector: inspection.identity?.application_selector
    readonly property bool supported: FocusMode.state.window_target_version === 1
    readonly property bool editable: !FocusMode.busy && !worker.running
    readonly property bool usable: FocusMode.fresh && FocusMode.enabled && !FocusMode.busy && !worker.running
    property string script: Quickshell.shellPath("scripts/performance-panel.py")
    function submit(action, fields = {}) {
        const request = Object.assign({action:action}, fields);
        if (["pin", "pin-app", "follow"].includes(action)) appPriority.change(request);
        else if (worker.submit(request)) { message = ""; failed = false; }
    }
    function matchesTarget(w, target) {
        if (!w || !target || w.pid !== target.pid || w.app !== target.app ||
            String(w.birth) !== String(target.birth) || w.generation !== target.generation) return false;
        if (target.instance) return w.instance === target.instance;
        return w.slot === target.slot && String(w.first) === String(target.first) && String(w.epoch) === String(target.epoch);
    }
    function acceptPriority(data) {
        priority = data;
        const selected = data.target ? (data.windows ?? []).find(row => matchesTarget(row.window, data.target))
                : (data.windows ?? []).find(row => row.focused);
        if (data.target || supported || !window) {
            const next = selected?.key ?? "";
            if (selection !== next) { selection = next; inspection = {}; if (detailsOpen) inspectSelection(); }
        }
    }
    function refresh() {
        if (FocusMode.enabled || FocusMode.needsRestore || reviewingRules) worker.submit({action:"snapshot"});
    }
    function selectDraftDevice() {
        const changes = CpuHardwareDraft.view.changes ?? [];
        if (deviceId || changes.length !== 1) return;
        const row = devices.find(d => CpuHardwareDraft.view.devices?.[d.id]?.key === changes[0].key);
        if (row) deviceId = row.id;
    }
    function inspectSelection() {
        inspection = {};
        if (window && detailsOpen) submit("inspect", {window:window});
    }
    function choose(row) {
        if (!row) return;
        if (supported && row.window.slot && !matchesTarget(row.window, priority.target)) {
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
            if (value !== (observed || root.device?.current)) {
                if (root.sharedCpu) CpuHardwareDraft.refresh();
                else root.directValue = "";
            }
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
        target: CpuHardwareDraft
        function onViewChanged() { if (root.hardwareShown) root.selectDraftDevice(); }
        function onHardwareChanged() { if (root.hardwareShown) root.refresh(); }
    }
    AppPriorityReader {
        id: appPriority
        watching: root.priorityShown
        script: root.script
        onObserved: (data, request) => {
            root.acceptPriority(data);
            if (request && data.targetState !== "unavailable" &&
                (request.action === "follow" ? data.target !== null : !root.matchesTarget(request.window, data.target)))
                appPriority.message = "The current selection differs from the submitted request.";
        }
    }
    Connections {
        target: FocusMode
        function onBusyChanged() {
            if (!FocusMode.busy && FocusMode.enabled) root.refresh();
        }
        function onEnabledChanged() {
            if (FocusMode.enabled) root.refresh();
            else { root.snapshot = {}; root.priority = {}; appPriority.message = "";
                root.inspection = {}; root.selection = ""; root.installedSelection = null; }
        }
    }
    PanelCommand {
        id: worker
        script: root.script
        onFinished: (req, data) => {
            if (error) { root.message = error; root.failed = true; return; }
            if (!FocusMode.enabled && !FocusMode.needsRestore && !root.reviewingRules) return;
            if (req.action === "snapshot") {
                const old = root.device;
                root.snapshot = data;
                if (!root.device || old?.current !== root.device.current || old?.dpm !== root.device.dpm) root.directValue = "";
                if (root.hardwareShown) root.selectDraftDevice();
                if (root.installedSelection) root.editRule(root.matchingRule(root.installedSelection.selector));
                else if (root.ruleId && !root.rule) root.editRule(null);
                if (!root.priorityShown) root.acceptPriority(data);
                else {
                    appPriority.refresh();
                    if (root.detailsOpen && root.window) Qt.callLater(root.inspectSelection);
                }
            } else if (req.action === "inspect-installed") {
                root.installedSelection = {selector:data.selector, manifest:req.manifest};
                root.editRule(root.matchingRule(data.selector));
            } else if (req.action === "inspect") {
                if (root.matchesTarget(root.window, req.window)) root.inspection = data;
                else if (root.priorityShown && root.detailsOpen && root.window) Qt.callLater(root.inspectSelection);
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
            text: root.priority.targetState === "unavailable" ? "Selection unavailable" : !root.targetKnown ? "Reading selection…" : root.targetWindow
                ? (root.targetWindow.instance ? "Selected app · " : "Selected window · ") + root.targetWindow.app : "Following keyboard focus"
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
            text: root.selectionHint
        }
        PolicyPicker {
            id: windowPicker; alphabetical: true
            title: root.appPins ? "Choose an app for CPU priority" : root.supported ? "Choose a window for CPU priority" : "Inspect a running app"
            objectName: "performanceWindow"
            model: root.windows
            textRole: "label"
            currentIndex: root.windows.findIndex(w => w.key === (root.supported ? root.pinnedRow?.key : root.selection))
            displayText: !root.supported ? "Inspect a running app…" : root.appPins
                ? (root.targetWindow ? "Change selected app…" : "Choose a running app…")
                : (root.targetWindow ? "Change selected window…" : "Choose a running window…")
            enabled: FocusMode.fresh && !FocusMode.busy && !appPriority.pending && count > 0
            onActivated: i => root.choose(root.windows[i])
            onChoiceUnavailable: { appPriority.message = "That entry changed. Choose a current running app."; appPriority.refresh(); }
        }
        Info {
            visible: !root.supported || (!root.windows.length && !worker.running)
            color: Appearance.m3colors.m3onSurfaceVariant
            text: !root.supported ? "This CryoD version supports keyboard focus only."
                : root.priority.windowState === "current" ? "CryoD reports no running windows. Start the app to select it."
                : root.priority.windowState === "disabled" ? "Window reporting is off in the CryoD session settings."
                : "Waiting for a current window list from CryoD."
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            SettingsButton {
                text: "Follow keyboard focus"
                visible: !!root.targetWindow
                enabled: FocusMode.fresh && !FocusMode.busy && !appPriority.pending
                onClicked: root.submit("follow")
            }
            SettingsButton { text: "Refresh"; onClicked: { appPriority.refresh(); root.refresh(); } }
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
            objectName: "graphicsOverview"
            label: "System GPU / latency boost"
            value: root.snapshot.graphics === undefined && worker.running ? "Reading…" : root.graphicsStatus
        }
        Info {
            visible: !!appPriority.message || (root.priority.errors?.length ?? 0) > 0
            text: [appPriority.message, ...(root.priority.errors ?? [])].filter(Boolean).join("\n")
            color: Appearance.m3colors.m3error
        }
        Info {
            visible: root.detailsOpen && FocusMode.state.leased === true
            text: FocusMode.state.scope ?? ""
            color: Appearance.m3colors.m3onSurfaceVariant
        }
        Reading {
            objectName: "performanceKernel"
            visible: root.recipientMatched || (root.detailsOpen && FocusMode.state.leased === true)
            label: "Kernel CPU weight / utilization floor"
            value: root.kernelMatched ? root.priority.cpu.weight + " / " + root.priority.cpu.clamp : "Readback unavailable"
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
            value: root.graphicsStatus
            accent: root.graphics?.verified ? Appearance.m3colors.m3primary : Appearance.m3colors.m3onSurface
        }
        Reading { visible: !!root.graphics; label: "Saved boost choice"; value: root.graphicsRequested ? "On" : "Off" }
        Reading { visible: !!root.graphics; label: "GPU clock mode"; value: root.graphics?.gpuMode ?? "" }
        Reading { visible: !!root.graphics; label: "DMA latency service"; value: [root.graphics?.latencyActive, root.graphics?.latencyOwner].filter(Boolean).join(" · ") }
        SettingsButton {
            text: root.graphicsRequested ? "Disable hardware boost" : "Enable hardware boost"
            enabled: root.usable && (root.graphicsRequested || !Object.keys(root.snapshot.leases ?? {}).some(k => k.startsWith("gpu:")))
            onClicked: FocusMode.setHardwareEnabled(!root.graphicsRequested)
        }

        PolicyPicker {
            objectName: "performanceDevice"
            title: "CPU policies and GPUs"; alphabetical: true
            model: root.devices; textRole: "label"
            currentIndex: root.devices.findIndex(d => d.id === root.deviceId)
            displayText: currentIndex < 0 ? "Select a CPU policy or GPU" : currentText
            enabled: root.usable
            onActivated: i => { root.deviceId = root.devices[i].id; root.directValue = ""; }
        }
        Reading {
            visible: !!root.device
            label: root.device?.kind === "cpu" ? "Kernel governor" : root.device?.kind === "gpu" ? "GPU profile" : "Kernel CPU boost"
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
            id: valuePicker; title: root.sharedCpu ? "Stage CPU setting" : "Hardware setting"
            objectName: "hardwareValue"
            model: (root.sharedCpu ? root.cpuKnob?.choices ?? [] : root.device?.choices ?? []).map(v =>
                ({key: root.deviceId + "/" + v, value:v, label:root.device?.names?.[v] ?? v}))
            textRole: "label"
            currentIndex: model.findIndex(row => row.value === root.requestedValue)
            displayText: currentIndex < 0 ? (root.sharedCpu ? "Choose a CPU setting to stage" : "Choose a hardware setting") : currentText
            enabled: root.editable && count > 0 && (!root.sharedCpu || (CpuHardwareDraft.verified && !CpuHardwareDraft.writing
                && !CpuHardwareDraft.view.stageIssue && !root.cpuKnob?.leased && root.currentSetting !== "userspace"))
            onActivated: i => {
                if (root.sharedCpu) CpuHardwareDraft.change("stage", {key:root.cpuKnob.key, value:model[i].value});
                else root.directValue = model[i].value;
            }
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
            visible: root.isCpu && root.snapshot.hardwarePanel === true && CpuHardwareDraft.view.available === false
            text: "This installation applies CPU changes directly. Shared drafts are available with the updated CryoManager desktop editor."
        }
        Info {
            visible: root.device?.kind === "gpu" && root.snapshot.hardwarePanel
            text: FocusMode.hardwareLeased ? "Turn off the high-clock boost before changing the GPU profile."
                : "Applying a GPU profile selects manual clock mode."
        }
        Loader {
            Layout.fillWidth: true
            active: root.hardwareShown
            visible: active && CpuHardwareDraft.view.available !== false
            sourceComponent: CpuHardwareReview {}
        }
        RowLayout {
            SettingsButton {
                text: "Apply to hardware"
                visible: !root.sharedCpu
                enabled: root.usable && root.snapshot.hardwarePanel === true && !!root.device && valuePicker.currentIndex >= 0
                    && (root.currentSetting !== root.requestedValue || (root.device.kind === "gpu" && root.device.dpm !== "manual"))
                    && !root.snapshot.leases?.[root.deviceId] && !(root.device.kind === "gpu" && FocusMode.hardwareLeased)
                onClicked: root.submit("hardware", {id:root.deviceId,before:root.currentSetting,dpm:root.device.dpm,
                    value:root.requestedValue})
            }
            SettingsButton {
                text: root.sharedCpu ? "Restore this CPU control" : "Restore previous"
                visible: !root.sharedCpu || !!root.snapshot.leases?.[root.deviceId]
                enabled: root.usable && !!root.snapshot.leases?.[root.deviceId]
                onClicked: root.submit("restore", {id:root.deviceId})
            }
            SettingsButton { text: "Refresh"; enabled: !worker.running; onClicked: { root.refresh(); CpuHardwareDraft.retryRead(); } }
        }
    }
    Info {
        readonly property var relevantErrors: section.currentIndex === 0 && FocusMode.enabled
            ? (root.snapshot.errors ?? []).filter(e => e.startsWith("GPU and latency readback:")) : (root.snapshot.errors ?? [])
        color: root.failed || FocusMode.error || relevantErrors.length ? Appearance.m3colors.m3error : Appearance.m3colors.m3primary
        text: [FocusMode.error, root.message, ...relevantErrors].filter(Boolean).join("\n")
        visible: text.length > 0
    }
}
