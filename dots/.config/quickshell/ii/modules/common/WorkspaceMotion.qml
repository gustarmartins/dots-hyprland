pragma Singleton
import QtQuick
import Quickshell
import qs.services

Singleton {
    readonly property var fx: DesktopEffects.settings ?? ({})
    readonly property string fxPreset: fx.preset ?? "cinematic"
    readonly property string fxProfile: (fx.animation_profile ?? "").toLowerCase()
    readonly property bool isLiquidGlass: fxPreset === "liquid_glass" || fx.blur_variant === "acrylic"
    readonly property bool isDisabled: fxProfile === "disable.lua"
    readonly property bool isFastStyle: fxPreset === "light" || fxPreset === "balanced"
        || fxProfile.includes("fast") || fxProfile.includes("minimal")
        || fxProfile.includes("mechanical") || fxProfile.includes("optimized")
        || fxProfile.includes("rage")
    readonly property bool isSpringyStyle: isLiquidGlass
        || fxProfile.includes("aether") || fxProfile.includes("ios")
        || fxProfile.includes("bounce") || fxProfile.includes("expressive")
        || fxProfile.includes("exagurated") || fxProfile.includes("hallucination")
    readonly property bool isSlowStyle: fxProfile.includes("slowmotion")
        || fxPreset === "aurora" || fxPreset === "cinematic"

    readonly property real tempoFactor: {
        const t = (fx.motion_source === "profile" ? fx.profile_tempo : fx.tempo) ?? 100;
        return Math.max(0.5, Math.min(2.0, 100 / Math.max(50, t)));
    }
    readonly property real baseDuration: isDisabled ? 0
        : isLiquidGlass ? 320
        : isFastStyle ? 170
        : isSlowStyle ? 340
        : 260
    readonly property int duration: Math.round(baseDuration * tempoFactor)
    readonly property real springOvershoot: {
        const b = (fx.motion_source === "profile" ? fx.profile_bounce : fx.bounce) ?? 0;
        if (!isSpringyStyle) return 0;
        if (isLiquidGlass) return b > 0 ? Math.max(0.6, Math.min(1.6, 26 / b)) : 1.05;
        return b > 0 ? Math.max(0.5, Math.min(1.8, 28 / b)) : 1.15;
    }

    readonly property int enterCurve: isSpringyStyle ? Easing.OutBack : (isFastStyle ? Easing.OutExpo : Easing.OutCubic)
    readonly property int exitCurve: isLiquidGlass ? Easing.InOutCubic : Easing.InCubic
}
