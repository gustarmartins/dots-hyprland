pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * OS-like hardware-accelerated screen recorder service backed by recordctl.
 */
Singleton {
    id: root

    property string preset: "gaming"
    property string backend: "gsr"
    property string codec: "hevc"
    property string quality: "high"
    property int fps: 60
    property string tune: "performance"
    property string frameRateMode: "vfr"
    property string bitrateMode: "qp"
    property int videoBitrateKbps: 30000
    property bool lowPower: true
    property string pixfmt: "yuv420"
    property string colorRange: "limited"
    property string audioMode: "system"
    property string audioCodec: "opus"
    property string container: "mp4"
    property bool showCursor: true
    property string saveDir: ""

    property bool recording: false
    property string phase: "idle"
    property var lastResult: ({})
    property int barWatchers: 0
    readonly property bool active: phase !== "idle"
    readonly property string actionLabel: phase === "selecting" ? "Cancel region selection"
        : phase === "starting" ? "Starting recorder…" : phase === "stopping" ? "Saving recording…"
        : phase === "recording" ? "Stop and save recording" : "Record a region"
    readonly property string resultLabel: lastResult.outcome === "saved" ? "Saved to " + lastResult.output
        : lastResult.outcome === "failed" ? "Recording failed · " + lastResult.message
        : lastResult.message || ""
    readonly property string commandPath: Quickshell.env("HOME") + "/.local/bin/recordctl"
    readonly property string runtimePath: Quickshell.env("RECORDCTL_RUNTIME_DIR") || Quickshell.env("XDG_RUNTIME_DIR")
    readonly property bool observing: watchers > 0 || barWatchers > 0 || active
    property bool hardwareReady: false
    property int revision: 0
    property bool pendingRefresh: false
    property int pid: 0
    property string activeBackend: ""
    property string activeOutput: ""
    property int elapsedSeconds: 0

    property bool hasGsr: false
    property bool hasKms: false
    property bool hasWfRecorder: false
    property var vaapiCodecs: []
    property string vaapiDriver: ""

    property bool ready: false
    property bool busy: false
    property string error: ""
    property int watchers: 0

    readonly property var presetModes: [
        { value: "gaming", label: "Gaming · Lowest FPS impact" },
        { value: "balanced", label: "Balanced · Crisp & light" },
        { value: "quality", label: "Archival · Max quality (10-bit)" },
        { value: "editing", label: "Editing · Fixed CFR H.264" },
        { value: "custom", label: "Custom" }
    ]

    readonly property var backendModes: [
        { value: "gsr", label: "GPU Screen Recorder (KMS zero-copy)" },
        { value: "wf-vaapi", label: "wf-recorder (Wayland VAAPI)" },
        { value: "wf-cpu", label: "wf-recorder (CPU x264)" }
    ]

    readonly property var codecModes: [
        { value: "hevc", label: "HEVC (H.265)" },
        { value: "hevc_10bit", label: "HEVC 10-bit" },
        { value: "h264", label: "H.264 (AVC)" },
        { value: "av1", label: "AV1" }
    ]

    readonly property var qualityModes: [
        { value: "medium", label: "Medium" },
        { value: "high", label: "High" },
        { value: "very_high", label: "Very high" },
        { value: "ultra", label: "Ultra" }
    ]

    readonly property var fpsModes: [
        { value: 30, label: "30 fps" },
        { value: 60, label: "60 fps" },
        { value: 120, label: "120 fps" },
        { value: 144, label: "144 fps" },
        { value: 0, label: "Monitor native" }
    ]

    readonly property var tuneModes: [
        { value: "performance", label: "Performance" },
        { value: "quality", label: "Quality" }
    ]

    readonly property var frameRateModes: [
        { value: "vfr", label: "VFR (Games/VRR)" },
        { value: "cfr", label: "CFR (Editors)" },
        { value: "content", label: "Content FPS" }
    ]

    readonly property var bitrateModes: [
        { value: "qp", label: "QP (Const. quality)" },
        { value: "vbr", label: "VBR" },
        { value: "cbr", label: "CBR" }
    ]

    readonly property var audioModes: [
        { value: "system", label: "System audio" },
        { value: "system_mic", label: "System + Mic" },
        { value: "mic", label: "Microphone" },
        { value: "none", label: "Muted" }
    ]

    readonly property var audioCodecModes: [
        { value: "opus", label: "Opus" },
        { value: "aac", label: "AAC" },
        { value: "flac", label: "FLAC" }
    ]

    readonly property var containerModes: [
        { value: "mp4", label: "MP4" },
        { value: "mkv", label: "MKV" }
    ]

    readonly property var pixfmtModes: [
        { value: "yuv420", label: "YUV 4:2:0" },
        { value: "yuv444", label: "YUV 4:4:4" }
    ]

    readonly property var colorRangeModes: [
        { value: "limited", label: "Limited" },
        { value: "full", label: "Full" }
    ]

    function formatElapsed(sec) {
        const s = Math.max(0, sec | 0);
        const mins = Math.floor(s / 60);
        const rem = s % 60;
        return (mins < 10 ? "0" : "") + mins + ":" + (rem < 10 ? "0" : "") + rem;
    }

    function accept(text) {
        try {
            const v = JSON.parse(text);
            if (v.error) {
                root.error = v.error;
                return;
            }
            if (typeof v.preset === "string") root.preset = v.preset;
            if (typeof v.backend === "string") root.backend = v.backend;
            if (typeof v.codec === "string") root.codec = v.codec;
            if (typeof v.quality === "string") root.quality = v.quality;
            if (typeof v.fps === "number") root.fps = v.fps;
            if (typeof v.tune === "string") root.tune = v.tune;
            if (typeof v.frameRateMode === "string") root.frameRateMode = v.frameRateMode;
            if (typeof v.bitrateMode === "string") root.bitrateMode = v.bitrateMode;
            if (typeof v.videoBitrateKbps === "number") root.videoBitrateKbps = v.videoBitrateKbps;
            if (typeof v.lowPower === "boolean") root.lowPower = v.lowPower;
            if (typeof v.pixfmt === "string") root.pixfmt = v.pixfmt;
            if (typeof v.colorRange === "string") root.colorRange = v.colorRange;
            if (typeof v.audioMode === "string") root.audioMode = v.audioMode;
            if (typeof v.audioCodec === "string") root.audioCodec = v.audioCodec;
            if (typeof v.container === "string") root.container = v.container;
            if (typeof v.showCursor === "boolean") root.showCursor = v.showCursor;
            if (typeof v.saveDir === "string") root.saveDir = v.saveDir;

            if (typeof v.recording === "boolean") root.recording = v.recording;
            if (typeof v.phase === "string") root.phase = v.phase;
            if (v.lastResult !== undefined) root.lastResult = v.lastResult;
            if (typeof v.pid === "number") root.pid = v.pid;
            if (typeof v.activeBackend === "string") root.activeBackend = v.activeBackend;
            if (typeof v.activeOutput === "string") root.activeOutput = v.activeOutput;
            if (typeof v.elapsedSeconds === "number") root.elapsedSeconds = v.elapsedSeconds;

            if (v.hardware) {
                root.hardwareReady = true;
                root.hasGsr = Boolean(v.hardware.hasGsr);
                root.hasKms = Boolean(v.hardware.hasKms);
                root.hasWfRecorder = Boolean(v.hardware.hasWfRecorder);
                root.vaapiCodecs = v.hardware.vaapiCodecs || [];
                root.vaapiDriver = v.hardware.vaapiDriver || "";
            }
            root.ready = true;
            root.error = "";
        } catch (e) {
            root.error = "Could not read recorder state";
        }
    }

    function refresh() {
        if (readProc.running || root.busy) {
            root.pendingRefresh = true;
            return;
        }
        root.pendingRefresh = false;
        readProc.epoch = root.revision;
        readProc.command = [root.commandPath, "status"].concat(root.watchers > 0 && !root.hardwareReady ? [] : ["--live"]);
        readProc.running = true;
    }

    function runMutation(args) {
        if (root.busy) return;
        root.busy = true;
        root.error = "";
        root.revision++;
        writeProc.command = [root.commandPath].concat(args);
        writeProc.running = true;
    }

    function applyPreset(name) {
        if (name === "custom") return;
        runMutation(["preset", name]);
    }

    function setFlag(flag, value) {
        runMutation(["set", flag, String(value)]);
    }

    function toggleFullscreen(withSound) {
        const args = ["toggle", "--fullscreen"];
        if (withSound !== undefined)
            args.push(withSound ? "--sound" : "--no-sound");
        runMutation(args);
    }

    function stop() {
        if (phase === "stopping") return;
        runMutation(["stop"]);
    }

    function regionButton() {
        if (root.active) {
            root.stop();
            return;
        }
        Quickshell.execDetached([root.commandPath, "toggle", "--pick-region"]);
        afterClick.restart();
    }

    Timer { id: afterClick; interval: 150; onTriggered: root.refresh() }
    FileView {
        path: root.observing && root.runtimePath ? root.runtimePath + "/dots-recorder.json" : ""
        watchChanges: root.observing; printErrors: false
        onFileChanged: afterClick.restart()
    }
    FileView {
        path: root.observing && root.runtimePath ? root.runtimePath + "/dots-recorder-result.json" : ""
        watchChanges: root.observing; printErrors: false
        onFileChanged: afterClick.restart()
    }

    Process {
        id: readProc
        property int epoch: 0
        stdout: StdioCollector { id: readOutput }
        onExited: {
            if (epoch === root.revision && !root.busy) root.accept(readOutput.text);
            if (root.pendingRefresh && !root.busy) Qt.callLater(root.refresh);
        }
    }

    Process {
        id: writeProc
        stdout: StdioCollector { onStreamFinished: root.accept(text) }
        onExited: {
            root.busy = false;
            root.refresh();
        }
    }

    Timer {
        interval: root.active ? 1000 : (root.watchers > 0 ? 3000 : 10000)
        repeat: true
        running: root.observing
        onTriggered: root.refresh()
    }

    onWatchersChanged: if (watchers > 0) refresh()
    onBarWatchersChanged: if (barWatchers > 0) refresh()
    Component.onCompleted: refresh()
}
