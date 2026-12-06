import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    spacing: 10
    Component.onCompleted: { EasyEffects.fetchActiveState(); MusicEq.refresh(); }
    StyledText { text: "EasyEffects"; font.pixelSize: 22; font.weight: Font.Medium }
    StyledText { Layout.fillWidth: true; text: !EasyEffects.available ? "EasyEffects is not available on this machine." : EasyEffects.busy ? "Updating audio effects…" : "Current preset: " + (EasyEffects.preset || "None"); font.pixelSize: 13; wrapMode: Text.WordWrap; color: Appearance.m3colors.m3onSurfaceVariant }
    RowLayout {
        Layout.fillWidth: true
        SettingsComboBox { id: presets; Layout.fillWidth: true; model: EasyEffects.presets; currentIndex: EasyEffects.presets.indexOf(EasyEffects.preset); enabled: EasyEffects.available && !EasyEffects.busy; Accessible.name: "Audio preset" }
        SettingsButton { text: "Apply preset"; enabled: EasyEffects.available && !EasyEffects.busy && presets.currentIndex >= 0; onClicked: EasyEffects.selectPreset(presets.currentText) }
        SettingsButton { text: "Open EasyEffects"; enabled: EasyEffects.available; onClicked: EasyEffects.show() }
    }
    StyledText { Layout.fillWidth: true; text: EasyEffects.error; visible: text.length > 0; wrapMode: Text.WordWrap; color: Appearance.m3colors.m3error; font.pixelSize: 12 }
    PipeWireAudioControls { Layout.fillWidth: true }
    SpatialAudioControls { Layout.fillWidth: true }
    MusicLoudnessControls { Layout.fillWidth: true }
    MusicEqControls { Layout.fillWidth: true }
    StyledText { text: "Boost current app"; font.pixelSize: 20; font.weight: Font.Medium }
    SettingsButton {
        text: EdenAudioBoost.enabled ? "Boost current app widget: On — disable and reset" : "Boost current app widget: Off — enable"
        enabled: !EdenAudioBoost.busy
        onClicked: EdenAudioBoost.setEnabled(!EdenAudioBoost.enabled)
    }
    ColumnLayout {
        visible: EdenAudioBoost.enabled
        Layout.fillWidth: true
        StyledText { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: "Press and hold the control-center widget to boost the focused or active playback app by +12 dB through your current EasyEffects chain. Single-click resets immediately. Ends automatically when the app stops." }
        SettingsButton { text: "Reset app boost"; enabled: !EdenAudioBoost.busy; onClicked: EdenAudioBoost.reset() }
        StyledText { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: EdenAudioBoost.error; visible: text.length > 0; color: Appearance.m3colors.m3error }
    }
}
