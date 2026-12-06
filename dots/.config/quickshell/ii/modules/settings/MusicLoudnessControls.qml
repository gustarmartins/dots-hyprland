import QtQuick
import "SettingsCatalog.js" as Catalog
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    spacing: 10
    Component.onCompleted: MusicLoudness.refresh()
    RowLayout {
        Layout.fillWidth: true
        StyledText { Layout.fillWidth: true; text: "Music loudness"; font.pixelSize: 20; font.weight: Font.Medium }
        SettingsSwitch {
            objectName: "musicLoudnessMaster"
            checked: MusicLoudness.enabled
            Accessible.name: "Music loudness controls"
            onToggled: MusicLoudness.setEnabled(checked)
        }
    }
    StyledText { Layout.fillWidth: true; text: "Pick one app, then use − / + below Eden boost. Extra gain applies only to that app before your existing effects. EQ, mid/side and limiter settings stay intact. Switching apps or turning this off removes the extra gain."; wrapMode: Text.WordWrap }
    ColumnLayout {
        objectName: "musicLoudnessSettings"
        visible: MusicLoudness.enabled
        Layout.fillWidth: true
        SettingsCheckBox {
            objectName: "musicLoudnessEdenDefault"
            text: "Start Eden and Eglantine unmuted at +12 dB"
            checked: MusicLoudness.edenDefault
            enabled: !MusicLoudness.busy
            onToggled: MusicLoudness.setEdenDefault(checked)
        }
        RowLayout {
            Layout.fillWidth: true
            StyledText { text: "App to adjust" }
            SettingsComboBox {
                objectName: "musicLoudnessSettingsApp"
                palette.text: Appearance.m3colors.m3onSurface
                palette.buttonText: Appearance.m3colors.m3onSurface
                Layout.fillWidth: true
                model: MusicLoudness.apps
                textRole: "name"
                valueRole: "id"
                currentIndex: MusicLoudness.apps.findIndex(app => app.id === MusicLoudness.selectedApp)
                displayText: currentIndex < 0 ? "Start playback to list an app" : currentText
                enabled: !MusicLoudness.busy
                onActivated: index => MusicLoudness.selectApp(MusicLoudness.apps[index].id)
                Accessible.name: "App to adjust"
            }
            SettingsButton { text: "Refresh"; palette.buttonText: Appearance.m3colors.m3onSurface; onClicked: MusicLoudness.refresh() }
        }
        StyledText { Layout.fillWidth: true; text: "Firefox, browsers and other apps appear after opening an audio stream. The selection covers that app’s audio streams, including browser tabs. Without song metadata, Reset or switching apps ends the adjustment; it also ends when those streams close."; wrapMode: Text.WordWrap; font.pixelSize: 12 }
        RowLayout {
            Layout.fillWidth: true
            StyledText { Layout.fillWidth: true; text: "Keep boost when changing presets for this song"; wrapMode: Text.WordWrap }
            SettingsSwitch { checked: MusicLoudness.followPresets; enabled: !MusicLoudness.busy; onToggled: MusicLoudness.setFollowPresets(checked) }
        }
        RowLayout {
            Layout.fillWidth: true
            StyledText { Layout.fillWidth: true; text: "Button step" }
            SettingsComboBox {
                objectName: "musicLoudnessStep"
                Layout.preferredWidth: 110
                palette.text: Appearance.m3colors.m3onSurface
                palette.buttonText: Appearance.m3colors.m3onSurface
                model: ["0.5 dB", "1 dB", "2 dB"]
                currentIndex: [0.5, 1, 2].indexOf(MusicLoudness.stepDb)
                enabled: !MusicLoudness.busy
                onActivated: index => MusicLoudness.setStep([0.5, 1, 2][index])
                Accessible.name: "Loudness button step"
            }
        }
        RowLayout {
            Layout.fillWidth: true
            StyledText {
                objectName: "musicLoudnessTargetLabel"
                Layout.fillWidth: true
                text: MusicLoudness.outputDeviceName ? ("Target loudness · " + MusicLoudness.outputDeviceName) : "Target loudness (LUFS)"
                wrapMode: Text.WordWrap
            }
            TextField {
                id: target
                objectName: "musicLoudnessTarget"
                Layout.preferredWidth: 86
                text: String(MusicLoudness.targetLufs)
                validator: DoubleValidator { bottom: -30; top: -8; decimals: 1 }
                color: Appearance.m3colors.m3onSurface
                background: Rectangle { radius: 8; color: Appearance.m3colors.m3surfaceContainerHigh; border.color: target.activeFocus ? Appearance.m3colors.m3primary : Appearance.m3colors.m3outlineVariant }
                Accessible.name: "Loudness matching target in LUFS"
            }
            SettingsButton { text: "Save"; palette.buttonText: Appearance.m3colors.m3onSurface; enabled: target.acceptableInput && !MusicLoudness.busy; onClicked: MusicLoudness.setTarget(Number.fromLocaleString(Qt.locale(), target.text)) }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: [
                    { id: "quiet", label: "Quiet (−20)", lufs: -20 },
                    { id: "relaxed", label: "Relaxed (−18)", lufs: -18 },
                    { id: "balanced", label: "Balanced (−16)", lufs: -16 },
                    { id: "loud", label: "Loud (−14)", lufs: -14 }
                ]
                delegate: SettingsButton {
                    required property var modelData
                    objectName: "musicLoudnessPreset_" + modelData.id
                    text: modelData.label
                    implicitHeight: 34
                    leftPadding: 12
                    rightPadding: 12
                    prominent: Math.abs(MusicLoudness.targetLufs - modelData.lufs) < 0.05
                    enabled: !MusicLoudness.busy
                    onClicked: MusicLoudness.setTarget(modelData.lufs)
                }
            }
        }
        StyledText {
            Layout.fillWidth: true
            text: "More negative = quieter (−18 is relaxed for loud USB headphones like QCY, −16 is balanced, −14 is streaming-loud, −12 is very loud). Saved separately per audio output."
            wrapMode: Text.WordWrap
            font.pixelSize: 12
            color: Appearance.m3colors.m3onSurfaceVariant
        }
        StyledText {
            objectName: "musicLoudnessCeilingNotice"
            Layout.fillWidth: true
            visible: MusicLoudness.ceilingCapped
            text: "This preset caps peaks at " + MusicLoudness.ceiling.toFixed(1) + " dB, so loudness is capped at " + MusicLoudness.effectiveTargetLufs.toFixed(1) + " LUFS to avoid squashing dynamics."
            wrapMode: Text.WordWrap
            font.pixelSize: 12
            color: Appearance.m3colors.m3primary
        }
        StyledText { Layout.fillWidth: true; text: "Match loudness listens for 8 seconds and levels the current song once — turning loud tracks down and safely boosting quiet ones without clipping. Pause other audio first so only your selected app is measured. Manual − / + always works, and gain resets when the song or app changes."; wrapMode: Text.WordWrap; font.pixelSize: 12 }
        SettingsCheckBox {
            objectName: "musicLoudnessSettingsAutoMatch"
            text: "Auto match loudness"
            checked: MusicLoudness.autoMatch
            enabled: !MusicLoudness.busy || MusicLoudness.autoMatch
            Accessible.name: "Auto match loudness"
            onToggled: MusicLoudness.setAutoMatch(checked)
        }
        TimingSettingRow {
            visible: MusicLoudness.autoMatch
            Layout.fillWidth: true
            setting: Catalog.loudnessInterval
        }
        StyledText { Layout.fillWidth: true; visible: MusicLoudness.autoMatch; text: "Checks shortly after a new song starts, then every interval above. Turns loud songs down fast (up to −3 dB per check) and nudges quiet ones up gently (+1 dB max), within −12 to +6 dB. Quiet intros, silence, and mixed apps are skipped. Manual − / + or Reset turns auto match off."; wrapMode: Text.WordWrap; font.pixelSize: 12 }
        SettingsButton { text: "Reset music loudness"; palette.buttonText: Appearance.m3colors.m3onSurface; onClicked: MusicLoudness.reset() }
    }
    StyledText { Layout.fillWidth: true; visible: MusicLoudness.error.length > 0; text: MusicLoudness.error; wrapMode: Text.WordWrap; color: Appearance.m3colors.m3error }
}
