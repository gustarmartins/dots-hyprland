pragma Singleton
pragma ComponentBehavior: Bound
import "root:/modules/common/functions/WorkspaceIdentity.js" as WorkspaceIdentity
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common

Singleton {
    id: root
    signal focusFileLoaded()
    property bool owner: false
    property bool offAttempted: false
    // Undefined before the first raw event, empty for an explicit focus clear,
    // and null for a malformed activewindowv2 address.
    property var rawFocus: undefined
    property bool focusStreamLost: false
    property bool unresolvedFocus: false
    property string lastPayload: ""
    property var receipt: ({})
    property string error: ""
    property string runtimePath: "/run/cryod"
    property string bridgeExecutable: "/usr/local/libexec/cryod-desktop/cryod-session-bridge"
    property string serviceExecutable: "/usr/bin/systemctl"
    property bool manageFallback: true
    property var fallbackApplied: null
    property bool fallbackRequested: false
    property string fallbackError: ""
    property double wallNow: Date.now()
    readonly property bool enabled: Config.ready && Config.options.cryod.enabled
    readonly property bool wanted: enabled && (Config.options.cryod.protectForeground || Config.options.cryod.protectVisible)
    readonly property bool fresh: receipt.enabled === true && receipt.fresh === true
        && wallNow >= (receipt.published_unix_ms ?? 0)
        && wallNow - (receipt.published_unix_ms ?? 0) < 15000

    function start() { owner = true; sync(); }
    function sync() {
        focusEvents.connected = owner && wanted;
        if (!owner || !wanted) focusReconnect.stop();
        if (!owner || !Config.ready) return;
        if (manageFallback && fallbackApplied !== wanted) fallbackControlTimer.restart();
        if (wanted) {
            offAttempted = false;
            if (!bridge.running) bridge.running = true;
            else publish();
        } else if (bridge.running) {
            bridge.write(JSON.stringify({enabled:false}) + "\n");
            offTimeout.restart();
        } else if (!offAttempted) {
            // One bounded Off transaction reconciles an enabled lease retained
            // by the daemon from an earlier shell. No watcher remains while Off.
            offAttempted = true;
            bridge.running = true;
            offTimeout.restart();
        }
    }
    function normalizedAddress(value) {
        if (value === "") return "";
        if (typeof value !== "string" || !/^(?:0x)?[0-9a-f]{1,16}$/i.test(value)) return null;
        const digits = value.replace(/^0x/i, "").replace(/^0+/, "").toLowerCase();
        return digits.length ? "0x" + digits : null;
    }
    function snapshot() {
        const active = rawFocus === undefined ? normalizedAddress(Hyprland.activeToplevel?.address ?? "") : rawFocus;
        let matches = 0;
        let knownPid = false;
        const windows = HyprlandData.windowList.map(win => {
            const monitor = HyprlandData.monitors.find(mon => mon.id === win.monitor);
            const workspace = win.workspace?.id ?? 0;
            const focused = !!active && active === normalizedAddress(win.address);
            if (focused) {
                matches++;
                knownPid = Number.isSafeInteger(win.pid) && win.pid > 0;
            }
            return {pid: win.pid ?? 0, address: win.address, app_id: win.class ?? "",
                monitor: win.monitor, workspace: workspace,
                focused: focused,
                visible: win.mapped !== false && win.hidden !== true &&
                    WorkspaceIdentity.visibleOnMonitor(win, monitor),
                fullscreen: (win.fullscreen ?? 0) > 0 || (win.fullscreenClient ?? 0) > 0};
        });
        const frame = {enabled:true, session:Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE"),
            protect_foreground:Config.options.cryod.protectForeground,
            protect_visible:Config.options.cryod.protectVisible, windows:windows};
        if (focusEvents.connected && rawFocus !== undefined) frame.raw_focus_version = 1;
        if (focusStreamLost || active === null || (!!active && (matches !== 1 || !knownPid))) frame.history_gap = true;
        return frame;
    }
    function publish(force = false, rawFocusClear = false) {
        if (!owner || !bridge.running) return;
        const frame = wanted ? snapshot() : {enabled:false};
        const encoded = JSON.stringify(frame);
        const recovered = wanted && unresolvedFocus && frame.history_gap !== true;
        unresolvedFocus = frame.history_gap === true;
        if (force || recovered || rawFocusClear || encoded !== lastPayload) {
            lastPayload = encoded;
            // Preserve an unresolved transition in the next usable snapshot
            // even if the bridge has to replace the intermediate frame.
            if (recovered) frame.history_gap = true;
            // Only a real empty compositor event proves this no-focus observation.
            if (rawFocusClear) frame.focus_none_verified = true;
            bridge.write((recovered || rawFocusClear ? JSON.stringify(frame) : encoded) + "\n");
        }
    }
    function historyGap() {
        if (!owner || !bridge.running || !wanted) return;
        const frame = snapshot();
        frame.history_gap = true;
        bridge.write(JSON.stringify(frame) + "\n");
    }
    onWantedChanged: {
        if (!wanted) { rawFocus = undefined; unresolvedFocus = false; focusStreamLost = false; }
        sync();
    }
    Connections {
        target: Config
        function onReadyChanged() { root.sync(); }
        function onReloaded() { root.sync(); }
    }
    Connections {
        target: Config.options.cryod
        function onProtectForegroundChanged() { root.publish(true); }
        function onProtectVisibleChanged() { root.publish(true); }
    }
    // The Hyprland model does not expose transport disconnects. Use this
    // connection's events and lifetime together for recent-app history.
    Socket {
        id: focusEvents
        path: Hyprland.eventSocketPath
        onConnectionStateChanged: {
            if (connected) { focusReconnect.stop(); return; }
            if (!root.owner || !root.wanted) return;
            root.rawFocus = undefined;
            root.focusStreamLost = true;
            root.publish(true);
            focusReconnect.restart();
        }
        onError: {
            if (root.owner && root.wanted) focusReconnect.restart();
        }
        parser: SplitParser {
            onRead: line => {
                const prefix = "activewindowv2>>";
                if (!root.owner || !root.wanted || !focusEvents.connected) return;
                if (!line.startsWith(prefix)) {
                    const separator = line.indexOf(">>");
                    if (separator <= 0) return;
                    const name = line.slice(0, separator);
                    if (!["activewindow", "windowtitle", "windowtitlev2",
                          "openlayer", "closelayer", "screencast"].includes(name))
                        root.historyGap();
                    return;
                }
                const address = root.normalizedAddress(line.slice(prefix.length));
                if (address === root.rawFocus) return;
                root.rawFocus = address;
                root.focusStreamLost = false;
                root.publish(false, address === "");
            }
        }
    }
    Timer {
        id: focusReconnect
        interval: 2000
        onTriggered: { if (root.owner && root.wanted) focusEvents.connected = true; }
    }
    Connections {
        target: HyprlandData
        function onWindowListChanged() { root.publish(); }
        function onMonitorsChanged() { root.publish(); }
        function onWorkspacesChanged() { root.publish(); }
    }
    Process {
        id: fallbackControl
        command: [root.serviceExecutable, "--user", root.fallbackRequested ? "start" : "stop", "cryod-session-fallback.service"]
        onExited: (code, status) => {
            root.fallbackError = code === 0 ? "" : "Standalone fallback is unavailable.";
            if (code === 0) root.fallbackApplied = root.fallbackRequested;
            if (code === 0 && root.fallbackApplied !== root.wanted) fallbackControlTimer.restart();
        }
    }
    Timer {
        id: fallbackControlTimer
        interval: 150
        onTriggered: {
            if (!root.owner || !root.manageFallback || !Config.ready) return;
            if (fallbackControl.running) { restart(); return; }
            root.fallbackRequested = root.wanted;
            fallbackControl.running = true;
        }
    }
    Process {
        id: bridge
        command: [root.bridgeExecutable, "--socket", root.runtimePath + "/session.sock"]
        stdinEnabled: true
        onStarted: { root.lastPayload = ""; root.publish(true); }
        stdout: SplitParser {
            onRead: data => {
                try {
                    const reply = JSON.parse(data);
                    if (reply.resync === true) { root.publish(true); return; }
                    root.receipt = reply;
                    root.wallNow = Date.now();
                    root.error = reply.accepted ? "" : "Waiting for verified window information.";
                    if (reply.accepted && !reply.enabled) offTimeout.stop();
                } catch (_) { root.error = "Session status is unavailable."; }
            }
        }
        onExited: (code, status) => {
            if (root.owner && root.wanted) reconnect.restart();
            else root.offAttempted = true;
        }
    }
    Timer { id: reconnect; interval: 2000; onTriggered: root.sync() }
    Timer {
        id: offTimeout
        interval: 2000
        onTriggered: {
            if (bridge.running && !root.wanted) {
                bridge.running = false;
                root.error = "The session bridge stopped; daemon acknowledgement is unavailable.";
            }
        }
    }
    Timer { interval: 5000; repeat: true; running: root.owner && root.wanted; onTriggered: root.publish(true) }
    Timer { interval: 1000; repeat: true; running: root.enabled; onTriggered: root.wallNow = Date.now() }
    FileView {
        path: root.runtimePath + "/focus.json"
        preload: root.enabled
        watchChanges: root.enabled
        onFileChanged: reload()
        onLoaded: {
            try { root.receipt = JSON.parse(text()); root.wallNow = Date.now(); root.focusFileLoaded(); }
            catch (_) { root.error = "Session status is unavailable."; }
        }
    }
    IpcHandler {
        target: "cryodSession"
        function status(): string {
            return JSON.stringify({enabled:root.enabled, wanted:root.wanted,
                groupLaunches:root.enabled && Config.options.cryod.groupLaunches,
                bridgeRunning:bridge.running, fresh:root.fresh, receipt:root.receipt, error:root.error,
                fallbackError:root.fallbackError});
        }
    }
}
