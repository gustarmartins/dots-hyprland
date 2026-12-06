import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Universal Linux Sleep, Suspend & Hibernation Toolkit for Super+I -> Lock & power.
 * Combines Windows-parity AC/Battery sleep policy with firmware/swap/ZRAM diagnostics,
 * explicit pkexec one-click repairs, safe kernel pm_test/rtcwake verification tests,
 * ACPI wakeup device control, active inhibitor inspection, and Sleep Study history.
 */
ColumnLayout {
    id: root
    objectName: "sleepSettings"
    spacing: 16

    property bool watching: false
    property bool testsExpanded: false
    property bool wakeupsExpanded: false
    property bool confirmRealHibernate: false
    readonly property bool pollingVisible: visible && (Window.window?.visible ?? false)
    readonly property bool isLight: Appearance.m3colors.darkmode === false
    readonly property color cardBg: isLight ? Appearance.m3colors.m3surfaceContainerLow : Appearance.m3colors.m3surfaceContainer
    readonly property color raisedBg: isLight ? Appearance.m3colors.m3surfaceContainerLowest : Appearance.m3colors.m3surfaceContainerHigh

    readonly property var doc: Idle.doctor
    readonly property var docFixes: doc && doc.fixes ? doc.fixes : []
    readonly property var docChecks: doc && doc.checks ? doc.checks : []
    readonly property var docWakeups: doc && doc.wakeups && doc.wakeups.wakeupDevices ? doc.wakeups.wakeupDevices : []
    readonly property var docInhibitors: doc && doc.wakeups && doc.wakeups.inhibitors ? doc.wakeups.inhibitors : []
    readonly property var docEvents: doc && doc.history && doc.history.events ? doc.history.events : []

    function findFix(fixId) {
        if (!fixId) return null;
        for (let i = 0; i < docFixes.length; ++i) {
            if (docFixes[i].id === fixId) return docFixes[i];
        }
        return null;
    }

    function indexForValue(list, value) {
        for (let i = 0; i < list.length; ++i) {
            if (list[i].value === value) return i;
        }
        return 0;
    }

    function verdictColor(verdict) {
        if (verdict === "ready") return Appearance.m3colors.m3primary;
        if (verdict === "broken") return Appearance.m3colors.m3error;
        return Appearance.m3colors.m3tertiary ?? Appearance.m3colors.m3primary;
    }

    function verdictBg(verdict) {
        if (verdict === "ready") return Appearance.m3colors.m3primaryContainer;
        if (verdict === "broken") return Qt.alpha(Appearance.m3colors.m3error, 0.16);
        return Appearance.m3colors.m3secondaryContainer;
    }

    function verdictFg(verdict) {
        if (verdict === "ready") return Appearance.m3colors.m3onPrimaryContainer ?? Appearance.m3colors.m3onSurface;
        if (verdict === "broken") return Appearance.m3colors.m3error;
        return Appearance.m3colors.m3onSecondaryContainer ?? Appearance.m3colors.m3onSurface;
    }

    function severityIcon(sev) {
        if (sev === "pass") return "check_circle";
        if (sev === "fail") return "error";
        if (sev === "warn") return "warning";
        return "info";
    }

    function severityColor(sev) {
        if (sev === "pass") return Appearance.m3colors.m3primary;
        if (sev === "fail") return Appearance.m3colors.m3error;
        if (sev === "warn") return Appearance.m3colors.m3tertiary ?? Appearance.m3colors.m3primary;
        return Appearance.m3colors.m3onSurfaceVariant;
    }

    function watch() {
        if (watching === pollingVisible) return;
        watching = pollingVisible;
        Idle.watchers += watching ? 1 : -1;
        if (watching && !Idle.doctor && !Idle.doctorLoading)
            Idle.refreshDoctor();
    }

    onPollingVisibleChanged: watch()
    Component.onCompleted: watch()
    Component.onDestruction: if (watching) Idle.watchers--

    // Header & status pills
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        MaterialSymbol {
            text: "bedtime"
            iconSize: 24
            color: Appearance.m3colors.m3primary
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            StyledText {
                text: "Sleep, Hibernation & Power Toolkit"
                textFormat: Text.PlainText
                font.pixelSize: 20
                font.weight: Font.Medium
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
            StyledText {
                objectName: "sleepToolkitSubtitle"
                text: Idle.error || (!Idle.ready ? "Reading sleep policy…"
                    : Idle.inhibit
                        ? "Keep awake active · blocking idle, sleep" + (Idle.hasBattery ? " & lid switch" : "")
                        : (Idle.onAc ? "Plugged in" : "On battery")
                            + " · Auto-sleep: " + Idle.formatMinutes(Idle.effectiveSleepMinutes)
                            + (Idle.effectiveSleepMinutes > 0 ? " (" + Idle.actionLabel(Idle.effectiveSleepAction) + ")" : "")
                            + (Idle.hasBattery ? " · Lid: " + Idle.actionLabel(Idle.effectiveLidAction) : ""))
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: Idle.error ? Appearance.m3colors.m3error : Appearance.m3colors.m3onSurfaceVariant
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
        }
        Rectangle {
            visible: !!root.doc
            radius: 12
            color: root.doc ? root.verdictBg(root.doc.verdict) : root.raisedBg
            implicitHeight: 28
            implicitWidth: badgeRow.implicitWidth + 18
            RowLayout {
                id: badgeRow
                anchors.centerIn: parent
                spacing: 5
                MaterialSymbol {
                    text: root.doc && root.doc.verdict === "ready" ? "verified" : (root.doc && root.doc.verdict === "broken" ? "error" : "health_and_safety")
                    iconSize: 15
                    color: root.doc ? root.verdictFg(root.doc.verdict) : Appearance.m3colors.m3onSurface
                }
                StyledText {
                    objectName: "sleepDoctorVerdictBadge"
                    text: root.doc ? (root.doc.verdict.toUpperCase() + " · " + root.doc.score + "/100") : ""
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: root.doc ? root.verdictFg(root.doc.verdict) : Appearance.m3colors.m3onSurface
                }
            }
        }
    }

    // Section 1: Windows-parity Sleep, Lid & Critical Battery Policy
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: policyCol.implicitHeight + 28
        radius: 16
        color: root.cardBg

        ColumnLayout {
            id: policyCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: "Keep awake"
                        textFormat: Text.PlainText
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                    StyledText {
                        text: "Blocks automatic sleep, idle dimming" + (Idle.hasBattery ? ", and lid-close sleep" : "") + " until turned off."
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        color: Appearance.m3colors.m3onSurfaceVariant
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                    }
                }
                SettingsSwitch {
                    objectName: "sleepSettingsKeepAwake"
                    checked: Idle.inhibit
                    enabled: Idle.ready && !Idle.busy
                    onToggled: Idle.toggleInhibit(checked)
                    Accessible.name: "Keep awake"
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.55)
            }

            // Plugged in (AC) controls
            StyledText {
                text: "Plugged in (AC)"
                textFormat: Text.PlainText
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: Appearance.m3colors.m3primary
            }

            Flow {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    width: Math.min(240, Math.max(180, (parent.width - 20) / (Idle.hasBattery ? 3 : 2)))
                    spacing: 4
                    StyledText { text: "Auto-sleep timeout"; font.pixelSize: 12; color: Appearance.m3colors.m3onSurfaceVariant }
                    SettingsComboBox {
                        objectName: "sleepSettingsAcTimeout"
                        Layout.fillWidth: true
                        enabled: Idle.ready && !Idle.busy
                        model: Idle.timeoutModes
                        textRole: "label"
                        currentIndex: root.indexForValue(Idle.timeoutModes, Idle.acSleepMinutes)
                        onActivated: index => Idle.setAcSleep(Idle.timeoutModes[index].value)
                        Accessible.name: "Plugged in auto-sleep timeout"
                    }
                }

                ColumnLayout {
                    width: Math.min(240, Math.max(180, (parent.width - 20) / (Idle.hasBattery ? 3 : 2)))
                    spacing: 4
                    StyledText { text: "Sleep action"; font.pixelSize: 12; color: Appearance.m3colors.m3onSurfaceVariant }
                    SettingsComboBox {
                        objectName: "sleepSettingsAcAction"
                        Layout.fillWidth: true
                        enabled: Idle.ready && !Idle.busy
                        model: Idle.sleepActionModes
                        textRole: "label"
                        currentIndex: root.indexForValue(Idle.sleepActionModes, Idle.acSleepAction)
                        onActivated: index => Idle.setAcSleepAction(Idle.sleepActionModes[index].value)
                        Accessible.name: "Plugged in sleep action"
                    }
                }

                ColumnLayout {
                    visible: Idle.hasBattery
                    width: Math.min(240, Math.max(180, (parent.width - 20) / 3))
                    spacing: 4
                    StyledText { text: "Lid close"; font.pixelSize: 12; color: Appearance.m3colors.m3onSurfaceVariant }
                    SettingsComboBox {
                        objectName: "sleepSettingsLidAc"
                        Layout.fillWidth: true
                        enabled: Idle.ready && !Idle.busy
                        model: Idle.lidModes
                        textRole: "label"
                        currentIndex: root.indexForValue(Idle.lidModes, Idle.lidOnAc)
                        onActivated: index => Idle.setLidOnAc(Idle.lidModes[index].value)
                        Accessible.name: "Plugged in lid close action"
                    }
                }
            }

            // On battery controls
            ColumnLayout {
                visible: Idle.hasBattery
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.55)
                }

                StyledText {
                    text: "On battery"
                    textFormat: Text.PlainText
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: Appearance.m3colors.m3primary
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 10

                    ColumnLayout {
                        width: Math.min(240, Math.max(180, (parent.width - 20) / 3))
                        spacing: 4
                        StyledText { text: "Auto-sleep timeout"; font.pixelSize: 12; color: Appearance.m3colors.m3onSurfaceVariant }
                        SettingsComboBox {
                            objectName: "sleepSettingsBatteryTimeout"
                            Layout.fillWidth: true
                            enabled: Idle.ready && !Idle.busy
                            model: Idle.timeoutModes
                            textRole: "label"
                            currentIndex: root.indexForValue(Idle.timeoutModes, Idle.batterySleepMinutes)
                            onActivated: index => Idle.setBatterySleep(Idle.timeoutModes[index].value)
                            Accessible.name: "On battery auto-sleep timeout"
                        }
                    }

                    ColumnLayout {
                        width: Math.min(240, Math.max(180, (parent.width - 20) / 3))
                        spacing: 4
                        StyledText { text: "Sleep action"; font.pixelSize: 12; color: Appearance.m3colors.m3onSurfaceVariant }
                        SettingsComboBox {
                            objectName: "sleepSettingsBatteryAction"
                            Layout.fillWidth: true
                            enabled: Idle.ready && !Idle.busy
                            model: Idle.sleepActionModes
                            textRole: "label"
                            currentIndex: root.indexForValue(Idle.sleepActionModes, Idle.batterySleepAction)
                            onActivated: index => Idle.setBatterySleepAction(Idle.sleepActionModes[index].value)
                            Accessible.name: "On battery sleep action"
                        }
                    }

                    ColumnLayout {
                        width: Math.min(240, Math.max(180, (parent.width - 20) / 3))
                        spacing: 4
                        StyledText { text: "Lid close"; font.pixelSize: 12; color: Appearance.m3colors.m3onSurfaceVariant }
                        SettingsComboBox {
                            objectName: "sleepSettingsLidBattery"
                            Layout.fillWidth: true
                            enabled: Idle.ready && !Idle.busy
                            model: Idle.lidModes
                            textRole: "label"
                            currentIndex: root.indexForValue(Idle.lidModes, Idle.lidOnBattery)
                            onActivated: index => Idle.setLidOnBattery(Idle.lidModes[index].value)
                            Accessible.name: "On battery lid close action"
                        }
                    }

                    ColumnLayout {
                        width: Math.min(240, Math.max(180, (parent.width - 10) / 2))
                        spacing: 4
                        StyledText { text: "Hibernate after sleeping"; font.pixelSize: 12; color: Appearance.m3colors.m3onSurfaceVariant }
                        SettingsComboBox {
                            objectName: "sleepSettingsHibernateDelay"
                            Layout.fillWidth: true
                            enabled: Idle.ready && !Idle.busy
                            model: Idle.hibernateDelayModes
                            textRole: "label"
                            currentIndex: root.indexForValue(Idle.hibernateDelayModes, Idle.hibernateDelayMinutes)
                            onActivated: index => Idle.setHibernateDelay(Idle.hibernateDelayModes[index].value)
                            Accessible.name: "Hibernate after sleeping delay"
                        }
                    }

                    ColumnLayout {
                        width: Math.min(240, Math.max(180, (parent.width - 10) / 2))
                        spacing: 4
                        StyledText { text: "Critical battery action"; font.pixelSize: 12; color: Appearance.m3colors.m3onSurfaceVariant }
                        SettingsComboBox {
                            objectName: "sleepSettingsCriticalAction"
                            Layout.fillWidth: true
                            enabled: Idle.ready && !Idle.busy
                            model: Idle.criticalBatteryModes
                            textRole: "label"
                            currentIndex: root.indexForValue(Idle.criticalBatteryModes, Idle.criticalBatteryAction)
                            onActivated: index => Idle.setCriticalBatteryAction(Idle.criticalBatteryModes[index].value)
                            Accessible.name: "Critical battery action"
                        }
                    }
                }
            }

            // Quick sleep triggers & system policy sync
            Flow {
                Layout.fillWidth: true
                spacing: 8

                SettingsButton {
                    objectName: "sleepNowButton"
                    text: "Sleep now"
                    enabled: Idle.ready && Idle.capabilities.canSuspend && !Idle.busy
                    onClicked: Idle.triggerSleepAction("suspend")
                }
                SettingsButton {
                    objectName: "sleepThenHibernateNowButton"
                    visible: !!Idle.capabilities.canSuspendThenHibernate
                    text: "Sleep → Hibernate"
                    enabled: Idle.ready && !Idle.busy
                    onClicked: Idle.triggerSleepAction("suspend-then-hibernate")
                }
                SettingsButton {
                    objectName: "hibernateNowButton"
                    visible: !!Idle.capabilities.canHibernate
                    text: "Hibernate now"
                    enabled: Idle.ready && !Idle.busy
                    onClicked: Idle.triggerSleepAction("hibernate")
                }
                SettingsButton {
                    objectName: "sleepSyncSystemPolicyButton"
                    text: Idle.repairBusy ? "Applying…" : "Sync system policy (logind)"
                    enabled: Idle.ready && !Idle.repairBusy && !Idle.testBusy
                    onClicked: Idle.syncSystemPolicy()
                }
            }

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pixelSize: 11
                color: Appearance.m3colors.m3onSurfaceVariant
                text: "Auto-sleep and Keep awake apply immediately via hypridle + session inhibitors. Use “Sync system policy” to mirror lid actions and hibernate delay into /etc/systemd/logind.conf.d and sleep.conf.d (requires administrator password)."
            }
        }
    }

    // Section 2: Sleep & Hibernation Doctor
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: doctorCol.implicitHeight + 28
        radius: 16
        color: root.cardBg

        ColumnLayout {
            id: doctorCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                MaterialSymbol {
                    text: "stethoscope"
                    iconSize: 20
                    color: Appearance.m3colors.m3primary
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: "Sleep & Hibernation Doctor"
                        textFormat: Text.PlainText
                        font.pixelSize: 15
                        font.weight: Font.Medium
                    }
                    StyledText {
                        objectName: "sleepDoctorSummary"
                        text: Idle.doctorLoading ? "Inspecting firmware, ACPI tables, swap, ZRAM, drivers and boot logs…"
                            : root.doc ? root.doc.summary
                            : (Idle.doctorError || "Run a read-only check of firmware, swap, ZRAM and driver sleep readiness.")
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        color: Idle.doctorError ? Appearance.m3colors.m3error : Appearance.m3colors.m3onSurfaceVariant
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                    }
                }
                SettingsButton {
                    objectName: "sleepDoctorRefresh"
                    text: Idle.doctorLoading ? "Checking…" : "Re-check"
                    enabled: !Idle.doctorLoading && !Idle.repairBusy && !Idle.testBusy
                    onClicked: Idle.refreshDoctor()
                }
                SettingsButton {
                    objectName: "sleepExportReport"
                    text: "Export report"
                    enabled: !!root.doc && !Idle.doctorLoading
                    onClicked: Idle.exportReport()
                }
            }

            // Hardware & Firmware summary chips
            ColumnLayout {
                visible: !!root.doc
                Layout.fillWidth: true
                spacing: 8

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    color: Appearance.m3colors.m3onSurfaceVariant
                    text: root.doc
                        ? (root.doc.hardware.vendor + " " + root.doc.hardware.model
                            + (root.doc.hardware.biosVersion ? " · BIOS " + root.doc.hardware.biosVersion : "")
                            + " · Kernel " + root.doc.hardware.kernel
                            + (root.doc.hardware.gpuDrivers.length ? " · GPU: " + root.doc.hardware.gpuDrivers.join(", ") : "")
                            + (root.doc.hardware.wifiDrivers.length ? " · Wi-Fi: " + root.doc.hardware.wifiDrivers.join(", ") : ""))
                        : ""
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: root.doc ? [
                            "Sleep mode: " + (root.doc.firmware.memSleepActive || "none") + " (rec: " + root.doc.firmware.recommendedMemSleep + ")",
                            "Hibernate: " + (root.doc.capabilities.canHibernate ? "Ready" : "Unavailable"),
                            "RAM: " + Idle.formatGiB(root.doc.memory.memTotalBytes),
                            "Disk swap: " + Idle.formatGiB(root.doc.memory.diskSwapFreeBytes) + " free",
                            "ZRAM: " + (root.doc.memory.hasZram ? "On" : "Off") + " · zswap: " + (root.doc.memory.zswapEnabled ? "ON" : "off"),
                            "Lockdown: " + root.doc.firmware.lockdown
                        ] : []
                        delegate: Rectangle {
                            required property string modelData
                            radius: 10
                            color: root.raisedBg
                            implicitHeight: 26
                            implicitWidth: chipText.implicitWidth + 16
                            StyledText {
                                id: chipText
                                anchors.centerIn: parent
                                text: modelData
                                textFormat: Text.PlainText
                                font.pixelSize: 11
                                color: Appearance.m3colors.m3onSurface
                            }
                        }
                    }
                }
            }

            // Diagnostic checks with one-click fixes
            ColumnLayout {
                visible: root.docChecks.length > 0
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: root.docChecks
                    delegate: Rectangle {
                        id: checkCard
                        required property var modelData
                        readonly property var fixObj: root.findFix(modelData.fixId)
                        Layout.fillWidth: true
                        implicitHeight: checkRow.implicitHeight + 16
                        radius: 12
                        color: root.raisedBg

                        RowLayout {
                            id: checkRow
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                            spacing: 10

                            MaterialSymbol {
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: 2
                                text: root.severityIcon(checkCard.modelData.severity)
                                iconSize: 18
                                color: root.severityColor(checkCard.modelData.severity)
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                StyledText {
                                    text: checkCard.modelData.title
                                    textFormat: Text.PlainText
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                }
                                StyledText {
                                    text: checkCard.modelData.detail
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: Appearance.m3colors.m3onSurfaceVariant
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                }
                            }

                            SettingsButton {
                                visible: !!checkCard.fixObj
                                prominent: checkCard.modelData.severity === "fail"
                                text: Idle.repairBusy ? "Working…" : (checkCard.modelData.fixLabel || "Fix")
                                enabled: !Idle.repairBusy && !Idle.testBusy
                                onClicked: if (checkCard.fixObj) Idle.runRepair(checkCard.fixObj.command)
                            }
                        }
                    }
                }
            }

            // Status / Feedback banner for repairs & report export
            StyledText {
                visible: Idle.repairMessage.length > 0 || Idle.repairError.length > 0 || Idle.reportMessage.length > 0
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: Idle.repairError.length > 0 ? Appearance.m3colors.m3error : Appearance.m3colors.m3primary
                text: Idle.repairError || Idle.repairMessage || Idle.reportMessage
            }
        }
    }

    // Section 3: Hardware Verification Tests (expandable)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: testsCol.implicitHeight + 24
        radius: 16
        color: root.cardBg

        ColumnLayout {
            id: testsCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                MaterialSymbol {
                    text: "science"
                    iconSize: 20
                    color: Appearance.m3colors.m3primary
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: "Hardware verification tests"
                        textFormat: Text.PlainText
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                    StyledText {
                        text: "Safely verify task freezing, GPU/Wi-Fi/NVMe drivers, timed S3/S0ix wake, and hibernation image creation."
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        color: Appearance.m3colors.m3onSurfaceVariant
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                    }
                }
                SettingsButton {
                    objectName: "sleepExpandTests"
                    text: root.testsExpanded ? "Hide" : "Open"
                    onClicked: root.testsExpanded = !root.testsExpanded
                }
            }

            ColumnLayout {
                visible: root.testsExpanded
                Layout.fillWidth: true
                spacing: 10

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.pixelSize: 12
                    color: Appearance.m3colors.m3onSurfaceVariant
                    text: "Each test prompts for administrator permission, temporarily enables kernel PM diagnostics, and automatically restores /sys/power/pm_test and ZRAM afterwards. Your screen will briefly blank during driver or timed wake tests."
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    SettingsButton {
                        objectName: "sleepTestFreezer"
                        text: Idle.testBusy && Idle.activeTestKind === "freezer-mem" ? "Testing…" : "Freezer dry-run (5s)"
                        enabled: !Idle.testBusy && !Idle.repairBusy
                        onClicked: Idle.runHardwareTest("freezer-mem", 5)
                    }
                    SettingsButton {
                        objectName: "sleepTestDevices"
                        text: Idle.testBusy && Idle.activeTestKind === "devices-mem" ? "Testing…" : "Drivers dry-run (5s)"
                        enabled: !Idle.testBusy && !Idle.repairBusy
                        onClicked: Idle.runHardwareTest("devices-mem", 5)
                    }
                    SettingsButton {
                        objectName: "sleepTestSuspend"
                        text: Idle.testBusy && Idle.activeTestKind === "rtcwake-suspend" ? "Sleeping…" : "Timed sleep wake (15s)"
                        enabled: !Idle.testBusy && !Idle.repairBusy && Idle.capabilities.canSuspend
                        onClicked: Idle.runHardwareTest("rtcwake-suspend", 15)
                    }
                    SettingsButton {
                        objectName: "sleepTestResume"
                        text: Idle.testBusy && Idle.activeTestKind === "test-resume" ? "Testing…" : "Hibernate image dry-run"
                        enabled: !Idle.testBusy && !Idle.repairBusy && !!root.doc && root.doc.memory.hasDiskSwap && root.doc.firmware.lockdown === "none"
                        onClicked: Idle.runHardwareTest("test-resume", 15)
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    SettingsSwitch {
                        objectName: "sleepConfirmRealHibernateSwitch"
                        checked: root.confirmRealHibernate
                        enabled: !Idle.testBusy && !Idle.repairBusy && Idle.capabilities.canHibernate
                        onToggled: root.confirmRealHibernate = checked
                        Accessible.name: "Arm real hibernate wake test"
                    }
                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: 12
                        color: Appearance.m3colors.m3onSurfaceVariant
                        text: Idle.capabilities.canHibernate
                            ? "Arm full power-off hibernation test (powers off into S4 and wakes via RTC in 25s)."
                            : "Full hibernation test is disabled until hibernation checks pass (or reboot finishes)."
                    }
                    SettingsButton {
                        objectName: "sleepTestRealHibernate"
                        visible: root.confirmRealHibernate
                        prominent: true
                        text: Idle.testBusy && Idle.activeTestKind === "rtcwake-hibernate" ? "Hibernating…" : "Run S4 wake (25s)"
                        enabled: root.confirmRealHibernate && !Idle.testBusy && !Idle.repairBusy && Idle.capabilities.canHibernate
                        onClicked: {
                            root.confirmRealHibernate = false;
                            Idle.runHardwareTest("rtcwake-hibernate", 25);
                        }
                    }
                }

                Rectangle {
                    visible: !!Idle.testResult || Idle.testError.length > 0
                    Layout.fillWidth: true
                    implicitHeight: testOutCol.implicitHeight + 16
                    radius: 12
                    color: root.raisedBg

                    ColumnLayout {
                        id: testOutCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                        spacing: 4

                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            textFormat: Text.PlainText
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Idle.testError ? Appearance.m3colors.m3error : Appearance.m3colors.m3primary
                            text: Idle.testResult
                                ? (Idle.testResult.message
                                    + (Idle.testResult.s0ixResidencyDeltaUs !== null && Idle.testResult.s0ixResidencyDeltaUs !== undefined
                                        ? " · S0ix residency +" + (Idle.testResult.s0ixResidencyDeltaUs / 1000000).toFixed(2) + "s"
                                        : ""))
                                : Idle.testError
                        }
                        StyledText {
                            visible: !!Idle.testResult && Idle.testResult.dmesgTail && Idle.testResult.dmesgTail.length > 0
                            Layout.fillWidth: true
                            wrapMode: Text.WrapAnywhere
                            textFormat: Text.PlainText
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 11
                            color: Appearance.m3colors.m3onSurfaceVariant
                            text: Idle.testResult && Idle.testResult.dmesgTail ? Idle.testResult.dmesgTail.join("\n") : ""
                        }
                    }
                }
            }
        }
    }

    // Section 4: Wakeup Sources, Inhibitors & Sleep Study (expandable)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: wakeCol.implicitHeight + 24
        radius: 16
        color: root.cardBg

        ColumnLayout {
            id: wakeCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                MaterialSymbol {
                    text: "sensors"
                    iconSize: 20
                    color: Appearance.m3colors.m3primary
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: "Wakeup sources, inhibitors & Sleep Study"
                        textFormat: Text.PlainText
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                    StyledText {
                        text: root.doc
                            ? (root.docWakeups.filter(w => w.enabled).length + " enabled ACPI wakeups · "
                                + root.docInhibitors.length + " active inhibitors · "
                                + root.docEvents.length + " recent sleep events")
                            : "Inspect which PCI/USB devices can wake your PC, what is blocking sleep, and recent sleep history."
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        color: Appearance.m3colors.m3onSurfaceVariant
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                    }
                }
                SettingsButton {
                    objectName: "sleepExpandWakeups"
                    text: root.wakeupsExpanded ? "Hide" : "Open"
                    onClicked: root.wakeupsExpanded = !root.wakeupsExpanded
                }
            }

            ColumnLayout {
                visible: root.wakeupsExpanded
                Layout.fillWidth: true
                spacing: 12

                // ACPI Wakeup Devices
                StyledText {
                    text: "ACPI wakeup devices (changes persist across reboots)"
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Appearance.m3colors.m3primary
                }

                StyledText {
                    visible: root.docWakeups.length === 0
                    text: "No ACPI wakeup entries reported."
                    font.pixelSize: 12
                    color: Appearance.m3colors.m3onSurfaceVariant
                }

                Repeater {
                    model: root.docWakeups
                    delegate: Rectangle {
                        id: wakeCard
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: wakeRow.implicitHeight + 14
                        radius: 10
                        color: root.raisedBg

                        RowLayout {
                            id: wakeRow
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 7 }
                            spacing: 10

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                StyledText {
                                    text: wakeCard.modelData.device + " (" + wakeCard.modelData.sState + ") · "
                                        + (wakeCard.modelData.enabled ? "Enabled" : "Disabled")
                                        + (wakeCard.modelData.enabled && wakeCard.modelData.spuriousRisk ? " · Spurious wake risk" : "")
                                    textFormat: Text.PlainText
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: (wakeCard.modelData.enabled && wakeCard.modelData.spuriousRisk)
                                        ? (Appearance.m3colors.m3tertiary ?? Appearance.m3colors.m3primary)
                                        : Appearance.m3colors.m3onSurface
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                }
                                StyledText {
                                    text: wakeCard.modelData.description
                                    textFormat: Text.PlainText
                                    font.pixelSize: 11
                                    color: Appearance.m3colors.m3onSurfaceVariant
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                }
                            }

                            SettingsButton {
                                text: wakeCard.modelData.enabled ? "Disable" : "Enable"
                                enabled: !Idle.repairBusy && !Idle.testBusy
                                onClicked: Idle.setWakeup(wakeCard.modelData.device, !wakeCard.modelData.enabled, true)
                            }
                        }
                    }
                }

                // Active Inhibitors
                StyledText {
                    text: "Active sleep inhibitors"
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Appearance.m3colors.m3primary
                }

                StyledText {
                    visible: root.docInhibitors.length === 0
                    text: "No active systemd sleep inhibitors."
                    font.pixelSize: 12
                    color: Appearance.m3colors.m3onSurfaceVariant
                }

                Repeater {
                    model: root.docInhibitors
                    delegate: StyledText {
                        required property var modelData
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        color: Appearance.m3colors.m3onSurfaceVariant
                        text: "• " + (modelData.who || modelData.comm || "Unknown")
                            + " [" + modelData.mode + " " + modelData.what + "]"
                            + (modelData.why ? " — " + modelData.why : "")
                    }
                }

                // Recent Sleep Study
                StyledText {
                    text: "Recent Sleep Study (last 4 boots)"
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Appearance.m3colors.m3primary
                }

                StyledText {
                    visible: root.docEvents.length === 0
                    text: "No sleep or hibernation events found in recent journal boots."
                    font.pixelSize: 12
                    color: Appearance.m3colors.m3onSurfaceVariant
                }

                Repeater {
                    model: root.docEvents.slice(0, 10)
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 8
                        MaterialSymbol {
                            text: modelData.outcome === "ok" ? "check_circle" : (modelData.outcome === "failed" ? "error" : "warning")
                            iconSize: 16
                            color: modelData.outcome === "ok" ? Appearance.m3colors.m3primary
                                : modelData.outcome === "failed" ? Appearance.m3colors.m3error
                                : (Appearance.m3colors.m3tertiary ?? Appearance.m3colors.m3primary)
                        }
                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            textFormat: Text.PlainText
                            font.pixelSize: 12
                            color: Appearance.m3colors.m3onSurface
                            text: modelData.timestamp + " · " + modelData.operation + " · " + modelData.note
                        }
                    }
                }
            }
        }
    }
}
