import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root
    spacing: 10
    property string selectedDeviceId: ""
    property bool showAddDevice: false
    property bool showStyleMap: false

    Component.onCompleted: MusicEq.refresh()

    readonly property var selectedDevice: {
        const list = MusicEq.devices || [];
        if (list.length === 0) return null;
        if (selectedDeviceId) {
            const match = list.find(d => d.id === selectedDeviceId);
            if (match) return match;
        }
        if (MusicEq.activeDeviceId) {
            const active = list.find(d => d.id === MusicEq.activeDeviceId);
            if (active) return active;
        }
        return list[0];
    }

    readonly property var presetChoicesWithAuto: ["(Auto / catalog default)"].concat(EasyEffects.presets || [])
    readonly property var lowLatencyPresetChoices: [
        "(Default fallback)",
        "(Direct to hardware · skip EasyEffects)",
        "(Bypass EasyEffects · 0 ms)"
    ].concat(EasyEffects.presets || [])
    readonly property var lowLatencyQuantumChoices: [
        { q: 0, label: "App default (adaptive)" },
        { q: 48, label: "48 (1.0 ms @ 48k)" },
        { q: 64, label: "64 (1.3 ms @ 48k)" },
        { q: 96, label: "96 (2.0 ms · USB 1.1 best)" },
        { q: 128, label: "128 (2.7 ms @ 48k)" },
        { q: 144, label: "144 (3.0 ms · USB safe)" },
        { q: 192, label: "192 (4.0 ms)" },
        { q: 256, label: "256 (5.3 ms)" }
    ]
    readonly property var lowLatencyRateChoices: [
        { r: 0, label: "Auto (follow app/sink)" },
        { r: 44100, label: "44.1 kHz" },
        { r: 48000, label: "48 kHz (USB native)" },
        { r: 88200, label: "88.2 kHz" },
        { r: 96000, label: "96 kHz" }
    ]

    readonly property var sinkOptions: {
        const opts = [{ label: "Any audio output (*)", prefix: "*", name: "Default output" }];
        const seen = {};
        for (const s of (MusicEq.availableSinks || [])) {
            const pref = s.prefix || s.name;
            if (!pref || seen[pref]) continue;
            seen[pref] = true;
            opts.push({ label: (s.description || s.name) + " (" + pref + ")", prefix: pref, name: s.description || s.name });
        }
        return opts;
    }

    readonly property var poolOptions: {
        const dev = root.selectedDevice;
        const base = (MusicEq.pools || []).map(p => ({ id: p.id, label: p.label }));
        if (dev && dev.collections) {
            for (const c of dev.collections) {
                base.push({ id: "collection:" + c, label: "Collection · " + c });
            }
        }
        return base;
    }

    readonly property var modeKeys: {
        const dev = root.selectedDevice;
        if (!dev || !dev.mode_labels) return [];
        return Object.keys(dev.mode_labels);
    }

    RowLayout {
        Layout.fillWidth: true
        StyledText { Layout.fillWidth: true; text: "Automatic music EQ"; font.pixelSize: 20; font.weight: Font.Medium }
        SettingsSwitch {
            objectName: "musicEqMaster"
            checked: MusicEq.enabled
            enabled: !MusicEq.busy
            Accessible.name: "Automatic music EQ"
            onToggled: MusicEq.setEnabled(checked)
        }
    }

    StyledText {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        font.pixelSize: 12
        color: Appearance.m3colors.m3onSurfaceVariant
        text: "Matches EasyEffects presets per audio output and song using local rules, MusicBrainz recording tags (cached offline), and style fallbacks. Manual preset picks stay active until the next song. Turning this off stops the watcher and restores your previous preset."
    }

    ColumnLayout {
        objectName: "musicEqSettings"
        visible: MusicEq.enabled
        Layout.fillWidth: true
        spacing: 10

        // --- Live Status Card ---
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: statusCol.implicitHeight + 24
            radius: 14
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: 1
            border.color: Appearance.m3colors.m3outlineVariant

            ColumnLayout {
                id: statusCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 6

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.weight: Font.Medium
                    text: MusicEq.active ? MusicEq.message : "Service stopped — enable again to resume"
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.pixelSize: 12
                    color: Appearance.m3colors.m3onSurfaceVariant
                    text: {
                        const parts = [];
                        const devLabel = MusicEq.activeDeviceName || (MusicEq.routeMatched ? "Default output" : "Unmapped output");
                        parts.push("Output: " + devLabel);
                        if (MusicEq.currentPreset) parts.push("Preset: " + MusicEq.currentPreset);
                        return parts.join("  ·  ");
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: !!(MusicEq.track && (MusicEq.track.title || (MusicEq.track.artists && MusicEq.track.artists.length > 0)))
                    wrapMode: Text.WordWrap
                    font.pixelSize: 12
                    color: Appearance.m3colors.m3onSurfaceVariant
                    text: {
                        const artists = (MusicEq.track && MusicEq.track.artists) ? MusicEq.track.artists.join(", ") : "";
                        const title = (MusicEq.track && MusicEq.track.title) ? MusicEq.track.title : "";
                        const why = (MusicEq.selection && MusicEq.selection.reason) ? ("  ·  " + MusicEq.selection.reason) : "";
                        return "Now playing: " + (artists ? artists + " — " : "") + title + why;
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.pixelSize: 11
                    color: Appearance.m3colors.m3onSurfaceVariant
                    text: {
                        const onlineOn = MusicEq.config["online_lookup"] !== false;
                        const mb = MusicEq.musicbrainz || {};
                        if (!onlineOn) return "Online lookup: Off (local rules & cached tags only)";
                        const cached = mb.cached_entries || 0;
                        return "MusicBrainz: " + (mb.last_status || "Ready") + " (" + cached + " cached · offline fallback active)";
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    SettingsButton {
                        visible: MusicEq.pausedRemainingS > 0
                        text: "Resume AutoEQ"
                        enabled: !MusicEq.busy
                        onClicked: MusicEq.resumeAuto()
                    }
                    SettingsButton {
                        visible: MusicEq.pausedRemainingS <= 0 && MusicEq.manualOverride
                        text: "Resume on this song"
                        enabled: !MusicEq.busy
                        onClicked: MusicEq.applyNow()
                    }
                    SettingsButton {
                        visible: MusicEq.pausedRemainingS <= 0
                        text: "Pause " + (MusicEq.config["pause_minutes"] || 30) + " min"
                        enabled: !MusicEq.busy
                        onClicked: MusicEq.pauseFor(MusicEq.config["pause_minutes"] || 30)
                    }
                    SettingsButton {
                        visible: MusicEq.canRememberSong
                        text: MusicEq.songRemembered ? "Forget song choice" : "Remember for song"
                        enabled: !MusicEq.busy
                        onClicked: MusicEq.songRemembered ? MusicEq.forgetSong() : MusicEq.rememberSong()
                    }
                    SettingsButton {
                        visible: MusicEq.canRememberArtist
                        text: MusicEq.artistRemembered ? "Forget artist choice" : "Remember for artist"
                        enabled: !MusicEq.busy
                        onClicked: MusicEq.artistRemembered ? MusicEq.forgetArtist() : MusicEq.rememberArtist()
                    }
                    SettingsButton {
                        text: "Refresh"
                        enabled: !MusicEq.busy
                        onClicked: MusicEq.refresh()
                    }
                }
            }
        }

        // --- Modular Output Devices & Preset Profiles ---
        StyledText { text: "Output profiles & preset mapping"; font.pixelSize: 15; font.weight: Font.Medium }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            SettingsComboBox {
                id: deviceCombo
                Layout.fillWidth: true
                model: MusicEq.devices
                textRole: "name"
                valueRole: "id"
                currentIndex: {
                    const list = MusicEq.devices || [];
                    if (!root.selectedDevice) return -1;
                    return list.findIndex(d => d.id === root.selectedDevice.id);
                }
                displayText: currentIndex < 0 ? "No output profile configured yet" : currentText
                enabled: !MusicEq.busy && (MusicEq.devices || []).length > 0
                Accessible.name: "Audio output profile"
                onActivated: index => {
                    const dev = MusicEq.devices[index];
                    if (dev) root.selectedDeviceId = dev.id;
                }
            }
            SettingsButton {
                text: root.showAddDevice ? "Cancel" : "+ Add output"
                enabled: !MusicEq.busy
                onClicked: root.showAddDevice = !root.showAddDevice
            }
            SettingsButton {
                visible: !!root.selectedDevice
                text: "Remove"
                enabled: !MusicEq.busy
                onClicked: {
                    const id = root.selectedDevice.id;
                    root.selectedDeviceId = "";
                    MusicEq.removeDevice(id);
                }
            }
        }

        // --- Inline Add Device Builder (for any user's own headphones/speakers & preset list) ---
        Rectangle {
            visible: root.showAddDevice || (MusicEq.devices || []).length === 0
            Layout.fillWidth: true
            implicitHeight: addDevCol.implicitHeight + 24
            radius: 12
            color: Appearance.m3colors.m3surfaceContainer
            border.width: 1
            border.color: Appearance.m3colors.m3outlineVariant

            ColumnLayout {
                id: addDevCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                StyledText {
                    Layout.fillWidth: true
                    font.weight: Font.Medium
                    text: "Add an audio output profile"
                }
                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.pixelSize: 12
                    color: Appearance.m3colors.m3onSurfaceVariant
                    text: "Start with your own EasyEffects presets: pick an audio sink (or Any output), choose your Daily baseline preset, then optionally map styles below."
                }
                RowLayout {
                    Layout.fillWidth: true
                    StyledText { text: "Audio sink"; Layout.preferredWidth: 110 }
                    SettingsComboBox {
                        id: newSinkCombo
                        Layout.fillWidth: true
                        model: root.sinkOptions
                        textRole: "label"
                        currentIndex: 0
                        onActivated: index => {
                            const item = root.sinkOptions[index];
                            if (item && !newDevName.text.trim()) newDevName.text = item.name;
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    StyledText { text: "Profile name"; Layout.preferredWidth: 110 }
                    SettingsField {
                        id: newDevName
                        Layout.fillWidth: true
                        placeholderText: "e.g. Studio Headphones"
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    StyledText { text: "Daily baseline"; Layout.preferredWidth: 110 }
                    SettingsComboBox {
                        id: newDevFallback
                        Layout.fillWidth: true
                        model: EasyEffects.presets
                        currentIndex: EasyEffects.presets.indexOf(EasyEffects.preset)
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    SettingsButton {
                        text: "Create profile"
                        enabled: !MusicEq.busy && newDevFallback.currentIndex >= 0
                        onClicked: {
                            const sink = root.sinkOptions[Math.max(0, newSinkCombo.currentIndex)] || root.sinkOptions[0];
                            const name = newDevName.text.trim() || sink.name || "My Audio Output";
                            MusicEq.addDevice(name, sink.prefix, newDevFallback.currentText);
                            newDevName.text = "";
                            root.showAddDevice = false;
                        }
                    }
                }
            }
        }

        // --- Selected Device Configuration ---
        ColumnLayout {
            visible: !!root.selectedDevice
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                StyledText { text: "Daily baseline"; Layout.preferredWidth: 120 }
                SettingsComboBox {
                    Layout.fillWidth: true
                    model: EasyEffects.presets
                    currentIndex: root.selectedDevice ? EasyEffects.presets.indexOf(root.selectedDevice.fallback || "") : -1
                    enabled: EasyEffects.available && !MusicEq.busy
                    Accessible.name: "Daily baseline preset"
                    onActivated: index => {
                        if (root.selectedDevice)
                            MusicEq.setDevicePref(root.selectedDevice.id, "fallback", EasyEffects.presets[index]);
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                StyledText { text: "Eden / Eglantine EQ"; Layout.preferredWidth: 120 }
                SettingsComboBox {
                    Layout.fillWidth: true
                    model: ["(Off)"].concat(EasyEffects.presets || [])
                    currentIndex: Math.max(0, model.indexOf(root.selectedDevice?.emulator_preset || ""))
                    enabled: EasyEffects.available && !MusicEq.busy
                    Accessible.name: "Emulator preset for this output and headset mode"
                    onActivated: index => {
                        if (root.selectedDevice)
                            MusicEq.setDevicePref(root.selectedDevice.id, "emulator_preset", index > 0 ? model[index] : "");
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                StyledText { text: "Low-latency EQ"; Layout.preferredWidth: 120 }
                SettingsComboBox {
                    Layout.fillWidth: true
                    model: root.lowLatencyPresetChoices
                    currentIndex: {
                        const cur = (root.selectedDevice && root.selectedDevice.low_latency_preset) || "";
                        if (!cur) return 0;
                        if (cur === "__direct__") return 1;
                        if (cur === "__bypass__") return 2;
                        const idx = root.lowLatencyPresetChoices.indexOf(cur);
                        return idx >= 0 ? idx : 0;
                    }
                    enabled: EasyEffects.available && !MusicEq.busy
                    Accessible.name: "Low-latency EQ preset for this device"
                    onActivated: index => {
                        if (!root.selectedDevice) return;
                        const val = index === 0 ? "" : (index === 1 ? "__direct__" : (index === 2 ? "__bypass__" : root.lowLatencyPresetChoices[index]));
                        MusicEq.setDevicePref(root.selectedDevice.id, "low_latency_preset", val);
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                StyledText { text: "Low-latency quantum"; Layout.preferredWidth: 120 }
                SettingsComboBox {
                    Layout.fillWidth: true
                    model: root.lowLatencyQuantumChoices
                    textRole: "label"
                    currentIndex: {
                        const cur = (root.selectedDevice && root.selectedDevice.low_latency_quantum) || 0;
                        const idx = root.lowLatencyQuantumChoices.findIndex(x => x.q === cur);
                        return idx >= 0 ? idx : 0;
                    }
                    enabled: !MusicEq.busy
                    Accessible.name: "PipeWire quantum during low-latency apps"
                    onActivated: index => {
                        const item = root.lowLatencyQuantumChoices[index];
                        if (item && root.selectedDevice)
                            MusicEq.setDevicePref(root.selectedDevice.id, "low_latency_quantum", item.q);
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                StyledText { text: "Low-latency rate"; Layout.preferredWidth: 120 }
                SettingsComboBox {
                    Layout.fillWidth: true
                    model: root.lowLatencyRateChoices
                    textRole: "label"
                    currentIndex: {
                        const cur = (root.selectedDevice && root.selectedDevice.low_latency_rate) || 0;
                        const idx = root.lowLatencyRateChoices.findIndex(x => x.r === cur);
                        return idx >= 0 ? idx : 0;
                    }
                    enabled: !MusicEq.busy
                    Accessible.name: "PipeWire sample rate during low-latency apps"
                    onActivated: index => {
                        const item = root.lowLatencyRateChoices[index];
                        if (item && root.selectedDevice)
                            MusicEq.setDevicePref(root.selectedDevice.id, "low_latency_rate", item.r);
                    }
                }
            }

            // Optional mode selector (e.g. ANC ON / ANC OFF when the device profile defines modes)
            RowLayout {
                visible: root.modeKeys.length > 0
                Layout.fillWidth: true
                StyledText { text: "Headset mode"; Layout.preferredWidth: 120 }
                Repeater {
                    model: root.modeKeys
                    delegate: SettingsButton {
                        required property string modelData
                        readonly property bool isSelected: root.selectedDevice && root.selectedDevice.mode === modelData
                        text: (root.selectedDevice && root.selectedDevice.mode_labels ? root.selectedDevice.mode_labels[modelData] : modelData) + (isSelected ? " ✓" : "")
                        enabled: !MusicEq.busy
                        onClicked: MusicEq.setDevicePref(root.selectedDevice.id, "mode", modelData)
                    }
                }
            }

            // Preset pool selector (shown when device has a rich catalog)
            RowLayout {
                visible: !!(root.selectedDevice && root.selectedDevice.has_catalog)
                Layout.fillWidth: true
                StyledText { text: "Preset pool"; Layout.preferredWidth: 120 }
                SettingsComboBox {
                    Layout.fillWidth: true
                    model: root.poolOptions
                    textRole: "label"
                    currentIndex: {
                        const pool = (root.selectedDevice && root.selectedDevice.pool) || "smart";
                        const idx = root.poolOptions.findIndex(p => p.id === pool);
                        return idx >= 0 ? idx : 0;
                    }
                    enabled: !MusicEq.busy
                    Accessible.name: "Preset selection pool"
                    onActivated: index => {
                        const item = root.poolOptions[index];
                        if (item && root.selectedDevice)
                            MusicEq.setDevicePref(root.selectedDevice.id, "pool", item.id);
                    }
                }
            }

            RowLayout {
                visible: !!(root.selectedDevice && root.selectedDevice.has_catalog && root.selectedDevice.pool && root.selectedDevice.pool !== "smart")
                Layout.fillWidth: true
                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: "Prefer this pool (allow fallback to the rest of the library when no match exists)"
                }
                SettingsSwitch {
                    checked: !!(root.selectedDevice && root.selectedDevice.pool_prefer)
                    enabled: !MusicEq.busy
                    onToggled: MusicEq.setDevicePref(root.selectedDevice.id, "pool_prefer", checked ? "true" : "false")
                }
            }

            // Collapsible modular 11-style mapper
            SettingsButton {
                text: (root.showStyleMap ? "Hide" : "Customize") + " presets by music style (" + (MusicEq.styles || []).length + " styles)"
                onClicked: root.showStyleMap = !root.showStyleMap
            }

            ColumnLayout {
                visible: root.showStyleMap
                Layout.fillWidth: true
                spacing: 6

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.pixelSize: 12
                    color: Appearance.m3colors.m3onSurfaceVariant
                    text: "Assign any of your EasyEffects presets to a musical style. Leave as (Auto / catalog default) to use your catalog or Daily baseline."
                }

                Repeater {
                    model: MusicEq.styles || []
                    delegate: RowLayout {
                        required property string modelData
                        Layout.fillWidth: true
                        StyledText { text: modelData; Layout.preferredWidth: 110; font.pixelSize: 13 }
                        SettingsComboBox {
                            Layout.fillWidth: true
                            model: root.presetChoicesWithAuto
                            currentIndex: {
                                const map = (root.selectedDevice && root.selectedDevice.style_presets) || {};
                                const cur = map[modelData] || "";
                                if (!cur) return 0;
                                const idx = root.presetChoicesWithAuto.indexOf(cur);
                                return idx >= 0 ? idx : 0;
                            }
                            enabled: EasyEffects.available && !MusicEq.busy
                            Accessible.name: modelData + " style preset"
                            onActivated: index => {
                                if (!root.selectedDevice) return;
                                const chosen = index === 0 ? "" : root.presetChoicesWithAuto[index];
                                MusicEq.setStylePreset(root.selectedDevice.id, modelData, chosen);
                            }
                        }
                    }
                }
            }
        }

        // --- Sources & Online Matching ---
        StyledText { text: "Sources & matching"; font.pixelSize: 15; font.weight: Font.Medium }

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText { text: "Auto-switch on output change"; font.pixelSize: 13 }
                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.pixelSize: 11
                    color: Appearance.m3colors.m3onSurfaceVariant
                    text: "Applies each output profile's Daily baseline whenever you switch headphones or speakers (covers games, browsers & all apps unless manually overridden)."
                }
            }
            SettingsSwitch {
                checked: MusicEq.config["device_baseline"] !== false
                enabled: !MusicEq.busy
                Accessible.name: "Auto-switch on output change"
                onToggled: MusicEq.setFeature("device_baseline", checked)
            }
        }

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText { text: "Online MusicBrainz recording lookup"; font.pixelSize: 13 }
                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.pixelSize: 11
                    color: Appearance.m3colors.m3onSurfaceVariant
                    text: "Looks up song genre tags in the background (30-day local cache, automatic offline fallback). No Gemini/AI background calls."
                }
            }
            SettingsSwitch {
                checked: MusicEq.config["online_lookup"] !== false
                enabled: !MusicEq.busy
                Accessible.name: "Online MusicBrainz lookup"
                onToggled: MusicEq.setFeature("online_lookup", checked)
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: [
                    { key: "spotify", label: "Spotify" },
                    { key: "jukebox", label: "Jukebox" },
                    { key: "mpv", label: "MPV player" },
                    { key: "osu", label: "Low-latency apps" },
                    { key: "artists", label: "Artist fallbacks" },
                    { key: "genres", label: "Genre fallbacks" }
                ]
                delegate: SettingsButton {
                    required property var modelData
                    text: modelData.label + (MusicEq.config[modelData.key] !== false ? ": On" : ": Off")
                    enabled: !MusicEq.busy
                    onClicked: MusicEq.setFeature(modelData.key, MusicEq.config[modelData.key] === false)
                }
            }
            SettingsButton {
                text: "Clear tag cache"
                enabled: !MusicEq.busy
                onClicked: MusicEq.clearCache()
            }
        }

        // --- Modular Low-Latency App Policy ---
        ColumnLayout {
            visible: MusicEq.config["osu"] !== false
            Layout.fillWidth: true
            spacing: 6

            StyledText { text: "Low-latency app policy"; font.pixelSize: 14; font.weight: Font.Medium }
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pixelSize: 11
                color: Appearance.m3colors.m3onSurfaceVariant
                text: "When any app below outputs audio, applies this device's zero-lookahead Low-latency EQ (or bypass) and optional PipeWire quantum, then restores automatically on exit."
            }

            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: MusicEq.lowLatencyApps || []
                    delegate: SettingsButton {
                        required property string modelData
                        text: modelData + " ×"
                        enabled: !MusicEq.busy
                        onClicked: MusicEq.removeLowLatencyApp(modelData)
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                SettingsField {
                    id: newLlAppField
                    Layout.fillWidth: true
                    placeholderText: "Add app name or binary (e.g. osu!, cs2, reaper)"
                }
                SettingsButton {
                    text: "+ Add app"
                    enabled: !MusicEq.busy && newLlAppField.text.trim().length > 0
                    onClicked: {
                        MusicEq.addLowLatencyApp(newLlAppField.text.trim());
                        newLlAppField.text = "";
                    }
                }
            }

            Flow {
                readonly property var unlistedApps: {
                    const rules = (MusicEq.lowLatencyApps || []).map(x => String(x).toLowerCase()).filter(Boolean);
                    return (MusicEq.runningAudioApps || []).filter(app => {
                        const a = String(app).toLowerCase();
                        return !rules.some(tok => a.includes(tok));
                    });
                }
                visible: unlistedApps.length > 0
                Layout.fillWidth: true
                spacing: 6
                StyledText {
                    text: "Active audio apps (not in list):"
                    font.pixelSize: 11
                    color: Appearance.m3colors.m3onSurfaceVariant
                }
                Repeater {
                    model: parent.unlistedApps
                    delegate: SettingsButton {
                        required property string modelData
                        text: "+ " + modelData
                        enabled: !MusicEq.busy
                        onClicked: MusicEq.addLowLatencyApp(modelData)
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                StyledText { text: "Default low-latency preset:"; font.pixelSize: 12; color: Appearance.m3colors.m3onSurfaceVariant }
                SettingsComboBox {
                    id: osuPresets
                    Layout.fillWidth: true
                    model: EasyEffects.presets
                    currentIndex: EasyEffects.presets.indexOf(MusicEq.config["osu_preset"] || "astra-osu")
                    enabled: EasyEffects.available && !EasyEffects.busy && !MusicEq.busy
                    Accessible.name: "Default low-latency EQ preset"
                    onActivated: MusicEq.setOsuPreset(currentText)
                }
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        text: MusicEq.error
        visible: text.length > 0
        wrapMode: Text.WordWrap
        color: Appearance.m3colors.m3error
    }
}
