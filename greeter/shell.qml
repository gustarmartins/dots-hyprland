pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Greetd

ShellRoot {
    id: root

    readonly property string cacheDir: "/var/cache/ii-greeter"
    readonly property string themePath: cacheDir + "/theme.json"
    readonly property string lastSessionPath: cacheDir + "/state/last-session.json"
    readonly property string launchMarkerPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/ii-greeter-launched"
    readonly property bool liveGreetd: Greetd.available

    // --- Default Material 3 Expressive tokens (overridden dynamically by theme.json) ---
    property var palette: ({
        background: "#141314",
        surface: "#141314",
        surface_container_low: "#1d1b1c",
        surface_container: "#211f20",
        surface_container_high: "#2b292a",
        surface_container_highest: "#363435",
        on_surface: "#e6e1e2",
        on_surface_variant: "#cec4c9",
        outline: "#978e94",
        outline_variant: "#4b454a",
        primary: "#d3c1cf",
        on_primary: "#382d37",
        primary_container: "#352a34",
        on_primary_container: "#c7b6c3",
        secondary: "#cec4c9",
        secondary_container: "#4b454a",
        on_secondary_container: "#e8dde3",
        tertiary: "#c6c8b3",
        tertiary_container: "#2c2f20",
        on_tertiary_container: "#babca7",
        error: "#ffb4ab",
        error_container: "#93000a",
        on_error_container: "#ffdad6"
    })

    property string wallpaperFile: ""
    property string avatarFile: ""
    property string hostLabel: "linux"
    property string primaryOutputName: ""
    property string primaryOutputMatch: ""
    property bool blurEnabled: true
    property real blurAmount: 0.72
    property real wallpaperZoom: 1.08
    property bool use24Hour: true
    property bool showSeconds: false
    property bool showGreeting: true
    property bool expressiveShapes: true
    property bool showSecondaryClock: true
    property string fontDisplay: "Space Grotesk"
    property string fontBody: "Inter Variable"
    property string fontMono: "JetBrainsMono Nerd Font Mono"
    property string fontIcons: "Material Symbols Rounded"

    property var users: [{ username: "user", displayName: "User", avatar: "" }]
    property int selectedUserIndex: 0
    readonly property var currentUser: (users.length > 0 && selectedUserIndex < users.length)
        ? users[selectedUserIndex]
        : { username: "user", displayName: "User", avatar: "" }

    property var sessions: [
        { id: "hyprland", name: "Hyprland", cmd: ["/usr/bin/start-hyprland"], desktop: "Hyprland", type: "wayland" }
    ]
    property int selectedSessionIndex: 0
    readonly property var currentSession: (sessions.length > 0 && selectedSessionIndex < sessions.length)
        ? sessions[selectedSessionIndex]
        : { id: "hyprland", name: "Hyprland", cmd: ["/usr/bin/start-hyprland"], desktop: "Hyprland", type: "wayland" }

    // --- Runtime UI & Auth State ---
    property string inputText: ""
    property bool revealInput: false
    property bool echoPrompt: false
    property bool awaitingResponse: false
    property bool submitting: false
    property bool unlocked: false
    property bool pendingSubmit: false
    property string pendingSecret: ""
    property string promptLabel: "Enter PIN or password"
    property string statusMessage: ""
    property bool statusIsError: false
    property int shakeCounter: 0
    property bool sessionMenuOpen: false
    property string pendingPowerAction: "" // "", "suspend", "reboot", "poweroff"
    property bool capsLockOn: false
    property string keyboardLayout: "BR"
    property var kbLayouts: ["BR", "US"]
    property int kbLayoutIndex: 0
    property date now: new Date()
    property bool themeLoaded: false
    property bool lastLoaded: false
    property string savedUser: ""
    property string savedSessionId: ""
    property bool initialSessionBooted: false

    function col(key, alpha) {
        const raw = palette[key] || "#e6e1e2";
        const c = Qt.color(raw);
        if (alpha === undefined) return c;
        return Qt.rgba(c.r, c.g, c.b, alpha);
    }

    function computePrimaryScreenName() {
        const screens = Quickshell.screens;
        if (!screens || screens.length === 0) return "";
        const matchNeedle = (root.primaryOutputMatch || "").toLowerCase();
        if (matchNeedle.length > 0) {
            for (let i = 0; i < screens.length; i++) {
                const s = screens[i];
                const desc = ((s.model || "") + " " + (s.manufacturer || "") + " " + (s.name || "")).toLowerCase();
                if (desc.indexOf(matchNeedle) !== -1) return s.name;
            }
        }
        if (root.primaryOutputName.length > 0) {
            for (let i = 0; i < screens.length; i++) {
                if (screens[i].name === root.primaryOutputName) return screens[i].name;
            }
        }
        return screens[0].name;
    }

    readonly property string resolvedPrimaryName: computePrimaryScreenName()

    function formatClock(d) {
        let h = d.getHours();
        const m = d.getMinutes();
        const s = d.getSeconds();
        if (!root.use24Hour) {
            h = h % 12;
            if (h === 0) h = 12;
        }
        const hh = h < 10 ? "0" + h : "" + h;
        const mm = m < 10 ? "0" + m : "" + m;
        const ss = s < 10 ? "0" + s : "" + s;
        return root.showSeconds ? { h: hh, m: mm, s: ss } : { h: hh, m: mm, s: "" };
    }

    function formatAmPm(d) {
        if (root.use24Hour) return "";
        return d.getHours() >= 12 ? "PM" : "AM";
    }

    function formatDate(d) {
        const days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
        const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        const dd = d.getDate() < 10 ? "0" + d.getDate() : "" + d.getDate();
        return days[d.getDay()] + ", " + dd + " " + months[d.getMonth()] + " " + d.getFullYear();
    }

    function greetingText(d) {
        const h = d.getHours();
        const first = (root.currentUser.displayName || root.currentUser.username || "").split(" ")[0];
        let g = "Welcome back";
        if (h >= 5 && h < 12) g = "Good morning";
        else if (h >= 12 && h < 18) g = "Good afternoon";
        else if (h >= 18 && h < 23) g = "Good evening";
        else g = "Good night";
        return first ? (g + ", " + first) : g;
    }

    function applySavedSelections() {
        if (root.savedUser) {
            for (let i = 0; i < root.users.length; i++) {
                if (root.users[i].username === root.savedUser) {
                    root.selectedUserIndex = i;
                    break;
                }
            }
        }
        if (root.savedSessionId) {
            for (let i = 0; i < root.sessions.length; i++) {
                if (root.sessions[i].id === root.savedSessionId) {
                    root.selectedSessionIndex = i;
                    break;
                }
            }
        }
        if (root.liveGreetd && !root.initialSessionBooted && root.themeLoaded && root.lastLoaded) {
            root.initialSessionBooted = true;
            startAuthSession(root.currentUser.username);
        }
    }

    function startAuthSession(username) {
        if (!root.liveGreetd || root.unlocked) return;
        root.awaitingResponse = false;
        root.echoPrompt = false;
        if (Greetd.state !== GreetdState.Inactive) {
            Greetd.cancelSession();
        }
        Greetd.createSession(username);
    }

    function submitCredentials() {
        if (root.submitting || root.unlocked) return;
        root.sessionMenuOpen = false;
        root.pendingPowerAction = "";

        if (!root.liveGreetd) {
            // Preview / dry-run animation outside greetd
            if (root.inputText.length === 0) {
                root.statusIsError = true;
                root.statusMessage = "Preview mode — type anything to see Material shapes";
                root.shakeCounter += 1;
            } else {
                root.statusIsError = false;
                root.statusMessage = "Preview mode · would launch " + root.currentSession.name + " as " + root.currentUser.username;
                root.inputText = "";
            }
            return;
        }

        const secret = root.inputText;
        root.submitting = true;
        root.statusIsError = false;
        root.statusMessage = "Signing in…";

        if (Greetd.state === GreetdState.ReadyToLaunch) {
            launchSelectedSession();
            return;
        }

        if (root.awaitingResponse && Greetd.state === GreetdState.Authenticating) {
            root.awaitingResponse = false;
            Greetd.respond(secret);
        } else {
            // PAM prompt hasn't arrived yet (very fast boot typing) — queue once
            root.pendingSubmit = true;
            root.pendingSecret = secret;
            if (Greetd.state === GreetdState.Inactive) {
                Greetd.createSession(root.currentUser.username);
            }
        }
    }

    function buildSessionEnv(sess) {
        const isWayland = (sess.type || "wayland") === "wayland";
        const desktop = sess.desktop || "Hyprland";
        const env = [
            "XDG_SESSION_TYPE=" + (isWayland ? "wayland" : "x11"),
            "XDG_SESSION_DESKTOP=" + desktop,
            "XDG_CURRENT_DESKTOP=" + desktop,
            "XCURSOR_THEME=Bibata-Modern-Classic",
            "XCURSOR_SIZE=24"
        ];
        if (isWayland) {
            env.push("MOZ_ENABLE_WAYLAND=1");
            env.push("QT_QPA_PLATFORM=wayland;xcb");
            env.push("GDK_BACKEND=wayland,x11,*");
            env.push("ELECTRON_OZONE_PLATFORM_HINT=auto");
        }
        return env;
    }

    function launchSelectedSession() {
        if (root.unlocked) return;
        root.unlocked = true;
        root.submitting = true;
        root.statusIsError = false;
        root.statusMessage = "Starting " + root.currentSession.name + "…";
        launchDelayTimer.start();
    }

    function commitLaunchAndQuit() {
        // Persist last user/session + write launch marker ONLY after greetd confirms launch,
        // so wrapper skips tuigreet fallback strictly on genuine session handoff.
        const payload = JSON.stringify({
            user: root.currentUser.username,
            sessionId: root.currentSession.id
        });
        saveAndMarkProc.command = [
            "/bin/sh", "-c",
            "printf '1\\n' > \"$1\" 2>/dev/null || true; printf '%s\\n' \"$2\" > \"$3.tmp\" 2>/dev/null && mv -f \"$3.tmp\" \"$3\" 2>/dev/null || true",
            "sh", root.launchMarkerPath, payload, root.lastSessionPath
        ];
        saveAndMarkProc.running = true;
        quitSafetyTimer.start();
    }

    function cycleUser() {
        if (root.users.length <= 1 || root.submitting || root.unlocked) return;
        root.selectedUserIndex = (root.selectedUserIndex + 1) % root.users.length;
        root.inputText = "";
        root.statusMessage = "";
        root.statusIsError = false;
        root.pendingSubmit = false;
        root.pendingSecret = "";
        startAuthSession(root.currentUser.username);
    }

    function cycleKeyboardLayout() {
        if (root.kbLayouts.length <= 1) return;
        root.kbLayoutIndex = (root.kbLayoutIndex + 1) % root.kbLayouts.length;
        root.keyboardLayout = root.kbLayouts[root.kbLayoutIndex];
        Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"]);
    }

    function requestPower(action) {
        if (root.unlocked) return;
        if (root.pendingPowerAction === action) {
            root.pendingPowerAction = "";
            powerConfirmTimer.stop();
            if (!root.liveGreetd) {
                root.statusIsError = false;
                root.statusMessage = "Preview mode · power action '" + action + "' suppressed";
                return;
            }
            Quickshell.execDetached(["systemctl", action]);
        } else {
            root.pendingPowerAction = action;
            root.sessionMenuOpen = false;
            powerConfirmTimer.restart();
        }
    }

    function powerPromptLabel(action) {
        if (action === "suspend") return "Click Sleep again to suspend · Esc to cancel";
        if (action === "reboot") return "Click Reboot again to restart · Esc to cancel";
        if (action === "poweroff") return "Click Power again to shut down · Esc to cancel";
        return "";
    }

    function refocusPrimaryMonitor() {
        if (root.resolvedPrimaryName.length > 0) {
            Quickshell.execDetached(["hyprctl", "dispatch", "focusmonitor", root.resolvedPrimaryName]);
        }
    }

    // --- Timers & Helpers ---
    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.now = new Date()
    }

    Timer {
        id: powerConfirmTimer
        interval: 4200
        repeat: false
        onTriggered: root.pendingPowerAction = ""
    }

    Timer {
        id: retryAuthTimer
        interval: 320
        repeat: false
        onTriggered: startAuthSession(root.currentUser.username)
    }

    Timer {
        id: launchDelayTimer
        interval: 180
        repeat: false
        onTriggered: {
            const sess = root.currentSession;
            const cmd = (sess.cmd && sess.cmd.length > 0) ? sess.cmd : ["/usr/bin/start-hyprland"];
            Greetd.launch(cmd, buildSessionEnv(sess), false);
        }
    }

    Timer {
        id: quitSafetyTimer
        interval: 250
        repeat: false
        onTriggered: Qt.quit()
    }

    Timer {
        id: fallbackBootTimer
        interval: 400
        running: true
        repeat: false
        onTriggered: {
            if (!root.themeLoaded) root.themeLoaded = true;
            if (!root.lastLoaded) root.lastLoaded = true;
            applySavedSelections();
        }
    }

    // Poll Caps Lock LED gently (cheap single sysfs read)
    Timer {
        interval: 350
        running: true
        repeat: true
        onTriggered: {
            if (!capsProc.running) capsProc.running = true;
        }
    }

    Process {
        id: capsProc
        command: ["/bin/sh", "-c", "for f in /sys/class/leds/*capslock*/brightness; do [ -r \"$f\" ] && cat \"$f\" && exit 0; done; echo 0"]
        stdout: SplitParser {
            onRead: data => {
                root.capsLockOn = data.trim() === "1";
            }
        }
    }

    Process {
        id: saveAndMarkProc
        onExited: Qt.quit()
    }

    // Load theme.json produced by ii-greeter-sync
    FileView {
        id: themeView
        path: root.themePath
        onLoaded: {
            try {
                const d = JSON.parse(themeView.text());
                if (d.palette) {
                    const merged = Object.assign({}, root.palette, d.palette);
                    root.palette = merged;
                }
                if (d.wallpaper) root.wallpaperFile = d.wallpaper;
                if (d.hostname) root.hostLabel = d.hostname;
                if (d.primaryMonitor) root.primaryOutputName = d.primaryMonitor;
                if (d.primaryMonitorMatch !== undefined) root.primaryOutputMatch = d.primaryMonitorMatch;
                if (d.blurEnabled !== undefined) root.blurEnabled = !!d.blurEnabled;
                if (d.blurAmount !== undefined) root.blurAmount = Math.max(0, Math.min(1, Number(d.blurAmount)));
                if (d.wallpaperZoom !== undefined) root.wallpaperZoom = Math.max(1.0, Math.min(1.5, Number(d.wallpaperZoom)));
                if (d.use24Hour !== undefined) root.use24Hour = !!d.use24Hour;
                if (d.showSeconds !== undefined) root.showSeconds = !!d.showSeconds;
                if (d.showGreeting !== undefined) root.showGreeting = !!d.showGreeting;
                if (d.expressiveShapes !== undefined) root.expressiveShapes = !!d.expressiveShapes;
                if (d.showSecondaryClock !== undefined) root.showSecondaryClock = !!d.showSecondaryClock;
                if (d.fonts) {
                    if (d.fonts.display) root.fontDisplay = d.fonts.display;
                    if (d.fonts.body) root.fontBody = d.fonts.body;
                    if (d.fonts.mono) root.fontMono = d.fonts.mono;
                }
                if (d.kbLayouts && d.kbLayouts.length > 0) {
                    root.kbLayouts = d.kbLayouts;
                    root.keyboardLayout = d.kbLayouts[0];
                }
                if (d.users && d.users.length > 0) root.users = d.users;
                if (d.sessions && d.sessions.length > 0) root.sessions = d.sessions;
            } catch (e) {
                console.warn("ii-greeter: failed to parse theme.json:", e);
            }
            root.themeLoaded = true;
            applySavedSelections();
        }
        onLoadFailed: {
            root.themeLoaded = true;
            applySavedSelections();
        }
    }

    FileView {
        id: lastSessionView
        path: root.lastSessionPath
        onLoaded: {
            try {
                const d = JSON.parse(lastSessionView.text());
                if (d.user) root.savedUser = d.user;
                if (d.sessionId) root.savedSessionId = d.sessionId;
            } catch (e) {
                // ignore stale cache
            }
            root.lastLoaded = true;
            applySavedSelections();
        }
        onLoadFailed: {
            root.lastLoaded = true;
            applySavedSelections();
        }
    }

    // --- Greetd IPC Signals ---
    Connections {
        target: Greetd

        function onAuthMessage(message, error, responseRequired, echoResponse) {
            if (!responseRequired) {
                if (message && message.trim().length > 0) {
                    root.statusIsError = error;
                    root.statusMessage = message.trim();
                }
                Greetd.respond("");
                return;
            }
            root.echoPrompt = echoResponse;
            if (message && message.trim().length > 0 && !/password:/i.test(message.trim())) {
                root.promptLabel = message.trim().replace(/:$/, "");
            } else {
                root.promptLabel = "Enter PIN or password";
            }
            if (root.pendingSubmit) {
                const s = root.pendingSecret;
                root.pendingSubmit = false;
                root.pendingSecret = "";
                root.awaitingResponse = false;
                Greetd.respond(s);
            } else {
                root.awaitingResponse = true;
                root.submitting = false;
            }
        }

        function onAuthFailure(message) {
            root.submitting = false;
            root.awaitingResponse = false;
            root.pendingSubmit = false;
            root.pendingSecret = "";
            root.inputText = "";
            root.statusIsError = true;
            const cleaned = (message || "").trim();
            root.statusMessage = (cleaned.length > 0 && cleaned.length < 72 && !/auth/i.test(cleaned))
                ? cleaned
                : "Incorrect PIN or password";
            root.shakeCounter += 1;
            retryAuthTimer.restart();
        }

        function onReadyToLaunch() {
            root.pendingSubmit = false;
            root.pendingSecret = "";
            launchSelectedSession();
        }

        function onLaunched() {
            commitLaunchAndQuit();
        }

        function onError(err) {
            root.unlocked = false;
            root.submitting = false;
            root.awaitingResponse = false;
            root.pendingSubmit = false;
            root.pendingSecret = "";
            root.statusIsError = true;
            root.statusMessage = err ? ("Greeter error: " + err) : "Authentication service error";
            retryAuthTimer.restart();
        }
    }

    // --- One PanelWindow per extended physical screen ---
    Variants {
        model: Quickshell.screens

        delegate: PanelWindow {
            id: win
            required property ShellScreen modelData
            readonly property bool isPrimary: !!modelData && modelData.name === root.resolvedPrimaryName

            screen: modelData
            color: root.col("background")
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: isPrimary ? "ii-greeter-primary" : "ii-greeter-secondary"
            WlrLayershell.layer: WlrLayer.Overlay
            // CRITICAL: ONLY the primary monitor grabs keyboard focus — secondary displays never steal focus or duplicate PIN inputs!
            WlrLayershell.keyboardFocus: isPrimary ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            // Smooth whole-screen fade when launching the desktop session
            Item {
                id: stage
                anchors.fill: parent
                opacity: root.unlocked ? 0.0 : 1.0
                scale: root.unlocked ? 1.03 : 1.0
                Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 210; easing.type: Easing.OutCubic } }

                // Wallpaper backdrop with subtle zoom + GPU Gaussian blur (clipped to avoid blurred edge bleed)
                Item {
                    anchors.fill: parent
                    clip: true

                    Image {
                        id: wallImg
                        anchors.fill: parent
                        source: root.wallpaperFile ? ("file://" + root.wallpaperFile) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: false
                        smooth: true
                        scale: root.wallpaperZoom
                        visible: status === Image.Ready && !root.blurEnabled
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: wallImg
                        scale: root.wallpaperZoom
                        visible: wallImg.status === Image.Ready && root.blurEnabled
                        blurEnabled: true
                        blurMax: 64
                        blur: root.blurAmount
                        autoPaddingEnabled: false
                        saturation: 0.08
                        brightness: -0.06
                    }
                }

                // Fallback smooth Material 3 mesh-like tonal gradient when no wallpaper is cached
                Rectangle {
                    anchors.fill: parent
                    visible: wallImg.status !== Image.Ready
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: root.col("primary_container") }
                        GradientStop { position: 0.55; color: root.col("surface_container_low") }
                        GradientStop { position: 1.0; color: root.col("background") }
                    }
                }

                // Subtle atmospheric vignette / contrast scrim
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: Qt.rgba(0.03, 0.03, 0.04, 0.36) }
                        GradientStop { position: 0.38; color: Qt.rgba(0.03, 0.03, 0.04, 0.16) }
                        GradientStop { position: 0.72; color: Qt.rgba(0.03, 0.03, 0.04, 0.24) }
                        GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.02, 0.03, 0.58) }
                    }
                }

                // =========================================================
                // SECONDARY DISPLAY: Ambient only!
                // Zero PIN input box, zero keyboard grab. Clicking redirects focus to primary.
                // =========================================================
                Loader {
                    anchors.fill: parent
                    active: !win.isPrimary
                    sourceComponent: MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.AllButtons
                        onPressed: root.refocusPrimaryMonitor()

                        Column {
                            anchors.centerIn: parent
                            spacing: 6
                            visible: root.showSecondaryClock
                            opacity: 0.76

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                readonly property var clk: root.formatClock(root.now)
                                text: clk.h + ":" + clk.m
                                font.family: root.fontDisplay
                                font.pixelSize: 72
                                font.weight: Font.DemiBold
                                font.letterSpacing: -2
                                color: root.col("on_surface", 0.88)
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.formatDate(root.now)
                                font.family: root.fontBody
                                font.pixelSize: 16
                                font.weight: Font.Medium
                                color: root.col("on_surface_variant", 0.85)
                            }
                        }
                    }
                }

                // =========================================================
                // PRIMARY DISPLAY: Full Material 3 Greeter UI
                // =========================================================
                Loader {
                    anchors.fill: parent
                    active: win.isPrimary
                    sourceComponent: MouseArea {
                        id: primaryArea
                        anchors.fill: parent
                        hoverEnabled: false
                        acceptedButtons: Qt.LeftButton

                        property real introOpacity: 0.0
                        property real introShift: 18.0
                        Behavior on introOpacity { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
                        Behavior on introShift { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }

                        function ensureInputFocus() {
                            if (!root.unlocked) pinField.forceActiveFocus();
                        }

                        Component.onCompleted: {
                            introOpacity = 1.0;
                            introShift = 0.0;
                            ensureInputFocus();
                            focusGuard.start();
                        }

                        Timer {
                            id: focusGuard
                            interval: 250
                            repeat: false
                            onTriggered: primaryArea.ensureInputFocus()
                        }

                        onPressed: {
                            root.sessionMenuOpen = false;
                            ensureInputFocus();
                        }

                        // --- Top minimal status pills ---
                        RowLayout {
                            anchors {
                                top: parent.top
                                left: parent.left
                                right: parent.right
                                topMargin: 22
                                leftMargin: 28
                                rightMargin: 28
                            }
                            opacity: primaryArea.introOpacity

                            // Left: host & Wayland indicator pill
                            Rectangle {
                                implicitHeight: 36
                                implicitWidth: hostRow.implicitWidth + 24
                                radius: 18
                                color: root.col("surface_container", 0.72)
                                border.width: 1
                                border.color: root.col("outline_variant", 0.45)

                                Row {
                                    id: hostRow
                                    anchors.centerIn: parent
                                    spacing: 8

                                    Rectangle {
                                        width: 8
                                        height: 8
                                        radius: 4
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: root.col("primary")
                                    }
                                    Text {
                                        text: root.hostLabel + "  ·  Wayland"
                                        font.family: root.fontBody
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                        color: root.col("on_surface_variant")
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            // Right: Caps Lock warning + Preview tag + Session selector pill
                            Row {
                                spacing: 10

                                Rectangle {
                                    visible: !root.liveGreetd
                                    implicitHeight: 36
                                    implicitWidth: prevTxt.implicitWidth + 22
                                    radius: 18
                                    color: root.col("tertiary_container", 0.88)
                                    border.width: 1
                                    border.color: root.col("tertiary", 0.45)
                                    Text {
                                        id: prevTxt
                                        anchors.centerIn: parent
                                        text: "PREVIEW"
                                        font.family: root.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        color: root.col("on_tertiary_container")
                                    }
                                }

                                Rectangle {
                                    visible: root.capsLockOn
                                    implicitHeight: 36
                                    implicitWidth: capsRow.implicitWidth + 22
                                    radius: 18
                                    color: root.col("tertiary_container", 0.92)
                                    border.width: 1
                                    border.color: root.col("tertiary", 0.5)

                                    Row {
                                        id: capsRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        Text {
                                            text: "keyboard_capslock"
                                            font.family: root.fontIcons
                                            font.pixelSize: 17
                                            color: root.col("on_tertiary_container")
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        Text {
                                            text: "Caps Lock"
                                            font.family: root.fontBody
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: root.col("on_tertiary_container")
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                }

                                // Session Selector Pill
                                Rectangle {
                                    id: sessionPill
                                    implicitHeight: 36
                                    implicitWidth: sessRow.implicitWidth + 24
                                    radius: 18
                                    color: sessMa.containsMouse || root.sessionMenuOpen
                                        ? root.col("surface_container_high", 0.9)
                                        : root.col("surface_container", 0.74)
                                    border.width: 1
                                    border.color: root.sessionMenuOpen
                                        ? root.col("primary", 0.7)
                                        : root.col("outline_variant", 0.45)
                                    Behavior on color { ColorAnimation { duration: 140 } }

                                    Row {
                                        id: sessRow
                                        anchors.centerIn: parent
                                        spacing: 7
                                        Text {
                                            text: "auto_awesome"
                                            font.family: root.fontIcons
                                            font.pixelSize: 16
                                            color: root.col("primary")
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        Text {
                                            text: root.currentSession.name
                                            font.family: root.fontBody
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                            color: root.col("on_surface")
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        Text {
                                            text: root.sessionMenuOpen ? "expand_less" : "expand_more"
                                            font.family: root.fontIcons
                                            font.pixelSize: 17
                                            color: root.col("on_surface_variant")
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }

                                    MouseArea {
                                        id: sessMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: mouse => {
                                            mouse.accepted = true;
                                            root.sessionMenuOpen = !root.sessionMenuOpen;
                                            primaryArea.ensureInputFocus();
                                        }
                                    }
                                }
                            }
                        }

                        // --- Animated Session Picker Dropdown ---
                        Rectangle {
                            id: sessionDropdown
                            visible: opacity > 0.01
                            opacity: root.sessionMenuOpen ? 1.0 : 0.0
                            scale: root.sessionMenuOpen ? 1.0 : 0.94
                            transformOrigin: Item.TopRight
                            z: 50
                            anchors {
                                top: parent.top
                                right: parent.right
                                topMargin: 66
                                rightMargin: 28
                            }
                            width: 268
                            height: sessCol.implicitHeight + 16
                            radius: 20
                            color: root.col("surface_container_high", 0.96)
                            border.width: 1
                            border.color: root.col("outline_variant", 0.65)
                            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

                            Column {
                                id: sessCol
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    top: parent.top
                                    margins: 8
                                }
                                spacing: 4

                                Repeater {
                                    model: root.sessions
                                    delegate: Rectangle {
                                        id: sItem
                                        required property var modelData
                                        required property int index
                                        readonly property bool active: index === root.selectedSessionIndex
                                        width: sessCol.width
                                        height: 44
                                        radius: 14
                                        color: active
                                            ? root.col("primary_container", 0.95)
                                            : (sMa.containsMouse ? root.col("surface_container_highest", 0.85) : "transparent")
                                        Behavior on color { ColorAnimation { duration: 120 } }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 10

                                            Text {
                                                text: sItem.modelData.type === "x11" ? "window" : "desktop_windows"
                                                font.family: root.fontIcons
                                                font.pixelSize: 18
                                                color: sItem.active ? root.col("on_primary_container") : root.col("on_surface_variant")
                                            }
                                            Column {
                                                Layout.fillWidth: true
                                                spacing: 1
                                                Text {
                                                    text: sItem.modelData.name
                                                    elide: Text.ElideRight
                                                    width: parent.width
                                                    font.family: root.fontBody
                                                    font.pixelSize: 13
                                                    font.weight: sItem.active ? Font.DemiBold : Font.Medium
                                                    color: sItem.active ? root.col("on_primary_container") : root.col("on_surface")
                                                }
                                                Text {
                                                    text: (sItem.modelData.type || "wayland").toUpperCase()
                                                    font.family: root.fontMono
                                                    font.pixelSize: 10
                                                    color: sItem.active ? root.col("on_primary_container", 0.78) : root.col("on_surface_variant", 0.72)
                                                }
                                            }
                                            Text {
                                                visible: sItem.active
                                                text: "check"
                                                font.family: root.fontIcons
                                                font.pixelSize: 18
                                                color: root.col("primary")
                                            }
                                        }

                                        MouseArea {
                                            id: sMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: mouse => {
                                                mouse.accepted = true;
                                                root.selectedSessionIndex = sItem.index;
                                                root.sessionMenuOpen = false;
                                                primaryArea.ensureInputFocus();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // --- Center Expressive Material 3 Clock + Avatar ---
                        Column {
                            anchors {
                                horizontalCenter: parent.horizontalCenter
                                verticalCenter: parent.verticalCenter
                                verticalCenterOffset: -42 + primaryArea.introShift * 0.6
                            }
                            spacing: 14
                            opacity: primaryArea.introOpacity

                            // Clock block
                            Column {
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 2

                                RowLayout {
                                    id: clockRow
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    readonly property var clk: root.formatClock(root.now)
                                    spacing: 2

                                    Text {
                                        Layout.alignment: Qt.AlignBaseline
                                        text: clockRow.clk.h
                                        font.family: root.fontDisplay
                                        font.pixelSize: 126
                                        font.weight: Font.Bold
                                        font.letterSpacing: -4
                                        color: root.col("on_surface")
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.bottomMargin: 18
                                        text: ":"
                                        font.family: root.fontDisplay
                                        font.pixelSize: 118
                                        font.weight: Font.Bold
                                        color: root.col("primary")
                                        opacity: (root.now.getSeconds() % 2 === 0) ? 0.96 : 0.62
                                        Behavior on opacity { NumberAnimation { duration: 280 } }
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignBaseline
                                        text: clockRow.clk.m
                                        font.family: root.fontDisplay
                                        font.pixelSize: 126
                                        font.weight: Font.Bold
                                        font.letterSpacing: -4
                                        color: root.col("on_surface")
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignBaseline
                                        visible: root.showSeconds
                                        text: ":" + clockRow.clk.s
                                        font.family: root.fontDisplay
                                        font.pixelSize: 42
                                        font.weight: Font.Medium
                                        color: root.col("on_surface_variant", 0.85)
                                        leftPadding: 4
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignBaseline
                                        visible: !root.use24Hour
                                        text: root.formatAmPm(root.now)
                                        font.family: root.fontDisplay
                                        font.pixelSize: 28
                                        font.weight: Font.DemiBold
                                        color: root.col("primary")
                                        leftPadding: 8
                                    }
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: root.formatDate(root.now)
                                    font.family: root.fontBody
                                    font.pixelSize: 20
                                    font.weight: Font.Medium
                                    font.letterSpacing: 0.3
                                    color: root.col("on_surface_variant")
                                }
                            }

                            Item { width: 1; height: 14 }

                            // Avatar + greeting anchor
                            Column {
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 12

                                Rectangle {
                                    id: avatarRing
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 84
                                    height: 84
                                    radius: 42
                                    color: root.col("primary_container", 0.85)
                                    border.width: 2
                                    border.color: root.col("primary", 0.85)

                                    Image {
                                        id: avatarImg
                                        anchors.fill: parent
                                        anchors.margins: 3
                                        source: root.currentUser.avatar ? ("file://" + root.currentUser.avatar) : ""
                                        fillMode: Image.PreserveAspectCrop
                                        smooth: true
                                        visible: false
                                    }

                                    Rectangle {
                                        id: avatarMask
                                        anchors.fill: avatarImg
                                        radius: width / 2
                                        visible: false
                                        layer.enabled: true
                                    }

                                    MultiEffect {
                                        anchors.fill: avatarImg
                                        source: avatarImg
                                        visible: avatarImg.status === Image.Ready
                                        maskEnabled: true
                                        maskSource: avatarMask
                                        maskThresholdMin: 0.5
                                        maskSpreadAtMin: 0.25
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        visible: avatarImg.status !== Image.Ready
                                        text: "person"
                                        font.family: root.fontIcons
                                        font.pixelSize: 40
                                        color: root.col("on_primary_container")
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: root.users.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: root.cycleUser()
                                    }
                                }

                                Rectangle {
                                    visible: root.showGreeting
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    implicitHeight: 34
                                    implicitWidth: greetTxt.implicitWidth + 28
                                    radius: 17
                                    color: root.col("surface_container", 0.68)
                                    border.width: 1
                                    border.color: root.col("outline_variant", 0.4)

                                    Text {
                                        id: greetTxt
                                        anchors.centerIn: parent
                                        text: root.greetingText(root.now)
                                        font.family: root.fontBody
                                        font.pixelSize: 14
                                        font.weight: Font.Medium
                                        color: root.col("on_surface")
                                    }
                                }
                            }
                        }

                        // --- Inline status / error / power-confirm pill right above bottom islands ---
                        Rectangle {
                            id: statusBanner
                            readonly property string activeBanner: root.pendingPowerAction
                                ? root.powerPromptLabel(root.pendingPowerAction)
                                : root.statusMessage
                            readonly property bool isErr: !root.pendingPowerAction && root.statusIsError
                            readonly property bool isWarn: root.pendingPowerAction.length > 0

                            visible: opacity > 0.01
                            opacity: activeBanner.length > 0 ? 1.0 : 0.0
                            Behavior on opacity { NumberAnimation { duration: 150 } }

                            anchors {
                                horizontalCenter: parent.horizontalCenter
                                bottom: bottomDock.top
                                bottomMargin: 14
                            }
                            implicitHeight: 34
                            implicitWidth: bannerRow.implicitWidth + 26
                            radius: 17
                            color: isErr
                                ? root.col("error_container", 0.94)
                                : (isWarn ? root.col("tertiary_container", 0.94) : root.col("surface_container_high", 0.9))
                            border.width: 1
                            border.color: isErr
                                ? root.col("error", 0.65)
                                : (isWarn ? root.col("tertiary", 0.65) : root.col("outline_variant", 0.5))

                            Row {
                                id: bannerRow
                                anchors.centerIn: parent
                                spacing: 7
                                Text {
                                    text: statusBanner.isErr ? "error" : (statusBanner.isWarn ? "warning" : "lock_open")
                                    font.family: root.fontIcons
                                    font.pixelSize: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: statusBanner.isErr
                                        ? root.col("on_error_container")
                                        : (statusBanner.isWarn ? root.col("on_tertiary_container") : root.col("primary"))
                                }
                                Text {
                                    text: statusBanner.activeBanner
                                    font.family: root.fontBody
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: statusBanner.isErr
                                        ? root.col("on_error_container")
                                        : (statusBanner.isWarn ? root.col("on_tertiary_container") : root.col("on_surface"))
                                }
                            }
                        }

                        // --- Bottom floating illogical-impulse Triple-Island Material 3 Dock ---
                        Row {
                            id: bottomDock
                            anchors {
                                horizontalCenter: parent.horizontalCenter
                                bottom: parent.bottom
                                bottomMargin: 34 - primaryArea.introShift
                            }
                            spacing: 12
                            opacity: primaryArea.introOpacity

                            // LEFT ISLAND: User + Keyboard Layout
                            Rectangle {
                                height: 58
                                width: leftRow.implicitWidth + 24
                                radius: 29
                                color: root.col("surface_container", 0.86)
                                border.width: 1
                                border.color: root.col("outline_variant", 0.55)

                                Row {
                                    id: leftRow
                                    anchors.centerIn: parent
                                    spacing: 10

                                    // User pill button
                                    Rectangle {
                                        height: 40
                                        width: uRow.implicitWidth + 16
                                        radius: 20
                                        color: (root.users.length > 1 && uMa.containsMouse)
                                            ? root.col("surface_container_highest", 0.8)
                                            : "transparent"
                                        Row {
                                            id: uRow
                                            anchors.centerIn: parent
                                            spacing: 7
                                            Text {
                                                text: "account_circle"
                                                font.family: root.fontIcons
                                                font.pixelSize: 20
                                                color: root.col("primary")
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                            Text {
                                                text: root.currentUser.username
                                                font.family: root.fontBody
                                                font.pixelSize: 14
                                                font.weight: Font.Medium
                                                color: root.col("on_surface")
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                        }
                                        MouseArea {
                                            id: uMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: root.users.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: {
                                                root.cycleUser();
                                                primaryArea.ensureInputFocus();
                                            }
                                        }
                                    }

                                    Rectangle {
                                        width: 1
                                        height: 20
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: root.col("outline_variant", 0.65)
                                    }

                                    // Keyboard layout pill button
                                    Rectangle {
                                        height: 40
                                        width: kbRow.implicitWidth + 16
                                        radius: 20
                                        color: kbMa.containsMouse
                                            ? root.col("surface_container_highest", 0.85)
                                            : "transparent"
                                        Behavior on color { ColorAnimation { duration: 120 } }
                                        Row {
                                            id: kbRow
                                            anchors.centerIn: parent
                                            spacing: 6
                                            Text {
                                                text: "keyboard_alt"
                                                font.family: root.fontIcons
                                                font.pixelSize: 19
                                                color: root.col("on_surface_variant")
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                            Text {
                                                text: root.keyboardLayout
                                                font.family: root.fontMono
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                color: root.col("on_surface_variant")
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                        }
                                        MouseArea {
                                            id: kbMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.cycleKeyboardLayout();
                                                primaryArea.ensureInputFocus();
                                            }
                                        }
                                    }
                                }
                            }

                            // CENTER MAIN ISLAND: PIN / Password Pill + Animated Material 3 Shapes + Submit
                            Item {
                                id: shakeWrap
                                width: mainIsland.width
                                height: mainIsland.height
                                property real shakeX: 0

                                SequentialAnimation {
                                    id: shakeAnim
                                    NumberAnimation { target: shakeWrap; property: "shakeX"; to: -12; duration: 48; easing.type: Easing.OutQuad }
                                    NumberAnimation { target: shakeWrap; property: "shakeX"; to: 11; duration: 58; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: shakeWrap; property: "shakeX"; to: -8; duration: 54; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: shakeWrap; property: "shakeX"; to: 6; duration: 50; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: shakeWrap; property: "shakeX"; to: -3; duration: 44; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: shakeWrap; property: "shakeX"; to: 0; duration: 44; easing.type: Easing.OutQuad }
                                }

                                Connections {
                                    target: root
                                    function onShakeCounterChanged() {
                                        shakeAnim.restart();
                                        primaryArea.ensureInputFocus();
                                    }
                                }

                                Rectangle {
                                    id: mainIsland
                                    x: shakeWrap.shakeX
                                    height: 58
                                    width: 344
                                    radius: 29
                                    color: root.col("surface_container", 0.90)
                                    border.width: pinField.activeFocus ? 2 : 1
                                    border.color: root.statusIsError
                                        ? root.col("error", 0.85)
                                        : (pinField.activeFocus ? root.col("primary", 0.78) : root.col("outline_variant", 0.55))
                                    Behavior on border.color { ColorAnimation { duration: 150 } }

                                    RowLayout {
                                        anchors {
                                            fill: parent
                                            leftMargin: 18
                                            rightMargin: 7
                                        }
                                        spacing: 8

                                        // Inner text input + Material 3 glyph overlay
                                        Item {
                                            id: inputInner
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            clip: true

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                visible: root.inputText.length === 0
                                                text: root.promptLabel
                                                font.family: root.fontBody
                                                font.pixelSize: 15
                                                color: root.col("on_surface_variant", 0.65)
                                            }

                                            readonly property bool drawCustomGlyphs: !root.revealInput && !root.echoPrompt

                                            // Custom expressive geometric characters row
                                            Flickable {
                                                anchors {
                                                    fill: parent
                                                    topMargin: 8
                                                    bottomMargin: 8
                                                }
                                                visible: inputInner.drawCustomGlyphs && root.inputText.length > 0
                                                interactive: false
                                                clip: true
                                                contentWidth: glyphRow.implicitWidth + 6
                                                contentX: Math.max(0, contentWidth - width)
                                                Behavior on contentX { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                                                Row {
                                                    id: glyphRow
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    spacing: 1
                                                    Repeater {
                                                        model: root.inputText.length
                                                        delegate: PinShapeGlyph {
                                                            required property int index
                                                            glyphIndex: index
                                                            accentColor: root.col("primary")
                                                            restingColor: root.col("on_surface")
                                                            expressiveShapes: root.expressiveShapes
                                                        }
                                                    }
                                                }
                                            }

                                            TextInput {
                                                id: pinField
                                                anchors.fill: parent
                                                verticalAlignment: TextInput.AlignVCenter
                                                focus: true
                                                enabled: !root.submitting && !root.unlocked
                                                text: root.inputText
                                                echoMode: (root.revealInput || root.echoPrompt) ? TextInput.Normal : TextInput.Password
                                                color: inputInner.drawCustomGlyphs ? "transparent" : root.col("on_surface")
                                                selectionColor: inputInner.drawCustomGlyphs ? "transparent" : root.col("secondary_container")
                                                selectedTextColor: inputInner.drawCustomGlyphs ? "transparent" : root.col("on_secondary_container")
                                                cursorVisible: !inputInner.drawCustomGlyphs
                                                font.family: root.fontBody
                                                font.pixelSize: 15
                                                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText

                                                onTextEdited: {
                                                    root.inputText = text;
                                                    if (root.statusIsError) {
                                                        root.statusIsError = false;
                                                        root.statusMessage = "";
                                                    }
                                                    if (root.pendingPowerAction) {
                                                        root.pendingPowerAction = "";
                                                    }
                                                }
                                                onAccepted: root.submitCredentials()

                                                Keys.onEscapePressed: {
                                                    root.inputText = "";
                                                    root.sessionMenuOpen = false;
                                                    root.pendingPowerAction = "";
                                                    root.statusIsError = false;
                                                    root.statusMessage = "";
                                                }
                                                Keys.onPressed: event => {
                                                    if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_L) {
                                                        event.accepted = true;
                                                        root.cycleKeyboardLayout();
                                                    }
                                                }
                                            }
                                        }

                                        // Reveal password eye toggle
                                        Rectangle {
                                            width: 34
                                            height: 34
                                            radius: 17
                                            visible: root.inputText.length > 0 && !root.echoPrompt
                                            color: eyeMa.containsMouse ? root.col("surface_container_highest", 0.9) : "transparent"
                                            Text {
                                                anchors.centerIn: parent
                                                text: root.revealInput ? "visibility_off" : "visibility"
                                                font.family: root.fontIcons
                                                font.pixelSize: 19
                                                color: root.col("on_surface_variant")
                                            }
                                            MouseArea {
                                                id: eyeMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    root.revealInput = !root.revealInput;
                                                    primaryArea.ensureInputFocus();
                                                }
                                            }
                                        }

                                        // Circular Primary Submit Button
                                        Rectangle {
                                            width: 44
                                            height: 44
                                            radius: 22
                                            color: root.unlocked
                                                ? root.col("tertiary")
                                                : (subMa.pressed
                                                    ? root.col("primary", 0.78)
                                                    : (subMa.containsMouse ? root.col("primary", 0.92) : root.col("primary")))
                                            Behavior on color { ColorAnimation { duration: 130 } }

                                            Text {
                                                id: submitIcon
                                                anchors.centerIn: parent
                                                text: root.unlocked ? "check" : (root.submitting ? "progress_activity" : "arrow_forward")
                                                font.family: root.fontIcons
                                                font.pixelSize: 22
                                                color: root.col("on_primary")
                                                RotationAnimator on rotation {
                                                    from: 0
                                                    to: 360
                                                    duration: 850
                                                    loops: Animation.Infinite
                                                    running: root.submitting && !root.unlocked
                                                }
                                                onTextChanged: if (!root.submitting) rotation = 0
                                            }

                                            MouseArea {
                                                id: subMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.submitCredentials()
                                            }
                                        }
                                    }
                                }
                            }

                            // RIGHT ISLAND: Sleep / Reboot / Poweroff with 1-click confirmation
                            Rectangle {
                                height: 58
                                width: rightRow.implicitWidth + 14
                                radius: 29
                                color: root.col("surface_container", 0.86)
                                border.width: 1
                                border.color: root.col("outline_variant", 0.55)

                                Row {
                                    id: rightRow
                                    anchors.centerIn: parent
                                    spacing: 4

                                    Repeater {
                                        model: [
                                            { action: "suspend", icon: "dark_mode", tip: "Sleep" },
                                            { action: "reboot", icon: "restart_alt", tip: "Reboot" },
                                            { action: "poweroff", icon: "power_settings_new", tip: "Shut down" }
                                        ]
                                        delegate: Rectangle {
                                            id: pBtn
                                            required property var modelData
                                            readonly property bool armed: root.pendingPowerAction === modelData.action
                                            width: 44
                                            height: 44
                                            radius: 22
                                            color: armed
                                                ? (modelData.action === "poweroff" ? root.col("error_container") : root.col("tertiary_container"))
                                                : (pMa.containsMouse ? root.col("surface_container_highest", 0.9) : "transparent")
                                            border.width: armed ? 1 : 0
                                            border.color: modelData.action === "poweroff" ? root.col("error") : root.col("tertiary")
                                            Behavior on color { ColorAnimation { duration: 130 } }

                                            Text {
                                                anchors.centerIn: parent
                                                text: pBtn.modelData.icon
                                                font.family: root.fontIcons
                                                font.pixelSize: 21
                                                color: pBtn.armed
                                                    ? (pBtn.modelData.action === "poweroff" ? root.col("on_error_container") : root.col("on_tertiary_container"))
                                                    : root.col("on_surface_variant")
                                            }

                                            MouseArea {
                                                id: pMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    root.requestPower(pBtn.modelData.action);
                                                    primaryArea.ensureInputFocus();
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
