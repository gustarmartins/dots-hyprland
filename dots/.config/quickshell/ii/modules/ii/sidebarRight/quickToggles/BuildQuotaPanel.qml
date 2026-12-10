import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.settings

ColumnLayout {
    id: root
    spacing: 8
    property var detail: ({})
    property string jobId: ""
    property string recordId: ""
    property var lookedUp: null
    property string response: ""
    property var jobReport: null
    property bool watching: false
    readonly property bool shown: visible && (Window.window?.visible ?? false)
    readonly property bool ready: BuildQuota.known && !worker.running
    readonly property var jobs: detail.jobs ?? []
    readonly property var job: jobs.find(j => j.id === jobId)
    readonly property var displayedJob: jobReport ? jobReport.jobs[resultPicker.currentIndex]
        : (section === "jobs" && !response && !BuildQuota.error ? job?.display : null)
    readonly property var record: jobs.find(j => j.id === recordId) ?? (lookedUp?.id === recordId ? lookedUp : null)
    readonly property bool allJobs: jobId === "all"
    readonly property string section: ["policy","games","jobs","queue","submit","follow"][page.currentIndex] ?? "policy"
    readonly property var activePolicy: BuildQuota.state.policy ?? {}
    function watch() {
        if (shown === watching) return;
        watching = shown;
        BuildQuota.watchers += watching ? 1 : -1;
        if (watching) refresh();
    }
    onShownChanged: watch()
    Component.onCompleted: watch()
    Component.onDestruction: if (watching) BuildQuota.watchers--
    function refresh() {
        BuildQuota.refresh();
        if (["games","jobs","queue","follow"].includes(section))
            worker.submit({action:"details",section:section === "follow" ? "queue" : section,sort:sort.sortKey});
    }
    function send(action, fields = {}) {
        if (worker.submit(Object.assign({action:action, sort:sort.sortKey}, fields))) {
            response = "";
            jobReport = null;
        }
    }
    function launch(preview) {
        const queued = workflow.currentIndex === 1;
        send(queued ? "enqueue" : "run", {preview:preview, command:commandLine.text, name:jobName.text,
            cpus:logical.text, cwd:cwd.text, key:key.text, outputs:outputs.text, lock:lock.text,
            guard:guard.text, owner:owner.text, environment:environment.text, minimum:minimum.text, quiet:quiet.checked});
    }
    PanelCommand {
        id: worker
        script: BuildQuota.script
        onFinished: (req, data) => {
            if (error) { root.jobReport = null; root.response = error; if (req.action === "details") root.detail = {}; return; }
            if (req.action === "details") {
                root.detail = data;
            } else if (data.report) {
                root.jobReport = data.report;
                root.detail = data.detail ?? {};
                resultPicker.chosenIndex = 0;
                BuildQuota.refresh();
            } else {
                root.response = data.message ?? "";
                if (["result","cancel"].includes(req.action) && data.id === root.recordId) root.lookedUp = data;
                if (!req.preview && !["run","result","follow-result","verify"].includes(req.action)) root.refresh();
            }
        }
    }
    component Info: StyledText { Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText }
    component Field: MaterialTextField { Layout.fillWidth: true; Accessible.name: placeholderText }
    component Action: SettingsButton { enabled: root.ready }
    RowLayout {
        Layout.fillWidth: true
        Info { text: "Build Quota"; font.pixelSize: 18 }
        Info { text: BuildQuota.statusText; horizontalAlignment: Text.AlignRight }
        SettingsButton { text: "Refresh"; enabled: !worker.running; onClicked: root.refresh() }
    }
    PolicyPicker {
        id: page; title: "Build controls"
        objectName: "quotaPage"
        model: ["Protection policy","Protected apps","Running builds","Build queue","Run or queue a command","Follow a build"]
        enabled: !worker.running
        Accessible.name: "Build Quota controls"
        onActivated: { root.detail = {}; root.response = ""; root.jobReport = null; root.refresh(); }
    }
    ColumnLayout {
        visible: root.section === "policy"
        Layout.fillWidth: true
        Info { text: (BuildQuota.state.foreground_build_policy?.reason ?? "Policy status unavailable").replace(/-/g," ")
            + " · discovery guard " + (BuildQuota.state.guard || "unconfirmed") }
        Info { text: "Adaptive protection pauses builds while a protected game is visible and busy on any monitor." }
        RowLayout {
            Action {
                text: "Enable adaptive"
                enabled: root.ready && (!BuildQuota.enabled || BuildQuota.state.strategy !== "adaptive")
                onClicked: root.send("on")
            }
            Action {
                text: "Turn protection off"
                enabled: root.ready && BuildQuota.enabled
                onClicked: root.send("off")
            }
        }
        Info { text: "Turning off releases automatic pauses and CPU limits. Manual pauses keep their timers." }
        ColumnLayout {
            visible: BuildQuota.enabled; Layout.fillWidth: true
            Info { text: "Fixed reservation · physical cores kept free of builds, including their SMT siblings" }
            RowLayout {
                StyledSpinBox {
                    id: cores
                    from: 1; to: Math.max(1,(root.activePolicy.physical_cores ?? 1)-1)
                    value: root.activePolicy.reserve_cores ?? 1
                    Accessible.name: "Physical cores to reserve"
                }
                Action { text: "Apply fixed reservation"; onClicked: root.send("fixed", {cores:cores.value}) }
            }
            Info { text: "Kernel CPU mask " + (BuildQuota.state.kernel?.["cpuset.cpus.effective"] ?? "unknown")
                + " · quota " + (BuildQuota.state.kernel?.["cpu.max"] ?? "unknown")
                + " · weight " + (BuildQuota.state.kernel?.["cpu.weight"] ?? "unknown") }
            RowLayout {
                Action { text: "Verify kernel state"; onClicked: root.send("verify") }
                Action { text: "Sync current policy"; onClicked: root.send("sync") }
            }
        }
    }
    ColumnLayout {
        visible: root.section === "games"; Layout.fillWidth: true
        Info { text: "Protected app IDs · " + (root.activePolicy.focus_apps ?? []).join(", ") }
        PolicyPicker {
            id: gamePicker; alphabetical: true; title: "Protected and visible apps"
            model: Array.from(new Set([...(root.detail.protected_games ?? root.activePolicy.focus_apps ?? []),
                                        ...(root.detail.visible ?? []).map(w => w.app_id)]))
            currentIndex: -1; displayText: "Pick a protected or visible app"
            onActivated: i => game.text = model[i]
        }
        Field { id: game; placeholderText: "Exact compositor app ID" }
        RowLayout {
            Action { text: "Protect app"; enabled: root.ready && game.text.trim().length > 0; onClicked: root.send("add",{app:game.text}) }
            Action { text: "Remove protection"; enabled: root.ready && (root.activePolicy.focus_apps ?? []).includes(game.text); onClicked: root.send("remove",{app:game.text}) }
        }
    }
    ColumnLayout {
        visible: root.section === "jobs"; Layout.fillWidth: true
        Info { text: "Sort builds by" }
        PolicyPicker {
            id: sort
            objectName: "quotaSort"
            title: "Sort builds by"
            textRole: "label"
            model: [{key:"cpu", label:"Most CPU time"}, {key:"ram", label:"Most RAM in use"},
                    {key:"swap", label:"Most swap in use"}, {key:"io", label:"Most disk I/O"},
                    {key:"age", label:"Longest running"}]
            readonly property string sortKey: model[currentIndex]?.key ?? "cpu"
            enabled: !worker.running
            onActivated: { root.jobReport = null; root.refresh(); }
        }
        PolicyPicker {
            id: jobPicker; title: "Running builds"
            objectName: "quotaJobPicker"
            model: [{id:"all", label:"All builds · shared defaults"}].concat(root.jobs.map(j => ({id:j.id,label:j.name+" · PID "+j.pid})))
            textRole: "label"
            currentIndex: model.findIndex(j => j.id === root.jobId)
            displayText: currentIndex < 0 ? "Select a job or all builds" : currentText
            onActivated: i => { root.jobId = model[i].id; root.jobReport = null; root.response = ""; }
        }
        Info {
            visible: !root.job
            text: {
                if (!root.allJobs) return root.jobs.length ? "Select a running build to see its usage." : "No active builds found.";
                const limit = root.detail.default_cpu;
                return limit == null ? "Running and new builds follow the active CPU policy."
                    : "Running and new builds can use up to " + limit + (limit === 1 ? " logical CPU." : " logical CPUs.");
            }
        }
        RowLayout {
            StyledSpinBox { id: cpus; from:1; to:1024; value:1; Accessible.name: "Logical CPUs for builds" }
            Action { text:"Limit logical CPUs"; enabled:root.ready && (!!root.job || root.allJobs); onClicked:root.send("limit",{target:root.jobId,cpus:cpus.value}) }
        }
        RowLayout {
            Action { text:"Inherit CPU policy"; enabled:root.ready && (!!root.job || root.allJobs); onClicked:root.send("inherit",{target:root.jobId}) }
            Action { objectName:"quotaBoost"; text:"Boost selected job"; enabled:root.ready && !!root.job; onClicked:root.send("boost",{target:root.jobId}) }
        }
        CheckBox { id: untilResume; text:"Pause until manual resume" }
        Field { id: duration; visible:!untilResume.checked; placeholderText: "Pause duration, e.g. 30m or 1h30m" }
        CheckBox { id: future; visible:root.allJobs; text:"Include future builds in this pause" }
        RowLayout {
            Action { text:untilResume.checked ? "Pause until resumed" : "Pause for duration"; enabled:root.ready && (untilResume.checked || duration.text.trim().length > 0) && (!!root.job || root.allJobs)
                onClicked:root.send("pause",{target:root.jobId,duration:duration.text,untilResume:untilResume.checked,future:root.allJobs && future.checked}) }
            Action { text:"Resume owned pauses"; enabled:root.ready && (!!root.job || root.allJobs); onClicked:root.send("resume",{target:root.jobId}) }
        }
    }
    ColumnLayout {
        visible: root.section === "queue" || root.section === "follow"; Layout.fillWidth: true
        Info { text: "Queue dispatch " + (typeof root.detail.enabled !== "boolean" ? "unknown" : root.detail.enabled ? "on" : "off")
            + " · showing " + root.jobs.length + " of " + (root.detail.total ?? "…") }
        Action {
            visible:root.section === "queue"; enabled:root.ready && typeof root.detail.enabled === "boolean"
            text: root.detail.enabled ? "Hold pending queue" : "Enable queue dispatch"
            onClicked: root.send(root.detail.enabled ? "dispatch-off" : "dispatch-on")
        }
        PolicyPicker {
            id: recordPicker; title: "Build queue"
            objectName: "quotaQueuePicker"
            model: root.jobs.map(j => ({id:j.id,label:j.name+" · "+j.phase+" · "+j.id.slice(0,8)}))
            textRole:"label"; currentIndex: model.findIndex(j => j.id === root.recordId)
            displayText: currentIndex < 0 ? "Select a queued or finished job" : currentText
            onActivated: i => { root.recordId = model[i].id; if (root.section === "follow") thread.text = root.record?.owner ?? ""; }
        }
        Field {
            visible: root.section === "queue"
            placeholderText: "Full job ID for lookup"
            text: root.recordId
            onTextEdited: { root.recordId = text.trim(); root.lookedUp = null; }
        }
        RowLayout {
            visible: root.section === "queue"
            Action { text:"Show result"; enabled:root.ready && /^[0-9a-f]{32}$/.test(root.recordId); onClicked:root.send("result",{id:root.recordId}) }
            Action { objectName:"quotaCancel"; text:"Cancel pending job"; enabled:root.ready && root.record?.phase === "queued" && root.record.execution_started === false
                onClicked:root.send("cancel",{id:root.recordId}) }
        }
    }
    ColumnLayout {
        visible: root.section === "submit"; Layout.fillWidth: true
        PolicyPicker { id: workflow; title: "Build workflow"; model:["Run in a terminal","Submit to the durable queue"] }
        Info { text: workflow.currentIndex === 0 ? "Generate a command for the project terminal. The terminal owns its directory, input, output and exit status. Existing wrappers can use build-quota wait at admission."
            : "Dispatch runs one queued job at a time. A stable key lets you recover the same submission. Keep the build’s own output lock." }
        Field { id: jobName; placeholderText:"Build name" }
        Field { id: commandLine; placeholderText:"Executable and arguments · quote paths with spaces" }
        Field { id: logical; visible:workflow.currentIndex === 0; placeholderText:"Optional logical CPU count, or all" }
        ColumnLayout {
            Layout.fillWidth:true; visible:workflow.currentIndex === 1
            Field { id:cwd; placeholderText:"Absolute working directory" }
            Field { id:key; placeholderText:"Stable submission key" }
            CheckBox { id:more; text:"Queue options" }
            ColumnLayout {
                visible:more.checked; Layout.fillWidth:true
                Field { id:owner; placeholderText:"Owner or session ID" }
                Field { id:guard; placeholderText:"Guard file to check before dispatch" }
                Field { id:lock; placeholderText:"Output lock to probe before dispatch" }
                Field { id:minimum; placeholderText:"Minimum available memory for admission (MiB)" }
                TextArea { id:outputs; Layout.fillWidth:true; placeholderText:"Expected output paths, one per line" }
                TextArea { id:environment; Layout.fillWidth:true; placeholderText:"Build environment, one NAME=VALUE per line" }
                CheckBox { id:quiet; text:"Skip completion notification" }
            }
        }
        RowLayout {
            Action { text:"Show command"; enabled:root.ready && commandLine.text.trim().length > 0; onClicked:root.launch(true) }
            Action { visible:workflow.currentIndex === 1; text:"Submit build"; enabled:root.ready && commandLine.text.trim().length > 0
                && jobName.text.trim().length > 0 && key.text.trim().length > 0 && cwd.text.startsWith("/"); onClicked:root.launch(false) }
        }
    }
    ColumnLayout {
        visible:root.section === "follow"; Layout.fillWidth:true
        Info { text:"Continue a Codex thread when a build finishes. A queue job requires its original owning thread. A systemd unit must have a verifiable invocation." }
        PolicyPicker { id:followSource; model:["Selected queue job","User service or scope","System service or scope"] }
        Field { id:unit; visible:followSource.currentIndex > 0; placeholderText:"Exact running systemd unit" }
        Field { id:thread; placeholderText:"Owning Codex thread UUID" }
        Field { id:reason; placeholderText:"Work to continue after completion" }
        Action { text:"Register continuation"; enabled:root.ready && !!thread.text.trim() && !!reason.text.trim()
            && (followSource.currentIndex ? !!unit.text.trim() : !!root.record)
            onClicked:root.send("follow",{id:root.recordId,unit:followSource.currentIndex ? unit.text : "",
                manager:followSource.currentIndex === 2 ? "system":"user",thread:thread.text,reason:reason.text}) }
        Field { id:followId; placeholderText:"Continuation ID for lookup or cancellation" }
        PolicyPicker {
            title: "Pending continuations"; model:root.detail.continuations ?? []; textRole:"id"; currentIndex:-1; displayText:"Pending continuations"
            onActivated:i => followId.text = model[i].id
        }
        RowLayout {
            Action { text:"Follow result"; enabled:root.ready && !!followId.text.trim(); onClicked:root.send("follow-result",{id:followId.text}) }
            Action { text:"Cancel continuation"; enabled:root.ready && !!followId.text.trim(); onClicked:root.send("follow-cancel",{id:followId.text}) }
        }
    }
    PolicyPicker {
        id: resultPicker
        title: "Build usage results"
        model: root.jobReport?.jobs ?? []
        textRole: "label"
        visible: count > 1
    }
    StyledTextArea {
        objectName: "quotaResult"
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        readOnly: true
        selectByMouse: true
        wrapMode: TextEdit.Wrap
        visible: !!root.jobReport || !!root.displayedJob || !!root.response || !!BuildQuota.error
        textFormat: TextEdit.RichText
        padding: 12
        color: Appearance.m3colors.m3onSurface
        background: Rectangle {
            radius: Appearance.rounding.small
            color: Appearance.m3colors.m3surfaceContainer
            border.color: Appearance.m3colors.m3outlineVariant
        }
        text: {
            const report = root.jobReport;
            const job = root.displayedJob;
            const escape = StringUtils.escapeHtml;
            if (!report && !job) {
                const message = root.response || BuildQuota.error;
                return message ? '<p style="margin:0;white-space:pre-wrap">' + escape(message) + '</p>' : "";
            }
            const accent = Appearance.m3colors.m3primary;
            const muted = Appearance.m3colors.m3onSurfaceVariant;
            let html = "";
            if (report)
                html = '<p style="margin:0;color:' + accent + '"><b>' + escape(report.title)
                     + '</b></p><p style="margin:4px 0">' + escape(report.summary) + '</p>';
            if (report?.note)
                html += '<p style="margin:8px 0 0;color:' + muted + '">' + escape(report.note) + '</p>';
            if (job) {
                html += '<p style="margin:10px 0 2px"><b>' + escape(job.label) + '</b></p>';
                if (job.project) html += '<p style="margin:0;color:' + muted + '">' + escape(job.project) + '</p>';
                html += '<table cellspacing="0" cellpadding="2">';
                for (const [label, value] of job.facts)
                    html += '<tr><td style="padding-right:16px;color:' + muted + '">' + escape(label)
                         + '</td><td><b>' + escape(value) + '</b></td></tr>';
                html += '</table>';
                if (job.note) html += '<p style="color:' + muted + '">' + escape(job.note) + '</p>';
            }
            return html;
        }
    }
}
