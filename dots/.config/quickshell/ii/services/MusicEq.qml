pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/music-eq"
    property bool enabled: false
    property bool active: false
    property var config: ({})
    property string message: ""
    property string error: ""
    property string currentSink: ""
    property string currentPreset: ""
    property bool routeMatched: false
    property string activeDeviceId: ""
    property string activeDeviceName: ""
    property bool manualOverride: false
    property int pausedRemainingS: 0
    property var track: ({})
    property var selection: ({})
    property bool canRememberSong: false
    property bool canRememberArtist: false
    property bool songRemembered: false
    property bool artistRemembered: false
    property var devices: []
    property var availableSinks: []
    property var lowLatencyApps: []
    property var runningAudioApps: []
    property var lowLatencyQuantums: []
    property var styles: []
    property var pools: []
    property var musicbrainz: ({})
    readonly property bool busy: action.running

    function refresh() { if (!read.running && !action.running) read.running = true; }
    function run(args) { if (busy) return; error = ""; action.command = [helper].concat(args); action.running = true; }
    function setEnabled(value) { run([value ? "enable" : "disable"]); }
    function setFeature(key, value) { run(["set", key, value ? "true" : "false"]); }
    function setOsuPreset(name) { run(["set-osu-preset", name]); }
    function pauseFor(minutes) { run(["pause", String(minutes)]); }
    function resumeAuto() { run(["resume"]); }
    function applyNow() { run(["apply-now"]); }
    function rememberSong() { run(["remember-song"]); }
    function forgetSong() { run(["forget-song"]); }
    function rememberArtist() { run(["remember-artist"]); }
    function forgetArtist() { run(["forget-artist"]); }
    function addDevice(name, prefix, fallback) { run(["add-device", name, prefix, fallback]); }
    function removeDevice(deviceId) { run(["remove-device", deviceId]); }
    function setDevicePref(deviceId, key, value) { run(["set-device-pref", deviceId, key, String(value)]); }
    function setStylePreset(deviceId, styleName, presetName) { run(["set-style", deviceId, styleName, presetName || ""]); }
    function addLowLatencyApp(appName) { run(["add-low-latency-app", appName]); }
    function removeLowLatencyApp(appName) { run(["remove-low-latency-app", appName]); }
    function clearCache() { run(["clear-cache"]); }

    Process {
        id: read
        running: true
        command: [root.helper, "status"]
        stdout: StdioCollector { id: result }
        onExited: (code, status) => {
            if (code !== 0) { root.error = "Music EQ helper is unavailable"; return; }
            try {
                const s = JSON.parse(result.text);
                root.enabled = !!s.enabled;
                root.active = !!s.running;
                root.config = s.config || {};
                root.message = s.message || "Waiting for playback";
                root.currentSink = s.current_sink || "";
                root.currentPreset = s.current_preset || "";
                root.routeMatched = !!s.route_matched;
                root.activeDeviceId = s.active_device_id || "";
                root.activeDeviceName = s.active_device_name || "";
                root.manualOverride = !!s.manual_override;
                root.pausedRemainingS = s.paused_remaining_s || 0;
                root.track = s.track || {};
                root.selection = s.selection || {};
                root.canRememberSong = !!s.can_remember_song;
                root.canRememberArtist = !!s.can_remember_artist;
                root.songRemembered = !!s.song_remembered;
                root.artistRemembered = !!s.artist_remembered;
                root.devices = s.devices || [];
                root.availableSinks = s.available_sinks || [];
                root.lowLatencyApps = s.low_latency_apps || [];
                root.runningAudioApps = s.running_audio_apps || [];
                root.lowLatencyQuantums = s.low_latency_quantums || [];
                root.styles = s.styles || [];
                root.pools = s.pools || [];
                root.musicbrainz = s.musicbrainz || {};
            } catch (e) { root.error = "Could not read Music EQ status"; }
        }
    }
    Process {
        id: action
        stderr: StdioCollector { id: errors }
        onExited: (code, status) => { root.error = code === 0 ? "" : errors.text.trim(); root.refresh(); }
    }
}
