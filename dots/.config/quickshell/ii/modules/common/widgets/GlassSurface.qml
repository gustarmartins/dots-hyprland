import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.services

// Translucent glass material; Hyprland supplies live blur/refraction through BackgroundEffect,
// while the optional compiled Qt 6 Liquid Glass shader adds curved bevel normals, Fresnel rims,
// dual-axis specular/caustic highlights, prismatic edge dispersion and pointer-reactive glint.
Rectangle {
    id: root
    property string surfaceRole: "default" // "default", "bar", "panel", "popup"
    property color baseColor: (surfaceRole === "panel" || surfaceRole === "popup")
        ? Appearance.liquidGlass.panelGlassBaseColor
        : Appearance.m3colors.m3surfaceContainerLow
    property real surfaceOpacity: surfaceRole === "panel"
        ? (DesktopEffects.settings.panel_opacity ?? 88) / 100
        : (DesktopEffects.settings.popup_opacity ?? 82) / 100
    property bool standalone: true
    property bool liquid: Appearance.liquidGlass.enabled
    property bool interactiveGlint: true
    property real bevelWidth: Math.min(20, Math.max(8, Math.min(width, height) * 0.36))
    property real intensityScale: 1.0
    property color accentColor: Appearance.m3colors.m3primary
    property color rimColor: Appearance.m3colors.darkmode ? "#ffffff" : "#fffcf7"

    readonly property bool glassEnabled: Config.options.appearance.transparency.enable
        && DesktopEffects.settings.blur !== false
    readonly property bool softwareRenderer: GraphicsInfo.api === GraphicsInfo.Software
    readonly property bool useLiquidShader: root.liquid && root.glassEnabled && !root.softwareRenderer && width > 1 && height > 1
    readonly property bool shaderReady: root.useLiquidShader
        && liquidShaderLoader.item !== null
        && liquidShaderLoader.item.status !== ShaderEffect.Error
    readonly property real materialOpacity: !glassEnabled ? 1.0
        : surfaceRole === "panel" ? Appearance.liquidGlass.panelOpacity(surfaceOpacity)
        : surfaceRole === "popup" ? Appearance.liquidGlass.popupOpacity(surfaceOpacity)
        : Appearance.liquidGlass.calibratedOpacity(surfaceOpacity, standalone)

    radius: 24
    antialiasing: true

    // When the Liquid Glass shader is active and ready it paints the full anti-aliased squircle body + optical rim.
    // Falls back gracefully to a painted gradient + hairline rim on software backends or shader load failure.
    color: "transparent"
    gradient: root.shaderReady ? null : fallbackGradient
    border.width: root.shaderReady ? 0 : 1
    border.color: root.liquid && root.glassEnabled
        ? Qt.alpha(root.rimColor, Appearance.m3colors.darkmode ? 0.30 : 0.45)
        : Qt.alpha(Appearance.m3colors.m3onSurface, 0.14)

    Gradient {
        id: fallbackGradient
        GradientStop {
            position: 0
            color: Qt.alpha(
                ColorUtils.mix(root.baseColor, root.liquid ? root.rimColor : Appearance.m3colors.m3primary, root.liquid ? 0.88 : 0.94),
                root.materialOpacity
            )
        }
        GradientStop {
            position: 1
            color: Qt.alpha(root.baseColor, root.materialOpacity)
        }
    }

    // Non-blocking pointer tracker for hover-reactive Liquid Glass specular glint (zero idle ticks).
    HoverHandler {
        id: glintHover
        enabled: root.useLiquidShader && root.interactiveGlint && Appearance.liquidGlass.pointerGlint
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        blocking: false
    }

    Loader {
        id: liquidShaderLoader
        z: -10
        anchors.fill: parent
        active: root.useLiquidShader
        sourceComponent: ShaderEffect {
            anchors.fill: parent
            blending: true
            supportsAtlasTextures: false

            property vector2d uSize: Qt.vector2d(Math.max(2, root.width), Math.max(2, root.height))
            property vector4d uRadii: Qt.vector4d(
                root.topLeftRadius >= 0 ? root.topLeftRadius : root.radius,
                root.topRightRadius >= 0 ? root.topRightRadius : root.radius,
                root.bottomRightRadius >= 0 ? root.bottomRightRadius : root.radius,
                root.bottomLeftRadius >= 0 ? root.bottomLeftRadius : root.radius
            )
            // ShaderEffect premultiplies QColor uniforms. The shader applies this tint's alpha during composition.
            property vector4d uBaseColor: Qt.vector4d(root.baseColor.r, root.baseColor.g, root.baseColor.b, root.materialOpacity)
            property color uAccentColor: root.accentColor
            property color uRimColor: root.rimColor
            property vector2d uPointer: Qt.vector2d(
                glintHover.hovered && root.width > 0 ? Math.max(0, Math.min(1, glintHover.point.position.x / root.width)) : 0.5,
                glintHover.hovered && root.height > 0 ? Math.max(0, Math.min(1, glintHover.point.position.y / root.height)) : 0.5
            )
            property real uPointerActive: glintHover.hovered ? 1.0 : 0.0
            property real uIntensity: Math.max(0, Math.min(1, Appearance.liquidGlass.intensity * root.intensityScale))
            property real uDispersion: Appearance.liquidGlass.dispersion
            property real uBevelWidth: root.bevelWidth
            property real uDarkMode: Appearance.m3colors.darkmode ? 1.0 : 0.0
            property real uBackdropLuma: Appearance.liquidGlass.backdropLuma

            Behavior on uPointerActive {
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }

            vertexShader: Qt.resolvedUrl("shaders/liquid_glass.vert.qsb")
            fragmentShader: Qt.resolvedUrl("shaders/liquid_glass.frag.qsb")
        }
    }
}
