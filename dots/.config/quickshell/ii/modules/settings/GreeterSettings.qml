import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets

/**
 * Super+I -> Lock & power integration for ii-greeter (native Wayland greetd + Quickshell login screen).
 * Keeps system authentication and compositor infrastructure in /usr/share/ii-greeter and ii-greeter-sync;
 * provides a master off switch (stops ii-greeter-sync.path and hides feature switches), separate appearance
 * switches, active DM status badge, and manual sync control.
 */
ColumnLayout {
    id: root
    objectName: "greeterSettings"
    spacing: 12

    property var statusDoc: ({})
    property string errorMessage: ""
    property string feedbackMessage: ""
    property bool fetchedOnce: false

    readonly property bool panelVisible: visible && (Window.window?.visible ?? false)
    readonly property bool isLight: Appearance.m3colors.darkmode === false
    readonly property color cardBg: isLight ? Appearance.m3colors.m3surfaceContainerLow : Appearance.m3colors.m3surfaceContainer
    readonly property color raisedBg: isLight ? Appearance.m3colors.m3surfaceContainerLowest : Appearance.m3colors.m3surfaceContainerHigh
    readonly property bool busy: worker.running
    readonly property bool ready: statusDoc && statusDoc.prefs !== undefined
    readonly property bool installed: !!(statusDoc && statusDoc.installed)
    readonly property bool cacheWritable: !!(statusDoc && statusDoc.cacheWritable)
    readonly property var prefs: (statusDoc && statusDoc.prefs) ? statusDoc.prefs : ({})
    readonly property bool autoSync: ready ? (prefs.autoSync !== false) : false
    readonly property bool greetdActive: (statusDoc && statusDoc.greetdActive === "active")
    readonly property bool greetdEnabled: (statusDoc && statusDoc.greetdEnabled === "enabled")
    readonly property bool sddmActive: (statusDoc && statusDoc.sddmActive === "active")
    readonly property string syncBin: "/usr/local/bin/ii-greeter-sync"

    function badgeLabel() {
        if (!ready) return "CHECKING";
        if (!installed) return "NOT INSTALLED";
        if (greetdActive) return "GREETD · WAYLAND";
        if (greetdEnabled && sddmActive) return "GREETD · NEXT BOOT";
        if (sddmActive) return "SDDM · ACTIVE";
        return "STANDBY";
    }

    function badgeBg() {
        if (!ready || !installed) return root.raisedBg;
        if (greetdActive || greetdEnabled) return Appearance.m3colors.m3primaryContainer;
        return Appearance.m3colors.m3secondaryContainer;
    }

    function badgeFg() {
        if (!ready || !installed) return Appearance.m3colors.m3onSurfaceVariant;
        if (greetdActive || greetdEnabled) return Appearance.m3colors.m3onPrimaryContainer ?? Appearance.m3colors.m3onSurface;
        return Appearance.m3colors.m3onSecondaryContainer ?? Appearance.m3colors.m3onSurface;
    }

    function subtitleText() {
        if (errorMessage.length > 0) return errorMessage;
        if (!ready) return "Checking display manager and sync status…";
        if (!installed) return "Helper not installed. Run greeter/install.sh from dots-hyprland to enable ii-greeter.";
        const dm = greetdActive ? "Active via greetd (pure Wayland)"
            : (greetdEnabled && sddmActive ? "Enabled for next boot (SDDM running this session)"
            : (sddmActive ? "Staged (SDDM is currently active)" : "Installed (greetd inactive)"));
        const mon = prefs.primaryMonitor || "DP-1";
        const watcher = statusDoc.syncWatcherActive === "active" ? "auto-sync on" : "auto-sync off";
        return dm + " · Primary focus: " + mon + " · " + watcher;
    }

    function runHelper(args, note) {
        if (worker.running) return;
        errorMessage = "";
        pendingNote = note || "";
        worker.command = [syncBin].concat(args);
        worker.running = true;
    }

    property string pendingNote: ""

    function refresh() {
        runHelper(["--status"], "");
    }

    function setMasterSync(enabled) {
        if (!ready || busy) return;
        runHelper(enabled ? ["--enable-sync", "--json"] : ["--disable-sync", "--json"],
                  enabled ? "Auto-sync enabled and theme synced." : "Auto-sync disabled; background watcher stopped.");
    }

    function setPref(key, value) {
        if (!ready || busy) return;
        runHelper(["--set", key + "=" + (value ? "true" : "false"), "--json"], "Updated and synced to login screen.");
    }

    function syncNow() {
        if (!installed || busy) return;
        runHelper(["--json"], "Synced Material 3 palette, wallpaper, monitors, and sessions.");
    }

    onPanelVisibleChanged: {
        if (panelVisible && !fetchedOnce) {
            fetchedOnce = true;
            Qt.callLater(refresh);
        }
    }

    Component.onCompleted: {
        if (panelVisible && !fetchedOnce) {
            fetchedOnce = true;
            Qt.callLater(refresh);
        }
    }

    Process {
        id: worker
        stdout: StdioCollector { id: outBuf }
        stderr: StdioCollector { id: errBuf }
        onExited: (code, status) => {
            if (code === 0) {
                try {
                    const parsed = JSON.parse(outBuf.text);
                    root.statusDoc = parsed.status ? parsed.status : parsed;
                    root.errorMessage = "";
                    root.feedbackMessage = root.pendingNote;
                } catch (e) {
                    root.errorMessage = "Could not parse ii-greeter-sync status output.";
                }
            } else {
                const err = errBuf.text.trim();
                root.errorMessage = err.length > 0 ? err : "ii-greeter-sync is unavailable or returned an error.";
                root.feedbackMessage = "";
            }
            root.pendingNote = "";
        }
    }

    // Header
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        MaterialSymbol {
            text: "login"
            iconSize: 24
            color: Appearance.m3colors.m3primary
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            StyledText {
                text: "Wayland Login Screen (ii-greeter)"
                textFormat: Text.PlainText
                font.pixelSize: 20
                font.weight: Font.Medium
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
            StyledText {
                objectName: "greeterSettingsSubtitle"
                text: root.subtitleText()
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: root.errorMessage.length > 0 ? Appearance.m3colors.m3error : Appearance.m3colors.m3onSurfaceVariant
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
        }
        Rectangle {
            radius: 12
            color: root.badgeBg()
            implicitHeight: 28
            implicitWidth: badgeRow.implicitWidth + 18
            RowLayout {
                id: badgeRow
                anchors.centerIn: parent
                spacing: 5
                MaterialSymbol {
                    text: root.greetdActive ? "verified" : (root.installed ? "info" : "warning")
                    iconSize: 15
                    color: root.badgeFg()
                }
                StyledText {
                    objectName: "greeterStatusBadge"
                    text: root.badgeLabel()
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: root.badgeFg()
                }
            }
        }
    }

    // Main Card
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: cardCol.implicitHeight + 28
        radius: 16
        color: root.cardBg

        ColumnLayout {
            id: cardCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 12

            // Master off switch
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: "Auto-sync theme & login preferences"
                        textFormat: Text.PlainText
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                    StyledText {
                        text: "Automatically mirrors your Material 3 palette, wallpaper, monitor layout, and keyboard layouts via ii-greeter-sync.path. Turn off to stop the background watcher and hide login-screen tweaks."
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        color: Appearance.m3colors.m3onSurfaceVariant
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                    }
                }
                SettingsSwitch {
                    objectName: "greeterMasterAutoSync"
                    checked: root.autoSync
                    enabled: root.ready && root.installed && !root.busy
                    onToggled: root.setMasterSync(checked)
                    Accessible.name: "Auto-sync Wayland login screen"
                }
            }

            // Feature toggles (hidden when master switch is off)
            ColumnLayout {
                visible: root.ready && root.installed && root.autoSync
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.55)
                }

                Repeater {
                    model: [
                        { key: "syncWallpaper", title: "Sync desktop wallpaper", desc: "Copy the active illogical-impulse wallpaper into /var/cache/ii-greeter for the greeter user." },
                        { key: "blurEnabled", title: "Blur login wallpaper", desc: "Apply GPU Gaussian blur and subtle contrast scrim behind the clock and PIN dock." },
                        { key: "expressiveShapes", title: "Material 3 password shapes", desc: "Animate geometric Material 3 glyphs as you type your PIN instead of plain dots." },
                        { key: "showSecondaryClock", title: "Ambient clock on secondary monitors", desc: "Display a quiet clock and date on extended displays (no duplicate PIN box or focus grab)." },
                        { key: "showGreeting", title: "Show greeting chip", desc: "Show a time-of-day greeting pill beneath your avatar on the primary monitor." },
                        { key: "use24Hour", title: "24-hour clock", desc: "Display 24-hour time instead of 12-hour AM/PM." },
                        { key: "showSeconds", title: "Show seconds", desc: "Show a smaller baseline seconds readout next to the primary display clock." }
                    ]
                    delegate: RowLayout {
                        id: optRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 12
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            StyledText {
                                text: optRow.modelData.title
                                textFormat: Text.PlainText
                                font.pixelSize: 13
                                font.weight: Font.Medium
                            }
                            StyledText {
                                text: optRow.modelData.desc
                                textFormat: Text.PlainText
                                font.pixelSize: 12
                                color: Appearance.m3colors.m3onSurfaceVariant
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                            }
                        }
                        SettingsSwitch {
                            objectName: "greeterOpt_" + optRow.modelData.key
                            checked: !!root.prefs[optRow.modelData.key]
                            enabled: root.ready && root.cacheWritable && !root.busy
                            onToggled: root.setPref(optRow.modelData.key, checked)
                            Accessible.name: optRow.modelData.title
                        }
                    }
                }
            }

            // Action row
            Flow {
                Layout.fillWidth: true
                spacing: 8

                SettingsButton {
                    objectName: "greeterSyncNowButton"
                    text: root.busy ? "Syncing…" : "Sync now"
                    enabled: root.installed && root.cacheWritable && !root.busy
                    onClicked: root.syncNow()
                }
                SettingsButton {
                    objectName: "greeterRefreshButton"
                    text: "Refresh status"
                    enabled: !root.busy
                    onClicked: root.refresh()
                }
            }

            StyledText {
                visible: root.feedbackMessage.length > 0
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: Appearance.m3colors.m3primary
                text: root.feedbackMessage
            }

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                font.pixelSize: 11
                color: Appearance.m3colors.m3onSurfaceVariant
                text: "Requires greetd, Quickshell (Greetd service), and Hyprland (falls back to greetd-tuigreet automatically if graphical startup fails). Turning off auto-sync stops only the user watcher without changing your active display manager. Roll back to SDDM anytime via greeter/rollback-to-sddm.sh."
            }
        }
    }
}
