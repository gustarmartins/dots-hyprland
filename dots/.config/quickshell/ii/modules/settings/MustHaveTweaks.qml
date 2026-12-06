import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets

// Loaded on demand by the settings catalog.
ColumnLayout {
    id: root
    objectName: "mustHaveTweaks"
    spacing: 14

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string userName: Quickshell.env("USER")
    readonly property string scannerBin: homeDir + "/.local/bin/tweaksctl"
    readonly property string applyBin: "/usr/local/libexec/dots-hyprland/tweaksctl-apply"

    readonly property bool isLight: Appearance.m3colors.darkmode === false
    readonly property color cardBg: isLight ? Appearance.m3colors.m3surfaceContainerLow : Appearance.m3colors.m3surfaceContainer
    readonly property color raisedBg: isLight ? Appearance.m3colors.m3surfaceContainerLowest : Appearance.m3colors.m3surfaceContainerHigh

    property var report: null
    property string selectedCategory: "all"
    property bool missingOnly: false
    property bool busy: false
    property string busyLabel: ""
    property string notice: ""
    property bool noticeIsError: false
    property var expandedIds: ({})
    property bool pendingRelogin: false
    property bool pendingReboot: false

    readonly property var allTweaks: report && report.tweaks ? report.tweaks : []
    readonly property var categories: report && report.categories ? report.categories : [
        { id: "all", label: "All" },
        { id: "audio", label: "Audio & osu!" },
        { id: "gaming", label: "Gaming" },
        { id: "kernel", label: "Kernel" },
        { id: "network", label: "Network" },
        { id: "maintenance", label: "Maintenance" }
    ]
    readonly property var filteredTweaks: {
        const list = allTweaks;
        const cat = selectedCategory;
        const onlyMiss = missingOnly;
        return list.filter(t => {
            if (cat !== "all" && t.category !== cat) return false;
            if (onlyMiss && (t.status === "applied" || t.status === "info")) return false;
            return true;
        });
    }
    readonly property int appliedCount: report && report.summary ? report.summary.applied : 0
    readonly property int totalCount: report && report.summary ? report.summary.total : 0

    function statusBg(st) {
        if (st === "applied") return Appearance.m3colors.m3primaryContainer;
        if (st === "missing") return Appearance.m3colors.m3surfaceContainerHighest;
        if (st === "partial") return Appearance.m3colors.m3tertiaryContainer ?? Appearance.m3colors.m3secondaryContainer;
        return Appearance.m3colors.m3surfaceContainerHighest;
    }

    function statusFg(st) {
        if (st === "applied") return Appearance.m3colors.m3onPrimaryContainer ?? Appearance.m3colors.m3primary;
        if (st === "missing") return Appearance.m3colors.m3onSurfaceVariant;
        if (st === "partial") return Appearance.m3colors.m3onTertiaryContainer ?? Appearance.m3colors.m3onSecondaryContainer ?? Appearance.m3colors.m3onSurface;
        return Appearance.m3colors.m3onSurfaceVariant;
    }

    function statusText(st) {
        if (st === "applied") return "Detected";
        if (st === "partial") return "Partial";
        if (st === "missing") return "Different";
        return "Info";
    }

    function isExpanded(id) {
        return !!expandedIds[id];
    }

    function toggleExpanded(id) {
        const next = Object.assign({}, expandedIds);
        next[id] = !next[id];
        expandedIds = next;
    }

    function scan() {
        if (scanProc.running) return;
        scanProc.running = true;
    }

    function runUserAction(action, ids) {
        if (busy || !ids.length) return;
        busy = true;
        busyLabel = (action === "apply-user" ? "Applying " : "Reverting ") + ids.length + " user tweak(s)…";
        notice = "";
        noticeIsError = false;
        userProc.command = ["python3", scannerBin, action].concat(ids);
        userProc.running = true;
    }

    function runSystemAction(flag, ids) {
        if (busy || !ids.length) return;
        busy = true;
        busyLabel = (flag === "--apply" ? "Authorizing & applying " : "Authorizing & reverting ") + ids.length + " system tweak(s)…";
        notice = "";
        noticeIsError = false;
        const targetUser = (report && report.system && report.system.user) ? report.system.user : userName;
        sysProc.command = ["/usr/bin/pkexec", applyBin, "--user", targetUser, flag].concat(ids);
        sysProc.running = true;
    }

    function applySingle(tweak) {
        if (tweak.scope === "user") runUserAction("apply-user", [tweak.id]);
        else runSystemAction("--apply", [tweak.id]);
    }

    function revertSingle(tweak) {
        if (tweak.scope === "user") runUserAction("revert-user", [tweak.id]);
        else runSystemAction("--revert", [tweak.id]);
    }

    Component.onCompleted: scan()

    Process {
        id: scanProc
        command: ["python3", root.scannerBin, "scan"]
        stdout: StdioCollector { id: scanOut }
        stderr: StdioCollector { id: scanErr }
        onExited: (code, status) => {
            if (code !== 0) {
                root.notice = "Failed to scan tweaks: " + (scanErr.text.trim() || ("exit " + code));
                root.noticeIsError = true;
                return;
            }
            try {
                root.report = JSON.parse(scanOut.text);
            } catch (e) {
                root.notice = "Invalid JSON from tweaksctl scan.";
                root.noticeIsError = true;
            }
        }
    }

    Process {
        id: userProc
        stdout: StdioCollector { id: userOut }
        stderr: StdioCollector { id: userErr }
        onExited: (code, status) => {
            root.busy = false;
            root.busyLabel = "";
            let result = null;
            try { result = JSON.parse(userOut.text); } catch (_) {}
            if (code !== 0 || !result?.ok) {
                const details = Object.values(result?.results || {}).filter(item => !item.ok)
                    .map(item => item.error).join(" · ");
                root.notice = "Audio action failed · " + (result?.error || details || userErr.text.trim() || "No result from helper");
                root.noticeIsError = true;
                root.scan();
                return;
            }
            root.notice = "Audio configuration updated.";
            root.noticeIsError = false;
            root.scan();
        }
    }

    Process {
        id: sysProc
        stdout: StdioCollector { id: sysOut }
        stderr: StdioCollector { id: sysErr }
        onExited: (code, status) => {
            root.busy = false;
            root.busyLabel = "";
            if (code === 126 || code === 127) {
                root.notice = "Authorization was cancelled or the system helper could not start.";
                root.noticeIsError = false;
                root.scan();
                return;
            }
            let parsed = null;
            try { parsed = JSON.parse(sysOut.text); } catch (_) {}
            if (code !== 0 || !parsed || !parsed.ok) {
                let errMsg = parsed?.error || sysErr.text.trim() || (code ? "exit " + code : "No result from helper");
                if (parsed && parsed.results) {
                    const failed = Object.entries(parsed.results)
                        .filter(([_, v]) => !v.ok)
                        .map(([k, v]) => k + ": " + (v.error || "failed"));
                    if (failed.length) errMsg = failed.join(" · ");
                }
                root.notice = "System action failed · " + errMsg;
                root.noticeIsError = true;
            } else {
                if (parsed && parsed.reloginRequired) root.pendingRelogin = true;
                if (parsed && parsed.rebootRequired) root.pendingReboot = true;
                const notes = [];
                if (parsed && parsed.reloginRequired) notes.push("log out & back in for new group/limits");
                if (parsed && parsed.rebootRequired) notes.push("reboot for bootloader cmdline");
                root.notice = "System helper finished"
                    + (notes.length ? " · " + notes.join(", ") : ".");
                root.noticeIsError = false;
            }
            root.scan();
        }
    }

    // ── Header & summary hero ───────────────────────────────────────────
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: heroCol.implicitHeight + 28
        radius: 18
        color: root.cardBg
        border.width: 1
        border.color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.5)

        ColumnLayout {
            id: heroCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Rectangle {
                    implicitWidth: 40
                    implicitHeight: 40
                    radius: 12
                    color: Appearance.m3colors.m3primaryContainer
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "bolt"
                        iconSize: 22
                        color: Appearance.m3colors.m3onPrimaryContainer
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: "Profile checks"
                        font.pixelSize: 19
                        font.weight: Font.DemiBold
                        color: Appearance.m3colors.m3onSurface
                    }
                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: 12
                        color: Appearance.m3colors.m3onSurfaceVariant
                        text: !root.report
                            ? "Inspecting live kernel, PipeWire, udev, limits and systemd timers…"
                            : (root.appliedCount + " of " + root.totalCount + " checks detected · "
                               + (root.report.system?.kernel ?? "") + " · PipeWire " + (root.report.system?.pipewireRt ?? "unknown"))
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                SettingsButton {
                    objectName: "tweaksRefresh"
                    enabled: !root.busy && !scanProc.running
                    text: scanProc.running ? "Scanning…" : "Refresh"
                    onClicked: root.scan()
                }
                Item { Layout.fillWidth: true }
                RowLayout {
                    spacing: 6
                    StyledText {
                        text: "Differences only"
                        font.pixelSize: 12
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                    SettingsSwitch {
                        objectName: "tweaksMissingOnly"
                        checked: root.missingOnly
                        onToggled: root.missingOnly = checked
                    }
                }
            }

            StyledText {
                visible: root.report !== null && root.report.system?.systemActionsAvailable !== true
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: "Install the System tuning helper from the dots setup to enable system-wide actions."
                color: Appearance.m3colors.m3onSurfaceVariant
                font.pixelSize: 12
            }

            // Busy / feedback banner
            Rectangle {
                visible: root.busy || root.notice.length > 0 || root.pendingRelogin || root.pendingReboot
                Layout.fillWidth: true
                implicitHeight: bannerRow.implicitHeight + 16
                radius: 12
                color: root.noticeIsError
                    ? Qt.alpha(Appearance.m3colors.m3error, 0.14)
                    : Appearance.m3colors.m3secondaryContainer
                RowLayout {
                    id: bannerRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                    spacing: 8
                    BusyIndicator {
                        visible: root.busy
                        running: root.busy
                        implicitWidth: 18
                        implicitHeight: 18
                    }
                    MaterialSymbol {
                        visible: !root.busy
                        text: root.noticeIsError ? "error" : "check_circle"
                        iconSize: 18
                        color: root.noticeIsError ? Appearance.m3colors.m3error : Appearance.m3colors.m3onSecondaryContainer
                    }
                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: 12
                        color: root.noticeIsError ? Appearance.m3colors.m3error : Appearance.m3colors.m3onSecondaryContainer
                        text: root.busy ? root.busyLabel
                            : root.notice.length > 0 ? root.notice
                            : (root.pendingReboot ? "Reboot pending to activate kernel cmdline change."
                                : "Log out and back in to activate updated realtime/audio group limits.")
                    }
                }
            }
        }
    }

    // ── Category filter chips ───────────────────────────────────────────
    Flow {
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: root.categories
            delegate: SettingsButton {
                required property var modelData
                readonly property bool active: root.selectedCategory === modelData.id
                prominent: active
                implicitHeight: 34
                text: {
                    if (modelData.id === "all") return modelData.label + " (" + root.allTweaks.length + ")";
                    const cnt = root.allTweaks.filter(t => t.category === modelData.id && (t.status === "missing" || t.status === "partial")).length;
                    return cnt > 0 ? (modelData.label + " · " + cnt) : modelData.label;
                }
                onClicked: root.selectedCategory = modelData.id
            }
        }
    }

    // ── Tweak cards ─────────────────────────────────────────────────────
    Repeater {
        model: root.filteredTweaks
        delegate: Rectangle {
            id: tweakCard
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: cardCol.implicitHeight + 24
            radius: 16
            color: root.cardBg
            border.width: 1
            border.color: modelData.status === "missing"
                ? Qt.alpha(Appearance.m3colors.m3primary, 0.35)
                : Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.45)

            ColumnLayout {
                id: cardCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 8

                // Top row: title + badges + action buttons
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        Flow {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                implicitWidth: stLabel.implicitWidth + 14
                                implicitHeight: 22
                                radius: 11
                                color: root.statusBg(modelData.status)
                                StyledText {
                                    id: stLabel
                                    anchors.centerIn: parent
                                    text: root.statusText(modelData.status)
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: root.statusFg(modelData.status)
                                }
                            }

                            Rectangle {
                                implicitWidth: srcLabel.implicitWidth + 12
                                implicitHeight: 22
                                radius: 11
                                color: root.raisedBg
                                StyledText {
                                    id: srcLabel
                                    anchors.centerIn: parent
                                    text: modelData.source
                                    font.pixelSize: 11
                                    color: Appearance.m3colors.m3onSurfaceVariant
                                }
                            }

                            Rectangle {
                                implicitWidth: scopeLabel.implicitWidth + 12
                                implicitHeight: 22
                                radius: 11
                                color: root.raisedBg
                                StyledText {
                                    id: scopeLabel
                                    anchors.centerIn: parent
                                    text: modelData.scope === "user" ? "User config" : "System-wide"
                                    font.pixelSize: 11
                                    color: Appearance.m3colors.m3onSurfaceVariant
                                }
                            }

                            Rectangle {
                                visible: modelData.reloginRequired || modelData.rebootRequired
                                implicitWidth: reqLabel.implicitWidth + 12
                                implicitHeight: 22
                                radius: 11
                                color: Qt.alpha(Appearance.m3colors.m3tertiary ?? Appearance.m3colors.m3primary, 0.16)
                                StyledText {
                                    id: reqLabel
                                    anchors.centerIn: parent
                                    text: modelData.rebootRequired ? "Reboot after apply" : "Relogin to activate"
                                    font.pixelSize: 11
                                    color: Appearance.m3colors.m3tertiary ?? Appearance.m3colors.m3primary
                                }
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: modelData.title
                            wrapMode: Text.WordWrap
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            color: Appearance.m3colors.m3onSurface
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: modelData.summary
                            wrapMode: Text.WordWrap
                            font.pixelSize: 12
                            color: Appearance.m3colors.m3onSurfaceVariant
                        }
                    }

                    ColumnLayout {
                        spacing: 6
                        Layout.alignment: Qt.AlignTop
                        SettingsButton {
                            visible: modelData.canApply
                            prominent: false
                            implicitHeight: 34
                            enabled: !root.busy && (modelData.scope === "user" || root.report?.system?.systemActionsAvailable === true)
                            text: modelData.status === "applied" ? "Re-apply" : "Apply"
                            onClicked: root.applySingle(modelData)
                        }
                        SettingsButton {
                            visible: modelData.canRevert
                            implicitHeight: 32
                            enabled: !root.busy && (modelData.scope === "user" || root.report?.system?.systemActionsAvailable === true)
                            text: modelData.removeLabel || "Remove configuration"
                            onClicked: root.revertSingle(modelData)
                        }
                    }
                }

                // Current vs Target readout
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: valCol.implicitHeight + 12
                    radius: 10
                    color: root.raisedBg

                    ColumnLayout {
                        id: valCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6; leftMargin: 10; rightMargin: 10 }
                        spacing: 2
                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 11
                            color: Appearance.m3colors.m3onSurface
                            text: "Current  " + modelData.current
                        }
                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 11
                            color: Appearance.m3colors.m3onSurfaceVariant
                            text: "Profile  " + modelData.target
                        }
                    }
                }

                // Expandable "When to use it" note
                RowLayout {
                    Layout.fillWidth: true
                    AbstractButton {
                        implicitHeight: 24
                        implicitWidth: whyRow.implicitWidth + 8
                        onClicked: root.toggleExpanded(modelData.id)
                        contentItem: RowLayout {
                            id: whyRow
                            spacing: 4
                            MaterialSymbol {
                                text: root.isExpanded(modelData.id) ? "expand_less" : "expand_more"
                                iconSize: 16
                                color: Appearance.m3colors.m3primary
                            }
                            StyledText {
                                text: root.isExpanded(modelData.id) ? "Hide details" : "When to use it"
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: Appearance.m3colors.m3primary
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                }

                StyledText {
                    visible: root.isExpanded(modelData.id)
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.pixelSize: 12
                    color: Appearance.m3colors.m3onSurfaceVariant
                    text: modelData.why
                }
            }
        }
    }

    // Empty filtered state
    Rectangle {
        visible: root.report !== null && root.filteredTweaks.length === 0
        Layout.fillWidth: true
        implicitHeight: 72
        radius: 16
        color: root.cardBg
        StyledText {
            anchors.centerIn: parent
            text: root.missingOnly ? "No differences in this category." : "No profiles in this category."
            color: Appearance.m3colors.m3onSurfaceVariant
            font.pixelSize: 13
        }
    }
}
