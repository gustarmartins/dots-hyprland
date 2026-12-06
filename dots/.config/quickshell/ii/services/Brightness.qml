pragma Singleton
pragma ComponentBehavior: Bound

// From https://github.com/caelestia-dots/shell with modifications.
// License: GPLv3

import qs.modules.common
import qs.modules.common.functions
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick

/**
 * For managing brightness of monitors. Supports both brightnessctl and ddcutil.
 */
Singleton {
    id: root
    signal brightnessChanged()

    property var ddcMonitors: []
    readonly property list<BrightnessMonitor> monitors: Array.from(monitorInstances.instances)
    Variants {
        id: monitorInstances
        model: Quickshell.screens
        BrightnessMonitor {
            required property ShellScreen modelData
            screen: modelData
        }
    }

    function getMonitorForScreen(screen: ShellScreen): var {
        return screen ? (monitors.find(m => m.screen === screen) ?? null) : null;
    }

    function increaseBrightness(): void {
        const focusedName = Hyprland.focusedMonitor?.name;
        const monitor = monitors.find(m => m.screen && focusedName === m.screen.name);
        if (monitor)
            monitor.setBrightness(monitor.brightness + 0.05);
    }

    function decreaseBrightness(): void {
        const focusedName = Hyprland.focusedMonitor?.name;
        const monitor = monitors.find(m => m.screen && focusedName === m.screen.name);
        if (monitor && monitor.brightness > 0) 
            monitor.setBrightness(monitor.brightness - 0.05);
        // Do not use a global CTM/gamma transform as a fake backlight.  It
        // affects every output, survives physical hotplug in confusing ways,
        // and makes slider drags trigger full-display color commits.
    }

    reloadableId: "brightness"

    property bool detectPending: false
    onMonitorsChanged: {
        detectPending = true;
        Qt.callLater(detectMonitors);
    }

    function detectMonitors() {
        if (!detectPending || ddcProc.running) return;
        detectPending = false;
        ddcMonitors = [];
        ddcProc.running = true;
    }

    function initializeMonitor(i: int): void {
        if (i >= monitors.length)
            return;
        monitors[i].initialize();
    }

    Process {
        id: ddcProc

        command: ["ddcutil", "detect", "--brief"]
        stdout: SplitParser {
            splitMarker: "\n\n"
            onRead: data => {
                if (data.startsWith("Display ")) {
                    const lines = data.split("\n").map(l => l.trim());
                    const connector = lines.find(l => l.startsWith("DRM connector:"))?.match(/card\d+-(.+)$/);
                    const bus = lines.find(l => l.startsWith("I2C bus:"))?.match(/\/dev\/i2c-(\d+)$/);
                    if (connector && bus)
                        root.ddcMonitors.push({name: connector[1], busNum: bus[1]});
                }
            }
        }
        onExited: {
            if (root.detectPending) Qt.callLater(root.detectMonitors);
            else root.initializeMonitor(0);
        }
    }

    Process {
        id: setProc
    }

    component BrightnessMonitor: QtObject {
        id: monitor

        required property ShellScreen screen
        property bool isDdc
        property string busNum
        property string backlightDevice
        property int rawMaxBrightness: 100
        property real brightness
        property real brightnessMultiplier: 1.0
        property real multipliedBrightness: Math.max(0, Math.min(1, brightness * (Config.options.light.antiFlashbang.enable ? brightnessMultiplier : 1)))
        property bool ready: false
        property bool animateChanges: !monitor.isDdc

        onBrightnessChanged: {
            if (!monitor.ready) return;
            root.brightnessChanged();
        }

        Behavior on multipliedBrightness {
            enabled: monitor.ready && monitor.animateChanges
            NumberAnimation {
                duration: 200
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveEffects
            }
        }
        onMultipliedBrightnessChanged: {
            if (monitor.ready) setTimer.restart();
        }

        function initialize() {
            const index = root.monitors.indexOf(monitor);
            if (!screen || index < 0) return;
            const match = root.ddcMonitors.find(m => m.name === screen.name && !root.monitors.slice(0, index).some(mon => mon.busNum === m.busNum));
            if (ready && isDdc && match && busNum === match.busNum) {
                root.initializeMonitor(index + 1);
                return;
            }
            setTimer.stop();
            monitor.ready = false;
            isDdc = !!match;
            busNum = match?.busNum ?? "";
            backlightDevice = "";
            initProc.command = isDdc
                ? ["ddcutil", "-b", busNum, "getvcp", "10", "--brief"]
                : ["python3", Quickshell.shellPath("scripts/backlight-info.py"), screen.name,
                   ...Quickshell.screens.map(s => s.name)];
            initProc.running = true;
        }

        readonly property Process initProc: Process {
            stdout: SplitParser {
                onRead: data => {
                    const fields = data.trim().split(/\s+/);
                    if (monitor.isDdc ? fields.length !== 5 || fields[0] !== "VCP"
                                      : fields.length !== 4 || fields[0] !== "BACKLIGHT") return;
                    const current = Number(fields[fields.length - 2]);
                    const maximum = Number(fields[fields.length - 1]);
                    if (!Number.isInteger(maximum) || maximum <= 0 || !Number.isInteger(current) || current < 0 || current > maximum) return;
                    if (!monitor.isDdc) monitor.backlightDevice = fields[1];
                    monitor.rawMaxBrightness = maximum;
                    monitor.brightness = current / maximum;
                    monitor.ready = true;
                }
            }
            onExited: (exitCode, exitStatus) => {
                const index = root.monitors.indexOf(monitor);
                if (index >= 0) root.initializeMonitor(index + 1);
            }
        }

        // We need a delay for DDC monitors because they can be quite slow and might act weird with rapid changes
        property var setTimer: Timer {
            id: setTimer
            interval: monitor.isDdc ? 300 : 0
            onTriggered: {
                syncBrightness();
            }
        }

        function syncBrightness() {
            if (!ready || !screen || !Number.isFinite(multipliedBrightness)) return;
            const brightnessValue = Math.max(monitor.multipliedBrightness, 0);
            if (isDdc) {
                const rawValueRounded = Math.max(Math.floor(brightnessValue * monitor.rawMaxBrightness), 1);
                setProc.exec(["ddcutil", "-b", busNum, "setvcp", "10", rawValueRounded]);
            } else if (backlightDevice) {
                const valuePercentNumber = Math.floor(brightnessValue * 100);
                let valuePercent = `${valuePercentNumber}%`;
                if (valuePercentNumber == 0) valuePercent = "1"; // Prevent fully black
                setProc.exec(["brightnessctl", "--class", "backlight", "--device", backlightDevice, "s", valuePercent, "--quiet"]);
            }
        }

        function setBrightness(value: real): void {
            if (!ready || !screen || !Number.isFinite(value)) return;
            value = Math.max(0, Math.min(1, value));
            monitor.brightness = value;
        }

        function setBrightnessMultiplier(value: real): void {
            if (Number.isFinite(value)) monitor.brightnessMultiplier = value;
        }
    }

    // Anti-flashbang
    property int workspaceAnimationDelay: 500
    property int contentSwitchDelay: 30
    property string screenshotDir: "/tmp/quickshell/brightness/antiflashbang"
    function brightnessMultiplierForLightness(x: real): real {
        // I hand picked some values and fitted an exponential curve for this
        // 6.600135 + 216.360356 * e^(-0.0811129189x)
        // Division by 100 is to normalize to [0, 1]
        return (6.600135 + 216.360356 * Math.pow(Math.E, -0.0811129189 * x)) / 100.0;
    }
    Variants {
        model: Quickshell.screens
        Scope {
            id: screenScope
            required property var modelData
            property string screenName: modelData?.name ?? ""
            property string screenshotPath: `${root.screenshotDir}/screenshot-${screenName}.png`
            Connections {
                enabled: Config.options.light.antiFlashbang.enable && Appearance.m3colors.darkmode
                target: Hyprland
                function onRawEvent(event) {
                    if (["activewindowv2", "windowtitlev2"].includes(event.name)) {
                        screenshotTimer.interval = root.contentSwitchDelay;
                        screenshotTimer.restart();
                    } else if (["workspacev2"].includes(event.name)) {
                        screenshotTimer.interval = root.workspaceAnimationDelay;
                        screenshotTimer.restart();
                    }
                }
            }

            Timer {
                id: screenshotTimer
                interval: 700 // This is what I have for a Hyprland ws anim
                onTriggered: {
                    screenshotProc.running = false;
                    screenshotProc.running = true;
                }
            }

            Process {
                id: screenshotProc
                command: ["bash", "-c",
                    `mkdir -p '${StringUtils.shellSingleQuoteEscape(root.screenshotDir)}'`
                    + ` && grim -o '${StringUtils.shellSingleQuoteEscape(screenScope.screenName)}' -`
                    + ` | magick png:- -colorspace Gray -format "%[fx:mean*100]" info:`
                ]
                stdout: StdioCollector {
                    id: lightnessCollector
                    onStreamFinished: {
                        Quickshell.execDetached(["rm", screenScope.screenshotPath]); // Cleanup
                        const lightness = lightnessCollector.text
                        const newMultiplier = root.brightnessMultiplierForLightness(parseFloat(lightness))
                        Brightness.getMonitorForScreen(screenScope.modelData)?.setBrightnessMultiplier(newMultiplier)
                    }
                }
            }
        }
    }

    // External trigger points

    IpcHandler {
        target: "brightness"

        function increment() {
            onPressed: root.increaseBrightness()
        }

        function decrement() {
            onPressed: root.decreaseBrightness()
        }
    }

    GlobalShortcut {
        name: "brightnessIncrease"
        description: "Increase brightness"
        onPressed: root.increaseBrightness()
    }

    GlobalShortcut {
        name: "brightnessDecrease"
        description: "Decrease brightness"
        onPressed: root.decreaseBrightness()
    }
}
