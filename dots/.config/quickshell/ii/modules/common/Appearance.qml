import QtQuick
import Quickshell
import qs.modules.common.functions
pragma Singleton
pragma ComponentBehavior: Bound

Singleton {
    id: root
    property QtObject m3colors
    property QtObject animation
    property QtObject animationCurves
    property QtObject colors
    property QtObject rounding
    property QtObject font
    property QtObject sizes
    property string syntaxHighlightingTheme

    // Multi-swatch wallpaper sampling catches both average tone and bright highlights on mixed wallpapers.
    ColorQuantizer {
        id: wallColorQuant
        property string wallpaperPath: Config.options.background.wallpaperPath
        property bool wallpaperIsVideo: wallpaperPath.endsWith(".mp4") || wallpaperPath.endsWith(".webm") || wallpaperPath.endsWith(".mkv") || wallpaperPath.endsWith(".avi") || wallpaperPath.endsWith(".mov")
        source: Qt.resolvedUrl(wallpaperIsVideo ? Config.options.background.thumbnailPath : Config.options.background.wallpaperPath)
        depth: 3 // up to 8 dominant swatches so bright wallpaper patches are detected
        rescaleSize: 24
    }
    property real wallpaperVibrancy: {
        const list = wallColorQuant.colors;
        if (!list || list.length === 0) return 0.35;
        let sum = 0;
        for (let i = 0; i < list.length; ++i)
            sum += (list[i].hslSaturation + list[i].hslLightness) / 2;
        return sum / list.length;
    }
    property real wallpaperMeanLuminance: {
        const list = wallColorQuant.colors;
        if (!list || list.length === 0) return m3colors.darkmode ? 0.16 : 0.84;
        let sum = 0;
        for (let i = 0; i < list.length; ++i) {
            const c = list[i];
            sum += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
        }
        return Math.max(0, Math.min(1, sum / list.length));
    }
    property real wallpaperPeakLuminance: {
        const list = wallColorQuant.colors;
        if (!list || list.length === 0) return wallpaperMeanLuminance;
        let extremum = m3colors.darkmode ? 0.0 : 1.0;
        for (let i = 0; i < list.length; ++i) {
            const c = list[i];
            const l = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
            extremum = m3colors.darkmode ? Math.max(extremum, l) : Math.min(extremum, l);
        }
        return Math.max(0, Math.min(1, extremum));
    }
    // Contrast-aware luminance: blends global average with the brightest (dark mode) or darkest (light mode)
    // wallpaper patch so dark text/icons never wash out over bright yellow/white hotspots.
    property real wallpaperLuminance: Math.max(0, Math.min(1, 0.55 * wallpaperMeanLuminance + 0.45 * wallpaperPeakLuminance))
    property real autoBackgroundTransparency: { // y = 0.5768x^2 - 0.759x + 0.2896
        let x = wallpaperVibrancy
        let y = 0.5768 * (x * x) - 0.759 * (x) + 0.2896
        return Math.max(0, Math.min(0.22, y) - 0.12 * (m3colors.darkmode ? 0 : 1))
    }
    property real autoContentTransparency: 0.9
    property real backgroundTransparency: Config?.options.appearance.transparency.enable ? Config?.options.appearance.transparency.automatic ? autoBackgroundTransparency : Config?.options.appearance.transparency.backgroundTransparency : 0
    property real contentTransparency: Config?.options.appearance.transparency.automatic ? autoContentTransparency : Config?.options.appearance.transparency.contentTransparency

    property QtObject liquidGlass: QtObject {
        readonly property bool enabled: (Config?.options?.appearance?.transparency?.enable ?? false)
            && (Config?.options?.appearance?.liquidGlass?.enable ?? false)
        readonly property string style: Config?.options?.appearance?.liquidGlass?.style ?? "balanced"
        readonly property real tintOpacity: Math.max(0.0, Math.min(0.90, Config?.options?.appearance?.liquidGlass?.tintOpacity ?? 0.28))
        readonly property real intensity: Math.max(0, Math.min(1, Config?.options?.appearance?.liquidGlass?.intensity ?? 0.75))
        readonly property real dispersion: Math.max(0, Math.min(1, Config?.options?.appearance?.liquidGlass?.dispersion ?? 0.55))
        readonly property bool pointerGlint: Config?.options?.appearance?.liquidGlass?.pointerGlint ?? true
        readonly property bool adaptiveContrast: Config?.options?.appearance?.liquidGlass?.adaptiveContrast ?? true
        readonly property real backdropLuma: root.wallpaperLuminance
        readonly property real backdropMismatch: root.m3colors.darkmode
            ? Math.max(0, Math.min(1, (Math.max(backdropLuma, root.wallpaperPeakLuminance * 0.88) - 0.26) / 0.54))
            : Math.max(0, Math.min(1, (0.64 - Math.min(backdropLuma, root.wallpaperPeakLuminance + 0.12)) / 0.54))

        // Single-pass opacity calibration (never applied twice!):
        // preserves genuine crystal glass clarity all the way down to 0% tintOpacity.
        function calibratedOpacity(baseOpacity: real, standalone: bool): real {
            if (!(Config?.options?.appearance?.transparency?.enable ?? false))
                return 1.0;
            const clamped = Math.max(0.02, Math.min(1.0, baseOpacity));
            if (!enabled)
                return clamped;
            const styled = style === "clear"
                ? (clamped <= 0.12 ? clamped * 0.62 : clamped * 0.78)
                : (style === "frosted" ? Math.min(0.88, clamped * 1.45 + 0.12) : clamped);
            // Respect explicit ultra-clear user choices (<= 0.12) without forcing milky tint;
            // adaptive foreground switching + optical text shadow guarantee legibility instead.
            const boost = (standalone && adaptiveContrast && clamped > 0.12)
                ? ((style === "clear" ? 0.05 : 0.08) * backdropMismatch)
                : 0.0;
            return Math.max(0.04, Math.min(0.92, styled + boost));
        }

        // Reading panels (Overview, Sidebars, Calculator): honor BOTH Liquid Glass body opacity
        // and Desktop Effects panel opacity, keeping high contrast when adaptiveContrast is active.
        function panelOpacity(rawPanelOpacity: real): real {
            if (!(Config?.options?.appearance?.transparency?.enable ?? false))
                return 1.0;
            const panelRaw = Math.max(0.04, Math.min(1.0, rawPanelOpacity));
            if (!enabled)
                return panelRaw;
            const blended = Math.max(tintOpacity, panelRaw);
            let alpha = calibratedOpacity(blended, true);
            if (adaptiveContrast) {
                const floor = style === "clear" ? 0.58 : (style === "frosted" ? 0.78 : 0.68);
                alpha = Math.max(floor, alpha);
            }
            return Math.max(0.04, Math.min(0.92, alpha));
        }

        // Floating popups (Notifications, OSD, Tooltips, Dock Previews): crisp legibility over any app.
        function popupOpacity(rawPopupOpacity: real): real {
            if (!(Config?.options?.appearance?.transparency?.enable ?? false))
                return 1.0;
            const popupRaw = Math.max(0.04, Math.min(1.0, rawPopupOpacity));
            if (!enabled)
                return popupRaw;
            const blended = Math.max(tintOpacity, popupRaw);
            let alpha = calibratedOpacity(blended, true);
            if (adaptiveContrast) {
                const floor = style === "clear" ? 0.60 : (style === "frosted" ? 0.80 : 0.70);
                alpha = Math.max(floor, alpha);
            }
            return Math.max(0.04, Math.min(0.92, alpha));
        }

        readonly property color panelGlassBaseColor: root.m3colors.darkmode
            ? ColorUtils.mix(root.m3colors.m3surfaceContainerLow, "#0c0e14", 0.55)
            : ColorUtils.mix(root.m3colors.m3surfaceContainerLowest, "#fafaff", 0.65)
        readonly property color panelChipColor: root.m3colors.darkmode
            ? Qt.alpha(ColorUtils.mix(root.m3colors.m3surfaceContainerHighest, "#161923", 0.55), 0.86)
            : Qt.alpha(ColorUtils.mix(root.m3colors.m3surfaceContainerLowest, "#ffffff", 0.75), 0.90)
        readonly property color panelChipBorderColor: root.m3colors.darkmode
            ? Qt.rgba(1, 1, 1, 0.16)
            : Qt.rgba(0, 0, 0, 0.12)
        readonly property real panelTextShadowOpacity: (enabled && adaptiveContrast)
            ? (root.m3colors.darkmode ? 0.58 : 0.22)
            : 0.0

        // Raw target opacities passed into GlassSurface (GlassSurface runs calibratedOpacity ONCE).
        readonly property real barBaseOpacity: {
            if (!(Config?.options?.appearance?.transparency?.enable ?? false))
                return 1.0;
            if (!enabled) {
                const raw = 1.0 - root.backgroundTransparency;
                return (!Config.options.bar.showBackground && raw < 0.56) ? 0.62 : raw;
            }
            return tintOpacity;
        }
        // Crystal-clear frameless Liquid Glass pill opacity when showBackground is off AND borderless is on.
        readonly property real barFramelessOpacity: {
            if (!(Config?.options?.appearance?.transparency?.enable ?? false))
                return 1.0;
            if (!enabled)
                return 0.0;
            return Math.max(0.04, tintOpacity * 0.85);
        }
        readonly property real barInnerPillOpacity: {
            if (!(Config?.options?.appearance?.transparency?.enable ?? false))
                return 1.0;
            return enabled ? Math.max(0.05, Math.min(0.32, tintOpacity * 0.45)) : 0.24;
        }
        readonly property color barGlassBaseColor: root.m3colors.darkmode
            ? ColorUtils.mix(root.m3colors.m3surfaceContainer, "#12151d", 0.45)
            : ColorUtils.mix(root.m3colors.m3surfaceContainerLowest, "#ffffff", 0.72)

        // Apple WWDC25 adaptive foreground: estimate actual composited pill brightness (glass tint over wallpaper)
        // so clear glass in Light mode over a dark wallpaper uses crisp light ink instead of black-on-dark-gray!
        readonly property real barEffectiveLuma: {
            const rawTarget = Config.options.bar.showBackground
                ? barBaseOpacity
                : (Config.options.bar.borderless ? barFramelessOpacity : barBaseOpacity);
            const alpha = calibratedOpacity(rawTarget, true);
            const bodyLuma = root.m3colors.darkmode ? 0.05 : 0.96;
            return alpha * bodyLuma + (1.0 - alpha) * root.wallpaperMeanLuminance;
        }
        readonly property bool barUseLightInk: {
            if (!enabled || !adaptiveContrast)
                return root.m3colors.darkmode;
            return barEffectiveLuma < 0.46;
        }
        readonly property color barForegroundColor: {
            if (!enabled)
                return root.colors.colOnLayer1;
            if (!adaptiveContrast)
                return root.colors.colOnLayer0;
            return barUseLightInk ? "#f4f3f7" : "#15161a";
        }
        readonly property color barSubtleForegroundColor: Qt.alpha(barForegroundColor, 0.82)
        readonly property color adaptiveShadowColor: barUseLightInk ? "#000000" : "#ffffff"
        // Optical legibility drop-shadow opacity behind bar labels & icons when Liquid Glass is active.
        readonly property real adaptiveShadowOpacity: {
            if (!enabled || !adaptiveContrast)
                return 0.0;
            return barUseLightInk
                ? Math.min(0.88, 0.68 + 0.20 * backdropMismatch)
                : Math.min(0.55, 0.28 + 0.20 * backdropMismatch);
        }
    }

    m3colors: QtObject {
        property bool darkmode: true
        property bool transparent: false
        property color m3background: "#141313"
        property color m3onBackground: "#e6e1e1"
        property color m3surface: "#141313"
        property color m3surfaceDim: "#141313"
        property color m3surfaceBright: "#3a3939"
        property color m3surfaceContainerLowest: "#0f0e0e"
        property color m3surfaceContainerLow: "#1c1b1c"
        property color m3surfaceContainer: "#201f20"
        property color m3surfaceContainerHigh: "#2b2a2a"
        property color m3surfaceContainerHighest: "#363435"
        property color m3onSurface: "#e6e1e1"
        property color m3surfaceVariant: "#49464a"
        property color m3onSurfaceVariant: "#cbc5ca"
        property color m3inverseSurface: "#e6e1e1"
        property color m3inverseOnSurface: "#313030"
        property color m3outline: "#948f94"
        property color m3outlineVariant: "#49464a"
        property color m3shadow: "#000000"
        property color m3scrim: "#000000"
        property color m3surfaceTint: "#cbc4cb"
        property color m3primary: "#cbc4cb"
        property color m3onPrimary: "#322f34"
        property color m3primaryContainer: "#2d2a2f"
        property color m3onPrimaryContainer: "#bcb6bc"
        property color m3inversePrimary: "#615d63"
        property color m3secondary: "#cac5c8"
        property color m3onSecondary: "#323032"
        property color m3secondaryContainer: "#4d4b4d"
        property color m3onSecondaryContainer: "#ece6e9"
        property color m3tertiary: "#d1c3c6"
        property color m3onTertiary: "#372e30"
        property color m3tertiaryContainer: "#31292b"
        property color m3onTertiaryContainer: "#c1b4b7"
        property color m3error: "#ffb4ab"
        property color m3onError: "#690005"
        property color m3errorContainer: "#93000a"
        property color m3onErrorContainer: "#ffdad6"
        property color m3primaryFixed: "#e7e0e7"
        property color m3primaryFixedDim: "#cbc4cb"
        property color m3onPrimaryFixed: "#1d1b1f"
        property color m3onPrimaryFixedVariant: "#49454b"
        property color m3secondaryFixed: "#e6e1e4"
        property color m3secondaryFixedDim: "#cac5c8"
        property color m3onSecondaryFixed: "#1d1b1d"
        property color m3onSecondaryFixedVariant: "#484648"
        property color m3tertiaryFixed: "#eddfe1"
        property color m3tertiaryFixedDim: "#d1c3c6"
        property color m3onTertiaryFixed: "#211a1c"
        property color m3onTertiaryFixedVariant: "#4e4447"
        property color m3success: darkmode ? "#B5CCBA" : "#2E6B42"
        property color m3onSuccess: darkmode ? "#213528" : "#FFFFFF"
        property color m3successContainer: darkmode ? "#374B3E" : "#C8EED3"
        property color m3onSuccessContainer: darkmode ? "#D1E9D6" : "#0C381D"
        property color term0: "#EDE4E4"
        property color term1: "#B52755"
        property color term2: "#A97363"
        property color term3: "#AF535D"
        property color term4: "#A67F7C"
        property color term5: "#B2416B"
        property color term6: "#8D76AD"
        property color term7: "#272022"
        property color term8: "#0E0D0D"
        property color term9: "#B52755"
        property color term10: "#A97363"
        property color term11: "#AF535D"
        property color term12: "#A67F7C"
        property color term13: "#B2416B"
        property color term14: "#8D76AD"
        property color term15: "#221A1A"
    }

    colors: QtObject {
        property color colSubtext: m3colors.m3outline
        // Layer 0
        property color colLayer0Base: ColorUtils.mix(m3colors.m3background, m3colors.m3primary, Config.options.appearance.extraBackgroundTint ? 0.99 : 1)
        property color colLayer0: ColorUtils.transparentize(colLayer0Base, root.backgroundTransparency)
        property color colOnLayer0: m3colors.m3onBackground
        property color colLayer0Hover: ColorUtils.transparentize(ColorUtils.mix(colLayer0Base, colOnLayer0, 0.92), root.backgroundTransparency)
        property color colLayer0Active: ColorUtils.transparentize(ColorUtils.mix(colLayer0Base, colOnLayer0, 0.86), root.backgroundTransparency)
        property color colLayer0Border: ColorUtils.mix(root.m3colors.m3outlineVariant, colLayer0, 0.4)
        // Layer 1
        property color colLayer1Base: m3colors.m3surfaceContainerLow
        property color colLayer1: ColorUtils.solveOverlayColor(colLayer0Base, colLayer1Base, 1 - root.contentTransparency);
        property color colOnLayer1: m3colors.m3onSurfaceVariant;
        property color colOnLayer1Inactive: ColorUtils.mix(colOnLayer1, colLayer1, 0.45);
        property color colLayer1Hover: ColorUtils.solveOverlayColor(colLayer0Base, ColorUtils.mix(colLayer1Base, colOnLayer1, 0.92), 1 - root.contentTransparency)
        property color colLayer1Active: ColorUtils.solveOverlayColor(colLayer0Base, ColorUtils.mix(colLayer1Base, colOnLayer1, 0.84), 1 - root.contentTransparency);
        // Layer 2
        property color colLayer2Base: m3colors.m3surfaceContainer
        property color colLayer2: ColorUtils.solveOverlayColor(colLayer1Base, colLayer2Base, 1 - root.contentTransparency)
        property color colLayer2Hover: ColorUtils.solveOverlayColor(colLayer1Base, ColorUtils.mix(colLayer2Base, colOnLayer2, 0.90), 1 - root.contentTransparency)
        property color colLayer2Active: ColorUtils.solveOverlayColor(colLayer1Base, ColorUtils.mix(colLayer2Base, colOnLayer2, 0.80), 1 - root.contentTransparency);
        property color colLayer2Disabled: ColorUtils.solveOverlayColor(colLayer1Base, ColorUtils.mix(colLayer2Base, m3colors.m3background, 0.8), 1 - root.contentTransparency);
        property color colOnLayer2: m3colors.m3onSurface;
        property color colOnLayer2Disabled: ColorUtils.mix(colOnLayer2, m3colors.m3background, 0.4);
        // Layer 3
        property color colLayer3Base: m3colors.m3surfaceContainerHigh
        property color colLayer3: ColorUtils.solveOverlayColor(colLayer2Base, colLayer3Base, 1 - root.contentTransparency)
        property color colLayer3Hover: ColorUtils.solveOverlayColor(colLayer2Base, ColorUtils.mix(colLayer3Base, colOnLayer3, 0.90), 1 - root.contentTransparency)
        property color colLayer3Active: ColorUtils.solveOverlayColor(colLayer2Base, ColorUtils.mix(colLayer3Base, colOnLayer3, 0.80), 1 - root.contentTransparency);
        property color colOnLayer3: m3colors.m3onSurface;
        // Layer 4
        property color colLayer4Base: m3colors.m3surfaceContainerHighest
        property color colLayer4: ColorUtils.solveOverlayColor(colLayer3Base, colLayer4Base, 1 - root.contentTransparency)
        property color colLayer4Hover: ColorUtils.solveOverlayColor(colLayer3Base, ColorUtils.mix(colLayer4Base, colOnLayer4, 0.90), 1 - root.contentTransparency)
        property color colLayer4Active: ColorUtils.solveOverlayColor(colLayer3Base, ColorUtils.mix(colLayer4Base, colOnLayer4, 0.80), 1 - root.contentTransparency);
        property color colOnLayer4: m3colors.m3onSurface;
        // Primary
        property color colPrimary: m3colors.m3primary
        property color colOnPrimary: m3colors.m3onPrimary
        property color colPrimaryHover: ColorUtils.mix(colors.colPrimary, colors.colOnPrimary, 0.92)
        property color colPrimaryActive: ColorUtils.mix(colors.colPrimary, colors.colOnPrimary, 0.85)
        property color colPrimaryContainer: m3colors.m3primaryContainer
        property color colPrimaryContainerHover: ColorUtils.mix(colors.colPrimaryContainer, colors.colOnPrimaryContainer, 0.92)
        property color colPrimaryContainerActive: ColorUtils.mix(colors.colPrimaryContainer, colors.colOnPrimaryContainer, 0.84)
        property color colOnPrimaryContainer: m3colors.m3onPrimaryContainer
        // Secondary
        property color colSecondary: m3colors.m3secondary
        property color colSecondaryHover: ColorUtils.mix(m3colors.m3secondary, m3colors.m3onSecondary, 0.92)
        property color colSecondaryActive: ColorUtils.mix(m3colors.m3secondary, m3colors.m3onSecondary, 0.85)
        property color colOnSecondary: m3colors.m3onSecondary
        property color colSecondaryContainer: m3colors.m3secondaryContainer
        property color colSecondaryContainerHover: ColorUtils.mix(m3colors.m3secondaryContainer, m3colors.m3onSecondaryContainer, 0.92)
        property color colSecondaryContainerActive: ColorUtils.mix(m3colors.m3secondaryContainer, m3colors.m3onSecondaryContainer, 0.82)
        property color colOnSecondaryContainer: m3colors.m3onSecondaryContainer
        // Tertiary
        property color colTertiary: m3colors.m3tertiary
        property color colTertiaryHover: ColorUtils.mix(m3colors.m3tertiary, m3colors.m3onTertiary, 0.92)
        property color colTertiaryActive: ColorUtils.mix(m3colors.m3tertiary, m3colors.m3onTertiary, 0.85)
        property color colTertiaryContainer: m3colors.m3tertiaryContainer
        property color colTertiaryContainerHover: ColorUtils.mix(m3colors.m3tertiaryContainer, m3colors.m3onTertiaryContainer, 0.92)
        property color colTertiaryContainerActive: ColorUtils.mix(m3colors.m3tertiaryContainer, m3colors.m3onTertiaryContainer, 0.82)
        property color colOnTertiary: m3colors.m3onTertiary
        property color colOnTertiaryContainer: m3colors.m3onTertiaryContainer
        // Surface
        property color colBackgroundSurfaceContainer: ColorUtils.transparentize(m3colors.m3surfaceContainer, root.backgroundTransparency)
        property color colSurfaceContainerLow: ColorUtils.solveOverlayColor(m3colors.m3background, m3colors.m3surfaceContainerLow, 1 - root.contentTransparency)
        property color colSurfaceContainer: ColorUtils.solveOverlayColor(m3colors.m3surfaceContainerLow, m3colors.m3surfaceContainer, 1 - root.contentTransparency)
        property color colSurfaceContainerHigh: ColorUtils.solveOverlayColor(m3colors.m3surfaceContainer, m3colors.m3surfaceContainerHigh, 1 - root.contentTransparency)
        property color colSurfaceContainerHighest: ColorUtils.solveOverlayColor(m3colors.m3surfaceContainerHigh, m3colors.m3surfaceContainerHighest, 1 - root.contentTransparency)
        property color colSurfaceContainerHighestHover: ColorUtils.mix(m3colors.m3surfaceContainerHighest, m3colors.m3onSurface, 0.94)
        property color colSurfaceContainerHighestActive: ColorUtils.mix(m3colors.m3surfaceContainerHighest, m3colors.m3onSurface, 0.86)
        property color colOnSurface: m3colors.m3onSurface
        property color colOnSurfaceVariant: m3colors.m3onSurfaceVariant
        // Misc
        property color colTooltip: m3colors.m3inverseSurface
        property color colOnTooltip: m3colors.m3inverseOnSurface
        property color colScrim: ColorUtils.transparentize(m3colors.m3scrim, 0.5)
        property color colShadow: ColorUtils.transparentize(m3colors.m3shadow, 0.7)
        property color colOutline: m3colors.m3outline
        property color colOutlineVariant: m3colors.m3outlineVariant
        property color colError: m3colors.m3error
        property color colErrorHover: ColorUtils.mix(m3colors.m3error, m3colors.m3onError, 0.92)
        property color colErrorActive: ColorUtils.mix(m3colors.m3error, m3colors.m3onError, 0.85)
        property color colOnError: m3colors.m3onError
        property color colErrorContainer: m3colors.m3errorContainer
        property color colErrorContainerHover: ColorUtils.mix(m3colors.m3errorContainer, m3colors.m3onErrorContainer, 0.90)
        property color colErrorContainerActive: ColorUtils.mix(m3colors.m3errorContainer, m3colors.m3onErrorContainer, 0.70)
        property color colOnErrorContainer: m3colors.m3onErrorContainer
    }

    rounding: QtObject {
        property int unsharpen: 2
        property int unsharpenmore: 6
        property int verysmall: 8
        property int small: 12
        property int normal: 17
        property int large: 23
        property int verylarge: 30
        property int full: 9999
        property int screenRounding: large
        property int windowRounding: 18
    }

    font: QtObject {
        // Qt Quick pixel sizes use logical pixels. Keep the typography hierarchy
        // around a 16 px body size, with fontctl sizes expressed in points.
        function scaledPixelSize(original: real, points: real): int {
            return points > 0 ? Math.max(1, Math.round(original * points / 12)) : original;
        }
        property real uiPointSize: Config.options.appearance.fontSizes.ui
        property real monoPointSize: Config.options.appearance.fontSizes.mono
        property real titlePointSize: Config.options.appearance.fontSizes.title
        property QtObject family: QtObject {
            property string main: Config.options.appearance.fonts.main
            property string numbers: Config.options.appearance.fonts.numbers
            property string title: Config.options.appearance.fonts.title
            property string iconMaterial: "Material Symbols Rounded"
            property string iconNerd: Config.options.appearance.fonts.iconNerd
            property string monospace: Config.options.appearance.fonts.monospace
            property string reading: Config.options.appearance.fonts.reading
            property string expressive: Config.options.appearance.fonts.expressive
        }
        property QtObject variableAxes: QtObject {
            property var main: ({
                "wght": 450,
                "wdth": 100,
            })
            property var numbers: ({
                "wght": 450,
            })
            property var title: ({ // Slightly bold weight for title
                "wght": 550, // Weight (Lowered to compensate for increased grade)
            })
        }
        property QtObject pixelSize: QtObject {
            property int smallest: root.font.scaledPixelSize(10, root.font.uiPointSize)
            property int smaller: root.font.scaledPixelSize(12, root.font.uiPointSize)
            property int smallie: root.font.scaledPixelSize(13, root.font.uiPointSize)
            property int small: root.font.scaledPixelSize(15, root.font.uiPointSize)
            property int normal: root.font.scaledPixelSize(16, root.font.uiPointSize)
            property int large: root.font.scaledPixelSize(17, root.font.uiPointSize)
            property int larger: root.font.scaledPixelSize(19, root.font.uiPointSize)
            property int huge: root.font.scaledPixelSize(22, root.font.uiPointSize)
            property int hugeass: root.font.scaledPixelSize(23, root.font.uiPointSize)
            property int title: root.font.titlePointSize > 0
                ? Math.round(root.font.titlePointSize * 4 / 3) : huge
        }
        property QtObject monoPixelSize: QtObject {
            property int smaller: root.font.scaledPixelSize(12, root.font.monoPointSize)
            property int small: root.font.scaledPixelSize(15, root.font.monoPointSize)
            property int normal: root.font.scaledPixelSize(16, root.font.monoPointSize)
        }
    }

    animationCurves: QtObject {
        readonly property list<real> expressiveFastSpatial: [0.42, 1.67, 0.21, 0.90, 1, 1] // Default, 350ms
        readonly property list<real> expressiveDefaultSpatial: [0.38, 1.21, 0.22, 1.00, 1, 1] // Default, 500ms
        readonly property list<real> expressiveSlowSpatial: [0.39, 1.29, 0.35, 0.98, 1, 1] // Default, 650ms
        readonly property list<real> expressiveEffects: [0.34, 0.80, 0.34, 1.00, 1, 1] // Default, 200ms
        readonly property list<real> emphasized: [0.05, 0, 2 / 15, 0.06, 1 / 6, 0.4, 5 / 24, 0.82, 0.25, 1, 1, 1]
        readonly property list<real> emphasizedFirstHalf: [0.05, 0, 2 / 15, 0.06, 1 / 6, 0.4, 5 / 24, 0.82]
        readonly property list<real> emphasizedLastHalf: [5 / 24, 0.82, 0.25, 1, 1, 1]
        readonly property list<real> emphasizedAccel: [0.3, 0, 0.8, 0.15, 1, 1]
        readonly property list<real> emphasizedDecel: [0.05, 0.7, 0.1, 1, 1, 1]
        readonly property list<real> standard: [0.2, 0, 0, 1, 1, 1]
        readonly property list<real> standardAccel: [0.3, 0, 1, 1, 1, 1]
        readonly property list<real> standardDecel: [0, 0, 0, 1, 1, 1]
        readonly property real expressiveFastSpatialDuration: 350
        readonly property real expressiveDefaultSpatialDuration: 500
        readonly property real expressiveSlowSpatialDuration: 650
        readonly property real expressiveEffectsDuration: 200
    }

    animation: QtObject {
        property QtObject elementMove: QtObject {
            property int duration: animationCurves.expressiveDefaultSpatialDuration
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.expressiveDefaultSpatial
            property int velocity: 650
            property Component numberAnimation: Component {
                NumberAnimation {
                    duration: root.animation.elementMove.duration
                    easing.type: root.animation.elementMove.type
                    easing.bezierCurve: root.animation.elementMove.bezierCurve
                }
            }
        }

        property QtObject elementMoveSmall: QtObject {
            property int duration: animationCurves.expressiveFastSpatialDuration
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.expressiveFastSpatial
            property int velocity: 650
            property Component numberAnimation: Component {
                NumberAnimation {
                    duration: root.animation.elementMoveSmall.duration
                    easing.type: root.animation.elementMoveSmall.type
                    easing.bezierCurve: root.animation.elementMoveSmall.bezierCurve
                }
            }
        }

        property QtObject elementMoveEnter: QtObject {
            property int duration: 400
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.emphasizedDecel
            property int velocity: 650
            property Component numberAnimation: Component {
                NumberAnimation {
                    alwaysRunToEnd: true
                    duration: root.animation.elementMoveEnter.duration
                    easing.type: root.animation.elementMoveEnter.type
                    easing.bezierCurve: root.animation.elementMoveEnter.bezierCurve
                }
            }
        }

        property QtObject elementMoveExit: QtObject {
            property int duration: 200
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.emphasizedAccel
            property int velocity: 650
            property Component numberAnimation: Component {
                NumberAnimation {
                    alwaysRunToEnd: true
                    duration: root.animation.elementMoveExit.duration
                    easing.type: root.animation.elementMoveExit.type
                    easing.bezierCurve: root.animation.elementMoveExit.bezierCurve
                }
            }
        }

        property QtObject elementMoveFast: QtObject {
            property int duration: animationCurves.expressiveEffectsDuration
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.expressiveEffects
            property int velocity: 850
            property Component colorAnimation: Component { ColorAnimation {
                duration: root.animation.elementMoveFast.duration
                easing.type: root.animation.elementMoveFast.type
                easing.bezierCurve: root.animation.elementMoveFast.bezierCurve
            }}
            property Component numberAnimation: Component { NumberAnimation {
                alwaysRunToEnd: true
                duration: root.animation.elementMoveFast.duration
                easing.type: root.animation.elementMoveFast.type
                easing.bezierCurve: root.animation.elementMoveFast.bezierCurve
            }}
        }

        property QtObject elementResize: QtObject {
            property int duration: 300
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.emphasized
            property int velocity: 650
            property Component numberAnimation: Component {
                NumberAnimation {
                    alwaysRunToEnd: true
                    duration: root.animation.elementResize.duration
                    easing.type: root.animation.elementResize.type
                    easing.bezierCurve: root.animation.elementResize.bezierCurve
                }
            }
        }

        property QtObject clickBounce: QtObject {
            property int duration: 400
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: animationCurves.expressiveDefaultSpatial
            property int velocity: 850
            property Component numberAnimation: Component { NumberAnimation {
                alwaysRunToEnd: true
                duration: root.animation.clickBounce.duration
                easing.type: root.animation.clickBounce.type
                easing.bezierCurve: root.animation.clickBounce.bezierCurve
            }}
        }
        
        property QtObject scroll: QtObject {
            property int duration: 200
            property int type: Easing.BezierSpline
            property list<real> bezierCurve: root.animationCurves.standardDecel
        }

        property QtObject menuDecel: QtObject {
            property int duration: 350
            property int type: Easing.OutExpo
        }
    }

    sizes: QtObject {
        property real baseBarHeight: 40
        property real barHeight: Config.options.bar.cornerStyle === 1 ? 
            (baseBarHeight + root.sizes.hyprlandGapsOut * 2) : baseBarHeight
        property real barCenterSideModuleWidth: Config.options?.bar.verbose ? 360 : 140
        property real barCenterSideModuleWidthShortened: 280
        property real barCenterSideModuleWidthHellaShortened: 190
        property real barShortenScreenWidthThreshold: 1200 // Shorten if screen width is at most this value
        property real barHellaShortenScreenWidthThreshold: 1000 // Shorten even more...
        property real elevationMargin: 10
        property real fabShadowRadius: 5
        property real fabHoveredShadowRadius: 7
        property real hyprlandGapsOut: 5
        property real mediaControlsWidth: 440
        property real mediaControlsHeight: 160
        property real notificationPopupWidth: 520
        property real osdWidth: 180
        property real searchWidthCollapsed: 210
        property real searchWidth: 360
        property real sidebarWidth: 460
        property real sidebarWidthExtended: 750
        property real baseVerticalBarWidth: 40
        property real verticalBarWidth: Config.options.bar.cornerStyle === 1 ? 
            (baseVerticalBarWidth + root.sizes.hyprlandGapsOut * 2) : baseVerticalBarWidth
        property real wallpaperSelectorWidth: 1200
        property real wallpaperSelectorHeight: 690
        property real wallpaperSelectorItemMargins: 8
        property real wallpaperSelectorItemPadding: 6
    }

    syntaxHighlightingTheme: root.m3colors.darkmode ? "Monokai" : "ayu Light"
}
