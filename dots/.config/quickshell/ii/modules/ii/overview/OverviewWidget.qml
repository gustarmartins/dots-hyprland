pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Item {
    id: root
    required property var screen
    property bool gridShown: true
    property bool panelDraggedFromCenter: false

    signal panelDragStarted()
    signal panelDragMoved(real dx, real dy)
    signal panelDragFinished(real dx, real dy)
    signal recenterRequested()

    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(screen) ?? Hyprland.focusedMonitor
    readonly property var toplevels: ToplevelManager.toplevels
    // Clamp to avoid lock-screen temp workspace (2147483647 - N) leaking into UI
    readonly property int effectiveActiveWorkspaceId: Math.max(1, Math.min(100, monitor?.activeWorkspace?.id ?? 1))
    property bool monitorIsFocused: (Hyprland.focusedMonitor?.name == monitor?.name)
    property var windows: HyprlandData.windowList
    property var windowByAddress: HyprlandData.windowByAddress
    property var windowAddresses: HyprlandData.addresses
    property var monitorData: HyprlandData.monitors.find(m => m.id === root.monitor?.id)
    readonly property real displayWidth: Math.max(1, (monitor?.width || screen?.width || 1920) / (monitor?.scale || 1))
    readonly property real displayHeight: Math.max(1, (monitor?.height || screen?.height || 1080) / (monitor?.scale || 1))
    readonly property real usableWidth: Math.max(1, displayWidth - ((monitorData?.reserved?.[0] ?? 0) + (monitorData?.reserved?.[2] ?? 0)) / (monitor?.scale ?? 1))
    readonly property real usableHeight: Math.max(1, displayHeight - ((monitorData?.reserved?.[1] ?? 0) + (monitorData?.reserved?.[3] ?? 0)) / (monitor?.scale ?? 1))

    // --- Interactive state ---
    property bool customizeOpen: false
    property bool filterOpen: false
    property string windowFilterText: ""
    property int pageOffset: 0
    property real liveResizeScale: 0
    property bool resizingTiles: false
    property var hoveredWindowData: null
    property var contextMenuWindow: null
    property real contextMenuX: 0
    property real contextMenuY: 0

    // Reset transient overlays and re-align page whenever Overview reopens
    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            if (GlobalStates.overviewOpen) {
                root.pageOffset = 0;
                root.contextMenuWindow = null;
                root.hoveredWindowData = null;
            } else {
                root.contextMenuWindow = null;
                root.filterOpen = false;
                root.windowFilterText = "";
                root.resizingTiles = false;
                root.liveResizeScale = 0;
            }
        }
    }

    function handleEscape() {
        if (contextMenuWindow !== null) {
            contextMenuWindow = null;
            return true;
        }
        if (filterOpen) {
            filterOpen = false;
            windowFilterText = "";
            return true;
        }
        if (customizeOpen) {
            customizeOpen = false;
            return true;
        }
        return false;
    }

    // --- Workspace mode, count & dynamic slot list ---
    readonly property string workspaceMode: Config.options.overview.workspaceMode || "fixed"
    readonly property int configuredColumns: Math.max(1, Math.min(12, Math.round(Config.options.overview.columns || 5)))
    readonly property int configuredRows: Math.max(1, Math.min(12, Math.round(Config.options.overview.rows || 2)))
    readonly property int configuredCount: Math.max(0, Math.min(40, Math.round(Config.options.overview.workspaceCount || 0)))
    readonly property int fixedPageSize: configuredCount > 0 ? configuredCount : (configuredRows * configuredColumns)
    readonly property int baseWorkspaceGroup: Math.floor((effectiveActiveWorkspaceId - 1) / Math.max(1, fixedPageSize))
    readonly property int maxPageIndex: Math.max(0, Math.floor(99 / Math.max(1, fixedPageSize)))
    readonly property int workspaceGroup: Math.max(0, Math.min(maxPageIndex, baseWorkspaceGroup + pageOffset))

    readonly property int firstEmptyWorkspaceId: {
        const stats = HyprlandData.windowStatsByWorkspace;
        for (let ws = 1; ws <= 100; ++ws) {
            if ((stats[ws]?.count ?? 0) === 0 && ws !== effectiveActiveWorkspaceId)
                return ws;
        }
        return Math.min(100, effectiveActiveWorkspaceId + 1);
    }

    readonly property var visibleWorkspaces: {
        const stats = HyprlandData.windowStatsByWorkspace;
        const list = [];
        const showPlus = Config.options.overview.showNewWorkspaceSlot !== false;

        if (workspaceMode === "occupied") {
            const ids = [];
            for (let ws = 1; ws <= 100; ++ws) {
                if ((stats[ws]?.count ?? 0) > 0 || ws === effectiveActiveWorkspaceId)
                    ids.push(ws);
            }
            const capped = configuredCount > 0 ? ids.slice(0, configuredCount) : ids;
            for (const id of capped) list.push({ id: id, isNewSlot: false });
            if (showPlus && !capped.includes(firstEmptyWorkspaceId))
                list.push({ id: firstEmptyWorkspaceId, isNewSlot: true });
        } else if (workspaceMode === "range") {
            let maxWs = effectiveActiveWorkspaceId;
            for (let ws = 1; ws <= 100; ++ws) {
                if ((stats[ws]?.count ?? 0) > 0 && ws > maxWs) maxWs = ws;
            }
            const limit = configuredCount > 0 ? Math.min(maxWs, configuredCount) : maxWs;
            for (let ws = 1; ws <= limit; ++ws)
                list.push({ id: ws, isNewSlot: false });
            if (showPlus && limit < 100)
                list.push({ id: limit + 1, isNewSlot: true });
        } else if (workspaceMode === "monitor") {
            const monName = root.monitor?.name ?? "";
            const ids = [];
            for (const wsObj of HyprlandData.workspaces) {
                if (wsObj && wsObj.id >= 1 && wsObj.id <= 100 && (!monName || wsObj.monitor === monName)) {
                    if (!ids.includes(wsObj.id)) ids.push(wsObj.id);
                }
            }
            if (!ids.includes(effectiveActiveWorkspaceId)) ids.push(effectiveActiveWorkspaceId);
            ids.sort((a, b) => a - b);
            const capped = configuredCount > 0 ? ids.slice(0, configuredCount) : ids;
            for (const id of capped) list.push({ id: id, isNewSlot: false });
            if (showPlus && !capped.includes(firstEmptyWorkspaceId))
                list.push({ id: firstEmptyWorkspaceId, isNewSlot: true });
        } else {
            // "fixed" paged mode
            const startWs = workspaceGroup * fixedPageSize + 1;
            const endWs = Math.min(100, startWs + fixedPageSize - 1);
            for (let ws = startWs; ws <= endWs; ++ws)
                list.push({ id: ws, isNewSlot: false });
        }
        return list.length > 0 ? list : [{ id: effectiveActiveWorkspaceId, isNewSlot: false }];
    }

    readonly property var workspaceIndexMap: {
        const m = Object.create(null);
        for (let i = 0; i < visibleWorkspaces.length; ++i)
            m[visibleWorkspaces[i].id] = i;
        return m;
    }

    readonly property int workspacesShown: visibleWorkspaces.length
    readonly property int gridColumns: Math.max(1, Math.min(configuredColumns, workspacesShown))
    readonly property int gridRows: Math.max(1, Math.ceil(workspacesShown / gridColumns))

    // --- Tile geometry, aspect ratio & screen clamping ---
    readonly property real workspaceSpacing: Math.max(4, Math.min(28, Config.options.overview.tileSpacing ?? 12))
    readonly property string tileAspectMode: Config.options.overview.tileAspect || "monitor"
    readonly property real tileAspectRatio: {
        if (tileAspectMode === "16:9") return 16.0 / 9.0;
        if (tileAspectMode === "16:10") return 16.0 / 10.0;
        if (tileAspectMode === "4:3") return 4.0 / 3.0;
        return Math.max(0.5, usableWidth / Math.max(1, usableHeight));
    }
    readonly property real chromeVerticalAllowance: 185 + (customizeOpen ? 104 : 0)
    readonly property real maxTileWidthForScreen: Math.max(64,
        (displayWidth - 88 - Math.max(0, gridColumns - 1) * workspaceSpacing) / Math.max(1, gridColumns))
    readonly property real maxTileHeightForScreen: Math.max(44,
        (displayHeight - chromeVerticalAllowance - Math.max(0, gridRows - 1) * workspaceSpacing) / Math.max(1, gridRows))
    readonly property real maxTileWidthCombined: Math.min(maxTileWidthForScreen, maxTileHeightForScreen * tileAspectRatio)

    readonly property real requestedTileWidth: {
        if (liveResizeScale > 0) return usableWidth * liveResizeScale;
        const explicitPx = Config.options.overview.tileWidth ?? 0;
        if (explicitPx >= 80) return explicitPx;
        return usableWidth * Math.max(0.06, Math.min(0.45, Config.options.overview.scale || 0.14));
    }

    readonly property real workspaceImplicitWidth: Math.round(Math.max(64, Math.min(requestedTileWidth, maxTileWidthCombined)))
    readonly property real workspaceImplicitHeight: Math.round(Math.max(42, workspaceImplicitWidth / tileAspectRatio))
    readonly property real scaleX: workspaceImplicitWidth / Math.max(1, usableWidth)
    readonly property real scaleY: workspaceImplicitHeight / Math.max(1, usableHeight)
    readonly property real scale: Math.min(scaleX, scaleY)

    readonly property real gridTotalWidth: gridColumns * workspaceImplicitWidth + Math.max(0, gridColumns - 1) * workspaceSpacing
    readonly property real gridTotalHeight: gridRows * workspaceImplicitHeight + Math.max(0, gridRows - 1) * workspaceSpacing
    readonly property real panelInnerWidth: Math.max(gridTotalWidth, customizeOpen ? 680 : 460)
    readonly property real gridOriginX: Math.round((panelInnerWidth - gridTotalWidth) / 2)

    // Wallpaper miniature source for tiles
    readonly property string wallpaperPath: Config.options.background.wallpaperPath || ""
    readonly property bool wallpaperIsVideo: wallpaperPath.endsWith(".mp4") || wallpaperPath.endsWith(".webm")
        || wallpaperPath.endsWith(".mkv") || wallpaperPath.endsWith(".avi") || wallpaperPath.endsWith(".mov")
    readonly property string wallpaperPreviewUrl: {
        if (!(Config.options.overview.showWallpaper ?? true)) return "";
        const raw = wallpaperIsVideo ? (Config.options.background.thumbnailPath || "") : wallpaperPath;
        if (!raw) return "";
        return raw.startsWith("file://") ? raw : ("file://" + raw);
    }

    // Active window filter helpers
    readonly property string normalizedFilter: windowFilterText.trim().toLowerCase()
    readonly property bool hasActiveFilter: normalizedFilter.length > 0
    function windowMatchesFilter(win) {
        if (!hasActiveFilter || !win) return false;
        const title = String(win.title ?? "").toLowerCase();
        const cls = String(win.class ?? "").toLowerCase();
        return title.includes(normalizedFilter) || cls.includes(normalizedFilter);
    }

    readonly property int totalVisibleWindowCount: {
        let count = 0;
        for (const slot of visibleWorkspaces)
            count += HyprlandData.windowStatsByWorkspace[slot.id]?.count ?? 0;
        return count;
    }
    readonly property int occupiedVisibleWorkspaceCount: {
        let count = 0;
        for (const slot of visibleWorkspaces) {
            if ((HyprlandData.windowStatsByWorkspace[slot.id]?.count ?? 0) > 0) count++;
        }
        return count;
    }

    // Overview.qml's overviewMorphContainer handles entrance scale/opacity morph cleanly (avoid double fade).
    opacity: 1.0

    property color activeBorderColor: Appearance.m3colors.m3primary
    property real largeWorkspaceRadius: 16
    property real smallWorkspaceRadius: 12
    property int workspaceZ: 0
    property int windowZ: 1
    property int windowDraggingZ: 99999

    property int draggingFromWorkspace: -1
    property int draggingTargetWorkspace: -1
    property int swappingFromWorkspace: -1

    implicitWidth: overviewBackground.implicitWidth + Appearance.sizes.elevationMargin * 2
    implicitHeight: overviewBackground.implicitHeight + Appearance.sizes.elevationMargin * 2

    function slotRow(slotIdx) {
        const normalRow = Math.floor(slotIdx / root.gridColumns);
        return Config.options.overview.orderBottomUp ? (root.gridRows - normalRow - 1) : normalRow;
    }
    function slotCol(slotIdx) {
        const normalCol = slotIdx % root.gridColumns;
        return Config.options.overview.orderRightLeft ? (root.gridColumns - normalCol - 1) : normalCol;
    }
    function getWsRow(ws) {
        const idx = workspaceIndexMap[ws];
        if (idx === undefined) return 0;
        return slotRow(idx);
    }
    function getWsColumn(ws) {
        const idx = workspaceIndexMap[ws];
        if (idx === undefined) return 0;
        return slotCol(idx);
    }

    function swapWorkspaces(wsA, wsB) {
        if (wsA <= 0 || wsB <= 0 || wsA === wsB) return;
        const winsA = HyprlandData.windowList.filter(w => w?.workspace?.id === wsA && w?.address);
        const winsB = HyprlandData.windowList.filter(w => w?.workspace?.id === wsB && w?.address);
        for (const w of winsA)
            Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${wsB}, follow = false, window = "address:${w.address}" })`);
        for (const w of winsB)
            Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${wsA}, follow = false, window = "address:${w.address}" })`);
    }

    function stepScale(delta) {
        const current = Config.options.overview.tileWidth >= 80
            ? (Config.options.overview.tileWidth / Math.max(1, root.usableWidth))
            : (Config.options.overview.scale || 0.14);
        const next = Math.round(Math.max(0.06, Math.min(0.45, current + delta)) * 100) / 100;
        Config.options.overview.tileWidth = 0;
        Config.options.overview.scale = next;
    }

    function stepWorkspaceCount(delta) {
        const cur = root.configuredCount > 0 ? root.configuredCount : root.workspacesShown;
        const next = Math.max(1, Math.min(40, cur + delta));
        Config.options.overview.workspaceCount = next;
    }

    function focusFirstFilteredMatch() {
        if (!hasActiveFilter) return;
        const match = HyprlandData.windowList.find(w => workspaceIndexMap[w?.workspace?.id] !== undefined && windowMatchesFilter(w));
        if (match?.address) {
            GlobalStates.overviewOpen = false;
            Hyprland.dispatch(`hl.dsp.focus({ window = "address:${match.address}" })`);
        }
    }

    function openContextMenuFor(win, localX, localY) {
        if (!win?.address) return;
        contextMenuWindow = win;
        const menuW = 224;
        const menuH = 264;
        contextMenuX = Math.max(12, Math.min(overviewBackground.width - menuW - 12, localX));
        contextMenuY = Math.max(12, Math.min(overviewBackground.height - menuH - 12, localY));
    }

    readonly property alias glassSurface: overviewBackground

    StyledRectangularShadow {
        target: overviewBackground
        radius: overviewBackground.radius
    }

    GlassSurface { // Background
        id: overviewBackground
        readonly property real padding: 16
        readonly property real headerHeight: 34
        readonly property real customizeTrayHeight: root.customizeOpen ? customizeContent.implicitHeight + 18 : 0
        readonly property bool showFooterStrip: root.customizeOpen || root.resizingTiles || root.hoveredWindowData !== null
        readonly property real footerHeight: root.customizeOpen || root.resizingTiles ? 28 : 22
        readonly property real gridTopY: padding + headerHeight + 10 + (root.customizeOpen ? customizeTrayHeight + 10 : 0)

        anchors.fill: parent
        anchors.margins: Appearance.sizes.elevationMargin

        implicitWidth: root.panelInnerWidth + padding * 2
        implicitHeight: gridTopY + root.gridTotalHeight + (root.customizeOpen ? (12 + footerHeight) : 24) + padding
        radius: root.largeWorkspaceRadius + 12
        surfaceRole: "panel"
        bevelWidth: 22

        // Ctrl+Scroll zooms workspace tiles live; Alt+Scroll pages in Fixed mode.
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const dy = event.angleDelta.y || event.pixelDelta.y;
                if (Math.abs(dy) < 1) return;
                if (event.modifiers & Qt.ControlModifier) {
                    root.stepScale(dy > 0 ? 0.01 : -0.01);
                    event.accepted = true;
                } else if ((event.modifiers & Qt.AltModifier) && root.workspaceMode === "fixed") {
                    root.pageOffset = Math.max(-root.baseWorkspaceGroup,
                        Math.min(root.maxPageIndex - root.baseWorkspaceGroup, root.pageOffset + (dy > 0 ? -1 : 1)));
                    event.accepted = true;
                }
            }
        }

        // Dismiss open context menu on background click
        MouseArea {
            anchors.fill: parent
            z: 0
            enabled: root.contextMenuWindow !== null
            onPressed: root.contextMenuWindow = null
        }

        // --- HEADER BAR (with drag-to-move handle, mode/page/filter/customize pills) ---
        Item {
            id: headerBar
            z: 5
            x: overviewBackground.padding
            y: overviewBackground.padding
            width: overviewBackground.width - overviewBackground.padding * 2
            height: overviewBackground.headerHeight

            // Full-header drag target underneath interactive header controls
            MouseArea {
                id: headerDragArea
                anchors.fill: parent
                readonly property bool canDrag: (Config.options.overview.draggable !== false)
                    && !(Config.options.overview.lockPosition ?? false)
                cursorShape: !canDrag ? Qt.ArrowCursor : (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                property real startGlobalX: 0
                property real startGlobalY: 0
                property bool didMove: false

                onPressed: mouse => {
                    root.contextMenuWindow = null;
                    if (!canDrag) return;
                    const ref = root.QsWindow.window?.contentItem ?? root.parent;
                    const pt = mapToItem(ref, mouse.x, mouse.y);
                    startGlobalX = pt.x;
                    startGlobalY = pt.y;
                    didMove = false;
                    root.panelDragStarted();
                }
                onPositionChanged: mouse => {
                    if (!pressed || !canDrag) return;
                    const ref = root.QsWindow.window?.contentItem ?? root.parent;
                    const pt = mapToItem(ref, mouse.x, mouse.y);
                    const dx = pt.x - startGlobalX;
                    const dy = pt.y - startGlobalY;
                    if (Math.abs(dx) > 2 || Math.abs(dy) > 2) didMove = true;
                    root.panelDragMoved(dx, dy);
                }
                onReleased: mouse => {
                    if (!canDrag) return;
                    const ref = root.QsWindow.window?.contentItem ?? root.parent;
                    const pt = mapToItem(ref, mouse.x, mouse.y);
                    root.panelDragFinished(pt.x - startGlobalX, pt.y - startGlobalY);
                }
                onDoubleClicked: {
                    if (Config.options.overview.draggable !== false)
                        root.recenterRequested();
                }
            }

            RowLayout {
                anchors.fill: parent
                spacing: 8

                // Drag grip indicator — visible in Edit Mode so daily view stays calm
                MaterialSymbol {
                    visible: root.customizeOpen && (Config.options.overview.draggable !== false) && !(Config.options.overview.lockPosition ?? false)
                    text: "drag_indicator"
                    iconSize: 17
                    color: headerDragArea.containsMouse ? Appearance.m3colors.m3primary : Appearance.m3colors.m3onSurfaceVariant
                }

                StyledText {
                    text: "Workspaces"
                    textFormat: Text.PlainText
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                    color: Appearance.m3colors.m3onSurface
                }

                // Quiet inline metadata (no bulky bordered pill in daily view)
                StyledText {
                    visible: headerBar.width >= 480
                    text: "·  " + root.occupiedVisibleWorkspaceCount + " active · " + root.totalVisibleWindowCount + (root.totalVisibleWindowCount === 1 ? " window" : " windows")
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    font.weight: Font.Normal
                    color: Qt.alpha(Appearance.m3colors.m3onSurfaceVariant, 0.78)
                }

                // Inline Window Filter input (expands when filter icon clicked)
                Rectangle {
                    visible: root.filterOpen
                    Layout.preferredWidth: Math.min(200, Math.max(120, headerBar.width * 0.24))
                    implicitHeight: 28
                    radius: 14
                    color: Qt.alpha(Appearance.m3colors.m3surfaceContainerLowest, 0.90)
                    border.width: windowFilterField.activeFocus ? 2 : 1
                    border.color: windowFilterField.activeFocus ? Appearance.m3colors.m3primary : Appearance.liquidGlass.panelChipBorderColor

                    RowLayout {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 6 }
                        spacing: 4
                        MaterialSymbol {
                            text: "filter_list"
                            iconSize: 14
                            color: Appearance.m3colors.m3primary
                        }
                        TextField {
                            id: windowFilterField
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            verticalAlignment: TextInput.AlignVCenter
                            font.pixelSize: 12
                            color: Appearance.m3colors.m3onSurface
                            placeholderTextColor: Appearance.m3colors.m3onSurfaceVariant
                            placeholderText: "Filter windows…"
                            background: Item {}
                            text: root.windowFilterText
                            onTextEdited: root.windowFilterText = text
                            onAccepted: root.focusFirstFilteredMatch()
                            Keys.onEscapePressed: {
                                root.filterOpen = false;
                                root.windowFilterText = "";
                            }
                        }
                        AbstractButton {
                            visible: root.windowFilterText.length > 0
                            implicitWidth: 20; implicitHeight: 20
                            onClicked: { root.windowFilterText = ""; windowFilterField.text = ""; }
                            background: Rectangle { radius: 10; color: parent.hovered ? Qt.alpha(Appearance.m3colors.m3onSurface, 0.12) : "transparent" }
                            contentItem: MaterialSymbol { text: "close"; iconSize: 13; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; color: Appearance.m3colors.m3onSurfaceVariant }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // Quiet borderless page switcher (always visible in Edit Mode or when paged away from page 0, subtle in daily view)
                Row {
                    visible: root.workspaceMode === "fixed" && root.fixedPageSize < 100 && (root.customizeOpen || root.workspaceGroup > 0 || root.fixedPageSize <= 10)
                    spacing: 2

                    AbstractButton {
                        implicitWidth: 22; implicitHeight: 22
                        enabled: root.workspaceGroup > 0
                        opacity: enabled ? 0.85 : 0.28
                        onClicked: root.pageOffset -= 1
                        background: Rectangle { radius: 11; color: parent.hovered ? Qt.alpha(Appearance.m3colors.m3onSurface, 0.12) : "transparent" }
                        contentItem: MaterialSymbol { text: "chevron_left"; iconSize: 16; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; color: Appearance.m3colors.m3onSurface }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: 2; rightPadding: 2
                        readonly property int firstWs: root.visibleWorkspaces[0]?.id ?? 1
                        readonly property int lastWs: root.visibleWorkspaces[root.visibleWorkspaces.length - 1]?.id ?? firstWs
                        text: firstWs === lastWs ? ("WS " + firstWs) : (firstWs + "–" + lastWs)
                        textFormat: Text.PlainText
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                    AbstractButton {
                        implicitWidth: 22; implicitHeight: 22
                        enabled: root.workspaceGroup < root.maxPageIndex
                        opacity: enabled ? 0.85 : 0.28
                        onClicked: root.pageOffset += 1
                        background: Rectangle { radius: 11; color: parent.hovered ? Qt.alpha(Appearance.m3colors.m3onSurface, 0.12) : "transparent" }
                        contentItem: MaterialSymbol { text: "chevron_right"; iconSize: 16; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; color: Appearance.m3colors.m3onSurface }
                    }
                }

                // Understated current workspace pill
                Rectangle {
                    implicitHeight: 24
                    implicitWidth: currentWsRow.implicitWidth + 14
                    radius: 12
                    color: Qt.alpha(Appearance.m3colors.m3primaryContainer, 0.72)
                    border.width: 1
                    border.color: Qt.alpha(Appearance.m3colors.m3primary, 0.36)
                    Row {
                        id: currentWsRow
                        anchors.centerIn: parent
                        spacing: 5
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6; height: 6; radius: 3
                            color: Appearance.m3colors.m3primary
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "WS " + root.effectiveActiveWorkspaceId
                            textFormat: Text.PlainText
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: Appearance.m3colors.m3onPrimaryContainer
                        }
                    }
                }

                // Subtle borderless Filter icon button (expands input on demand)
                AbstractButton {
                    id: filterToggleBtn
                    visible: Config.options.overview.showInlineControls !== false
                    implicitWidth: 26; implicitHeight: 26
                    hoverEnabled: true
                    onClicked: {
                        root.filterOpen = !root.filterOpen;
                        if (root.filterOpen) {
                            Qt.callLater(() => windowFilterField.forceActiveFocus());
                        } else {
                            root.windowFilterText = "";
                        }
                    }
                    background: Rectangle {
                        radius: 13
                        color: (root.filterOpen || root.hasActiveFilter)
                            ? Appearance.m3colors.m3primaryContainer
                            : filterToggleBtn.hovered ? Qt.alpha(Appearance.m3colors.m3onSurface, 0.10) : "transparent"
                    }
                    contentItem: MaterialSymbol {
                        text: "search"
                        iconSize: 16
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        color: (root.filterOpen || root.hasActiveFilter) ? Appearance.m3colors.m3onPrimaryContainer : Qt.alpha(Appearance.m3colors.m3onSurfaceVariant, 0.85)
                    }
                    StyledToolTip {
                        extraVisibleCondition: false
                        alternativeVisibleCondition: filterToggleBtn.hovered
                        text: "Filter windows across workspaces"
                    }
                }

                // Recenter button — shown only in Edit Mode when dragged away from center
                OverviewPillButton {
                    visible: root.customizeOpen && root.panelDraggedFromCenter && (Config.options.overview.draggable !== false)
                    compact: true
                    iconName: "center_focus_strong"
                    tipText: "Recenter overview (or double-click header)"
                    onClicked: root.recenterRequested()
                }

                // Single quiet Edit Mode toggle (mirrors Control Center's edit icon; turns into Done pill while editing)
                AbstractButton {
                    id: editModeBtn
                    visible: Config.options.overview.showInlineControls !== false
                    implicitHeight: 26
                    implicitWidth: root.customizeOpen ? (editBtnRow.implicitWidth + 16) : 26
                    hoverEnabled: true
                    onClicked: root.customizeOpen = !root.customizeOpen
                    background: Rectangle {
                        radius: 13
                        color: root.customizeOpen
                            ? Appearance.m3colors.m3primaryContainer
                            : editModeBtn.hovered ? Qt.alpha(Appearance.m3colors.m3onSurface, 0.10) : "transparent"
                        border.width: root.customizeOpen ? 1 : 0
                        border.color: Qt.alpha(Appearance.m3colors.m3primary, 0.65)
                        Behavior on color { ColorAnimation { duration: 120 } }
                    }
                    contentItem: Row {
                        id: editBtnRow
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.customizeOpen ? "check" : "tune"
                            iconSize: 16
                            color: root.customizeOpen ? Appearance.m3colors.m3onPrimaryContainer : Qt.alpha(Appearance.m3colors.m3onSurfaceVariant, 0.85)
                        }
                        StyledText {
                            visible: root.customizeOpen
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Done"
                            textFormat: Text.PlainText
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: Appearance.m3colors.m3onPrimaryContainer
                        }
                    }
                    StyledToolTip {
                        extraVisibleCondition: false
                        alternativeVisibleCondition: editModeBtn.hovered
                        text: root.customizeOpen ? "Finish customizing overview" : "Customize layout, size, workspaces & position"
                    }
                }
            }
        }

        // --- COLLAPSIBLE INLINE QUICK-CUSTOMIZE STUDIO BAR ---
        Rectangle {
            id: customizeTray
            z: 4
            visible: height > 1
            clip: true
            x: overviewBackground.padding
            y: overviewBackground.padding + overviewBackground.headerHeight + 8
            width: overviewBackground.width - overviewBackground.padding * 2
            height: overviewBackground.customizeTrayHeight
            radius: 16
            color: Qt.alpha(Appearance.m3colors.m3surfaceContainerHigh, Appearance.m3colors.darkmode ? 0.78 : 0.88)
            border.width: 1
            border.color: Appearance.liquidGlass.panelChipBorderColor

            Behavior on height {
                NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
            }

            ColumnLayout {
                id: customizeContent
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                spacing: 8

                // Row 1: Workspace display mode + exact workspace count + columns
                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    // Mode segmented pills
                    Row {
                        spacing: 4
                        Repeater {
                            model: [
                                { id: "fixed", label: "All", icon: "grid_view" },
                                { id: "occupied", label: "Occupied", icon: "workspaces" },
                                { id: "range", label: "Range", icon: "linear_scale" },
                                { id: "monitor", label: "Monitor", icon: "monitor" }
                            ]
                            delegate: OverviewPillButton {
                                required property var modelData
                                compact: true
                                iconName: modelData.icon
                                labelText: modelData.label
                                active: root.workspaceMode === modelData.id
                                onClicked: {
                                    Config.options.overview.workspaceMode = modelData.id;
                                    root.pageOffset = 0;
                                }
                            }
                        }
                    }

                    // Separator
                    Rectangle { width: 1; height: 22; color: Appearance.liquidGlass.panelChipBorderColor }

                    // Workspaces shown stepper
                    Row {
                        spacing: 4
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Shown:"
                            textFormat: Text.PlainText
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Appearance.m3colors.m3onSurfaceVariant
                        }
                        OverviewPillButton {
                            compact: true; iconName: "remove"
                            tipText: "Show fewer workspaces"
                            onClicked: root.stepWorkspaceCount(-1)
                        }
                        OverviewPillButton {
                            compact: true
                            labelText: root.configuredCount > 0 ? String(root.configuredCount) : ("Auto (" + root.workspacesShown + ")")
                            active: root.configuredCount > 0
                            tipText: "Click to reset to Auto (rows × columns)"
                            onClicked: Config.options.overview.workspaceCount = (root.configuredCount > 0 ? 0 : 10)
                        }
                        OverviewPillButton {
                            compact: true; iconName: "add"
                            tipText: "Show more workspaces"
                            onClicked: root.stepWorkspaceCount(1)
                        }
                    }

                    // Columns stepper
                    Row {
                        spacing: 4
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Cols:"
                            textFormat: Text.PlainText
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: Appearance.m3colors.m3onSurfaceVariant
                        }
                        OverviewPillButton {
                            compact: true; iconName: "remove"
                            tipText: "Fewer columns"
                            onClicked: Config.options.overview.columns = Math.max(1, root.configuredColumns - 1)
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 18; horizontalAlignment: Text.AlignHCenter
                            text: String(root.configuredColumns)
                            textFormat: Text.PlainText
                            font.pixelSize: 12; font.weight: Font.DemiBold
                            color: Appearance.m3colors.m3onSurface
                        }
                        OverviewPillButton {
                            compact: true; iconName: "add"
                            tipText: "More columns"
                            onClicked: Config.options.overview.columns = Math.min(12, root.configuredColumns + 1)
                        }
                    }
                }

                // Row 2: Live Tile Size slider + Aspect cycle + Visual toggles + Settings
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    StyledText {
                        text: "Tile size"
                        textFormat: Text.PlainText
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }

                    Slider {
                        id: tileSizeSlider
                        Layout.preferredWidth: 140
                        Layout.fillWidth: true
                        Layout.maximumWidth: 210
                        implicitHeight: 24
                        from: 6
                        to: 40
                        stepSize: 1
                        value: Math.round(Math.max(6, Math.min(40,
                            (root.liveResizeScale > 0 ? root.liveResizeScale : root.scaleX) * 100)))
                        onMoved: {
                            Config.options.overview.tileWidth = 0;
                            Config.options.overview.scale = Math.round(value) / 100;
                        }
                        background: Rectangle {
                            x: tileSizeSlider.leftPadding
                            y: tileSizeSlider.topPadding + tileSizeSlider.availableHeight / 2 - height / 2
                            width: tileSizeSlider.availableWidth
                            height: 5
                            radius: 2.5
                            color: Qt.alpha(Appearance.m3colors.m3onSurface, 0.16)
                            Rectangle {
                                width: tileSizeSlider.visualPosition * parent.width
                                height: parent.height
                                radius: 2.5
                                color: Appearance.m3colors.m3primary
                            }
                        }
                        handle: Rectangle {
                            x: tileSizeSlider.leftPadding + tileSizeSlider.visualPosition * (tileSizeSlider.availableWidth - width)
                            y: tileSizeSlider.topPadding + tileSizeSlider.availableHeight / 2 - height / 2
                            width: tileSizeSlider.pressed ? 18 : 15
                            height: tileSizeSlider.pressed ? 18 : 15
                            radius: width / 2
                            color: Appearance.m3colors.m3primary
                            border.width: 2
                            border.color: Appearance.m3colors.m3surfaceContainerLowest
                        }
                    }

                    StyledText {
                        text: root.workspaceImplicitWidth + "×" + root.workspaceImplicitHeight + "px"
                        textFormat: Text.PlainText
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: Appearance.m3colors.m3primary
                    }

                    OverviewPillButton {
                        compact: true
                        iconName: "aspect_ratio"
                        labelText: root.tileAspectMode === "monitor" ? "Display" : root.tileAspectMode
                        tipText: "Cycle workspace tile aspect ratio"
                        onClicked: {
                            const order = ["monitor", "16:9", "16:10", "4:3"];
                            const idx = order.indexOf(root.tileAspectMode);
                            Config.options.overview.tileAspect = order[(idx + 1) % order.length];
                        }
                    }

                    OverviewPillButton {
                        compact: true
                        iconName: "wallpaper"
                        labelText: "Wall"
                        active: Config.options.overview.showWallpaper !== false
                        tipText: "Toggle wallpaper miniature inside workspace tiles"
                        onClicked: Config.options.overview.showWallpaper = !(Config.options.overview.showWallpaper !== false)
                    }

                    OverviewPillButton {
                        compact: true
                        iconName: "contrast"
                        labelText: Math.round((Config.options.overview.backdropDim ?? 0.28) * 100) + "%"
                        active: (Config.options.overview.backdropDim ?? 0.28) > 0.01
                        tipText: "Cycle ambient backdrop dimming (0% / 28% / 50%)"
                        onClicked: {
                            const cur = Config.options.overview.backdropDim ?? 0.28;
                            Config.options.overview.backdropDim = cur < 0.05 ? 0.28 : (cur < 0.40 ? 0.50 : 0.0);
                        }
                    }

                    OverviewPillButton {
                        compact: true
                        iconName: (Config.options.overview.lockPosition ?? false) ? "lock" : "lock_open"
                        active: Config.options.overview.lockPosition ?? false
                        tipText: (Config.options.overview.lockPosition ?? false) ? "Unlock overview position" : "Lock current overview position"
                        onClicked: Config.options.overview.lockPosition = !(Config.options.overview.lockPosition ?? false)
                    }

                    OverviewPillButton {
                        compact: true
                        iconName: "settings"
                        tipText: "Open full Workspaces & Overview settings"
                        onClicked: {
                            GlobalStates.overviewOpen = false;
                            Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("settings.qml")]);
                        }
                    }
                }
            }
        }

        // --- WORKSPACE TILES GRID ---
        Item {
            id: workspaceGridCanvas
            z: root.workspaceZ
            x: overviewBackground.padding + root.gridOriginX
            y: overviewBackground.gridTopY
            width: root.gridTotalWidth
            height: root.gridTotalHeight

            Repeater {
                model: root.visibleWorkspaces
                delegate: Rectangle { // Workspace tile
                    id: workspace
                    required property var modelData
                    required property int index
                    readonly property int workspaceValue: modelData.id
                    readonly property bool isNewSlot: Boolean(modelData.isNewSlot)
                    readonly property int colIndex: root.slotCol(index)
                    readonly property int rowIndex: root.slotRow(index)
                    readonly property int windowCount: HyprlandData.windowStatsByWorkspace[workspaceValue]?.count ?? 0
                    readonly property bool isActiveWorkspace: workspaceValue === root.effectiveActiveWorkspaceId
                    property bool hoveredWhileDragging: false

                    x: (root.workspaceImplicitWidth + root.workspaceSpacing) * colIndex
                    y: (root.workspaceImplicitHeight + root.workspaceSpacing) * rowIndex
                    width: root.workspaceImplicitWidth
                    height: root.workspaceImplicitHeight

                    readonly property bool workspaceAtLeft: colIndex === 0
                    readonly property bool workspaceAtRight: colIndex === root.gridColumns - 1
                    readonly property bool workspaceAtTop: rowIndex === 0
                    readonly property bool workspaceAtBottom: rowIndex === root.gridRows - 1
                    topLeftRadius: (workspaceAtLeft && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                    topRightRadius: (workspaceAtRight && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                    bottomLeftRadius: (workspaceAtLeft && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                    bottomRightRadius: (workspaceAtRight && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius

                    readonly property color restingColor: isNewSlot
                        ? Qt.alpha(Appearance.m3colors.m3primaryContainer, Appearance.m3colors.darkmode ? 0.52 : 0.65)
                        : windowCount > 0
                            ? Qt.alpha(Appearance.m3colors.darkmode ? Appearance.m3colors.m3surfaceContainerHigh : Appearance.m3colors.m3surfaceContainerLowest, 0.72)
                            : (Appearance.m3colors.darkmode ? Qt.rgba(1, 1, 1, 0.045) : Qt.rgba(0, 0, 0, 0.045))
                    readonly property color hoverColor: Appearance.m3colors.darkmode
                        ? Qt.rgba(1, 1, 1, 0.11)
                        : Qt.rgba(0, 0, 0, 0.09)
                    color: (hoveredWhileDragging || workspaceArea.containsMouse) ? hoverColor : restingColor
                    Behavior on color { ColorAnimation { duration: 150 } }

                    border.width: hoveredWhileDragging ? 2 : 1
                    border.color: hoveredWhileDragging
                        ? (root.swappingFromWorkspace > 0 ? Appearance.m3colors.m3tertiary : Appearance.m3colors.m3primary)
                        : workspaceArea.containsMouse
                            ? Qt.alpha(Appearance.m3colors.m3primary, 0.65)
                            : isNewSlot
                                ? Qt.alpha(Appearance.m3colors.m3primary, 0.40)
                                : windowCount > 0
                                    ? (Appearance.m3colors.darkmode ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.14))
                                    : (Appearance.m3colors.darkmode ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.09))

                    // Optional miniature wallpaper background clipped cleanly to tile corners
                    Item {
                        anchors.fill: parent
                        anchors.margins: 2
                        visible: !workspace.isNewSlot && root.wallpaperPreviewUrl.length > 0
                        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                        layer.effect: OpacityMask {
                            maskSource: Rectangle {
                                width: workspace.width - 4
                                height: workspace.height - 4
                                topLeftRadius: Math.max(0, workspace.topLeftRadius - 2)
                                topRightRadius: Math.max(0, workspace.topRightRadius - 2)
                                bottomLeftRadius: Math.max(0, workspace.bottomLeftRadius - 2)
                                bottomRightRadius: Math.max(0, workspace.bottomRightRadius - 2)
                            }
                        }

                        Image {
                            anchors.fill: parent
                            source: root.wallpaperPreviewUrl
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            smooth: true
                            sourceSize: Qt.size(480, 270)
                            opacity: workspace.windowCount > 0 ? 0.72 : 0.48
                        }

                        // Calibrated tonal veil so tile numbers and thumbnails ALWAYS pop cleanly
                        Rectangle {
                            anchors.fill: parent
                            color: Appearance.m3colors.darkmode
                                ? Qt.rgba(0.04, 0.045, 0.065, workspace.windowCount > 0 ? 0.28 : 0.50)
                                : Qt.rgba(0.96, 0.97, 1.0, workspace.windowCount > 0 ? 0.18 : 0.36)
                        }
                    }

                    // Quiet, refined floating workspace number (no loud black circle polka-dots!)
                    StyledText {
                        id: wsNumLabel
                        anchors.centerIn: parent
                        visible: !workspace.isNewSlot && workspace.windowCount === 0
                        text: String(workspace.workspaceValue)
                        textFormat: Text.PlainText
                        font {
                            pixelSize: Math.round(Math.max(15, Math.min(24, Math.min(workspace.width, workspace.height) * 0.21)))
                            weight: workspace.isActiveWorkspace || workspaceArea.containsMouse ? Font.DemiBold : Font.Medium
                            family: Appearance.font.family.expressive
                        }
                        color: workspace.isActiveWorkspace
                            ? Appearance.m3colors.m3primary
                            : workspaceArea.containsMouse
                                ? Appearance.m3colors.m3onSurface
                                : Qt.alpha(Appearance.m3colors.m3onSurface, Appearance.m3colors.darkmode ? 0.36 : 0.44)
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }

                    // "+ New Workspace" slot visual
                    Column {
                        anchors.centerIn: parent
                        visible: workspace.isNewSlot
                        spacing: 3
                        MaterialSymbol {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "add_circle"
                            iconSize: Math.round(Math.max(20, Math.min(34, workspace.height * 0.26)))
                            color: Appearance.m3colors.m3primary
                        }
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "New · WS " + workspace.workspaceValue
                            textFormat: Text.PlainText
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: Appearance.m3colors.m3onPrimaryContainer
                        }
                    }

                    // Drop-target visual banner during window drag or workspace swap
                    Rectangle {
                        visible: workspace.hoveredWhileDragging
                        anchors.centerIn: parent
                        z: 20
                        height: 26
                        width: dropHintText.implicitWidth + 20
                        radius: 13
                        color: root.swappingFromWorkspace > 0 ? Appearance.m3colors.m3tertiaryContainer : Appearance.m3colors.m3primaryContainer
                        border.width: 1
                        border.color: root.swappingFromWorkspace > 0 ? Appearance.m3colors.m3tertiary : Appearance.m3colors.m3primary
                        StyledText {
                            id: dropHintText
                            anchors.centerIn: parent
                            text: root.swappingFromWorkspace > 0
                                ? ("Swap " + root.swappingFromWorkspace + " ↔ " + workspace.workspaceValue)
                                : ("Move to WS " + workspace.workspaceValue)
                            textFormat: Text.PlainText
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: root.swappingFromWorkspace > 0 ? Appearance.m3colors.m3onTertiaryContainer : Appearance.m3colors.m3onPrimaryContainer
                        }
                    }

                    MouseArea {
                        id: workspaceArea
                        hoverEnabled: true
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        onPressed: {
                            root.contextMenuWindow = null;
                            if (root.draggingTargetWorkspace === -1 && root.swappingFromWorkspace === -1) {
                                GlobalStates.overviewOpen = false;
                                Hyprland.dispatch(`hl.dsp.focus({ workspace = ${workspace.workspaceValue} })`);
                            }
                        }
                    }

                    DropArea {
                        anchors.fill: parent
                        onEntered: {
                            root.draggingTargetWorkspace = workspace.workspaceValue;
                            if (root.draggingFromWorkspace === workspace.workspaceValue) return;
                            if (root.swappingFromWorkspace === workspace.workspaceValue) return;
                            workspace.hoveredWhileDragging = true;
                        }
                        onExited: {
                            workspace.hoveredWhileDragging = false;
                            if (root.draggingTargetWorkspace === workspace.workspaceValue)
                                root.draggingTargetWorkspace = -1;
                        }
                    }
                }
            }
        }

        // --- WINDOWS, WORKSPACE BADGES, SWAP HANDLES & FOCUSED INDICATOR ---
        Item {
            id: windowSpace
            z: 2
            x: overviewBackground.padding + root.gridOriginX
            y: overviewBackground.gridTopY
            width: root.gridTotalWidth
            height: root.gridTotalHeight

            Repeater { // Window repeater
                model: ScriptModel {
                    values: {
                        const visibleMap = root.workspaceIndexMap;
                        return ToplevelManager.toplevels.values.filter((toplevel) => {
                            const address = `0x${toplevel.HyprlandToplevel?.address}`;
                            const win = root.windowByAddress[address];
                            return win?.workspace?.id !== undefined && visibleMap[win.workspace.id] !== undefined;
                        });
                    }
                }
                delegate: OverviewWindow {
                    id: preview
                    required property var modelData
                    property int monitorId: windowData?.monitor ?? -1
                    property var monitor: HyprlandData.monitors.find(m => m.id == monitorId)
                    property var address: `0x${modelData.HyprlandToplevel.address}`
                    toplevel: modelData
                    monitorData: this.monitor
                    scale: root.scale
                    scaleX: root.scaleX
                    scaleY: root.scaleY
                    gridShown: root.gridShown
                    maxTileWidth: root.workspaceImplicitWidth
                    maxTileHeight: root.workspaceImplicitHeight
                    widgetMonitor: root.monitorData
                    windowData: root.windowByAddress[address]
                    matchedByFilter: root.hasActiveFilter && root.windowMatchesFilter(windowData)
                    dimmedByFilter: root.hasActiveFilter && !matchedByFilter

                    property bool atInitPosition: (initX == x && initY == y)

                    // Offset on the canvas
                    property int workspaceColIndex: root.getWsColumn(windowData?.workspace?.id)
                    property int workspaceRowIndex: root.getWsRow(windowData?.workspace?.id)
                    xOffset: (root.workspaceImplicitWidth + root.workspaceSpacing) * workspaceColIndex
                    yOffset: (root.workspaceImplicitHeight + root.workspaceSpacing) * workspaceRowIndex
                    property real xWithinWorkspaceWidget: rawLocalX
                    property real yWithinWorkspaceWidget: rawLocalY

                    // Radius matching tile corners
                    property real minRadius: 8
                    property bool workspaceAtLeft: workspaceColIndex === 0
                    property bool workspaceAtRight: workspaceColIndex === root.gridColumns - 1
                    property bool workspaceAtTop: workspaceRowIndex === 0
                    property bool workspaceAtBottom: workspaceRowIndex === root.gridRows - 1
                    property real distanceFromLeftEdge: xWithinWorkspaceWidget
                    property real distanceFromRightEdge: root.workspaceImplicitWidth - (xWithinWorkspaceWidget + targetWindowWidth)
                    property real distanceFromTopEdge: yWithinWorkspaceWidget
                    property real distanceFromBottomEdge: root.workspaceImplicitHeight - (yWithinWorkspaceWidget + targetWindowHeight)
                    topLeftRadius: Math.max(((workspaceAtLeft && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - Math.max(distanceFromLeftEdge, distanceFromTopEdge), minRadius)
                    topRightRadius: Math.max(((workspaceAtRight && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - Math.max(distanceFromRightEdge, distanceFromTopEdge), minRadius)
                    bottomLeftRadius: Math.max(((workspaceAtLeft && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - Math.max(distanceFromLeftEdge, distanceFromBottomEdge), minRadius)
                    bottomRightRadius: Math.max(((workspaceAtRight && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius) - Math.max(distanceFromRightEdge, distanceFromBottomEdge), minRadius)

                    Timer {
                        id: updateWindowPosition
                        interval: Config.options.hacks.arbitraryRaceConditionDelay
                        repeat: false
                        running: false
                        onTriggered: {
                            preview.x = Math.round(preview.initX);
                            preview.y = Math.round(preview.initY);
                        }
                    }

                    z: Drag.active ? root.windowDraggingZ : (root.windowZ + (windowData?.floating ? 1 : 0) + (windowData?.fullscreen ? 2 : 0))
                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2

                    MouseArea {
                        id: dragArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: {
                            preview.hovered = true;
                            root.hoveredWindowData = preview.windowData;
                        }
                        onExited: {
                            preview.hovered = false;
                            if (root.hoveredWindowData?.address === preview.windowData?.address)
                                root.hoveredWindowData = null;
                        }
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        drag.target: preview
                        onPressed: mouse => {
                            if (mouse.button === Qt.RightButton) {
                                const pt = mapToItem(overviewBackground, mouse.x, mouse.y);
                                root.openContextMenuFor(preview.windowData, pt.x, pt.y);
                                mouse.accepted = true;
                                return;
                            }
                            root.contextMenuWindow = null;
                            if (mouse.button !== Qt.LeftButton) return;
                            root.draggingFromWorkspace = preview.windowData?.workspace?.id ?? -1;
                            preview.pressed = true;
                            preview.Drag.active = true;
                            preview.Drag.source = preview;
                            preview.Drag.hotSpot.x = mouse.x;
                            preview.Drag.hotSpot.y = mouse.y;
                        }
                        onReleased: mouse => {
                            if (mouse.button !== Qt.LeftButton) return;
                            const targetWorkspace = root.draggingTargetWorkspace;
                            preview.pressed = false;
                            preview.Drag.active = false;
                            root.draggingFromWorkspace = -1;
                            root.draggingTargetWorkspace = -1;
                            if (!preview.windowData?.address) return;
                            if (targetWorkspace !== -1 && targetWorkspace !== preview.windowData?.workspace?.id) {
                                Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${targetWorkspace}, follow = false, window = "address:${preview.windowData.address}" })`);
                                updateWindowPosition.restart();
                            } else {
                                if (!preview.windowData.floating) {
                                    updateWindowPosition.restart();
                                    return;
                                }
                                const percentageX = Math.max(0, Math.min(0.95, (preview.x - preview.xOffset) / Math.max(1, root.workspaceImplicitWidth)));
                                const percentageY = Math.max(0, Math.min(0.95, (preview.y - preview.yOffset) / Math.max(1, root.workspaceImplicitHeight)));
                                Hyprland.dispatch(`hl.dsp.window.move({ x = "${Math.round(percentageX * root.screen.width)}", y = "${Math.round(percentageY * root.screen.height)}", window = "address:${preview.windowData.address}" })`);
                            }
                        }
                        onClicked: event => {
                            if (!preview.windowData?.address) return;
                            if (event.button === Qt.LeftButton) {
                                GlobalStates.overviewOpen = false;
                                Hyprland.dispatch(`hl.dsp.focus({window = "address:${preview.windowData.address}"})`);
                                event.accepted = true;
                            } else if (event.button === Qt.MiddleButton) {
                                Hyprland.dispatch(`hl.dsp.window.close({window = "address:${preview.windowData.address}"})`);
                                event.accepted = true;
                            }
                        }

                        StyledToolTip {
                            extraVisibleCondition: false
                            alternativeVisibleCondition: dragArea.containsMouse && !preview.Drag.active
                            text: preview.windowData ? `${preview.windowData.title}\n[${preview.windowData.class}]${preview.windowData.xwayland ? " [XWayland]" : ""}` : ""
                        }
                    }

                    // Hover quick-close (×) button on top-right of thumbnail
                    Rectangle {
                        id: quickCloseBtn
                        visible: (Config.options.overview.showQuickClose ?? true)
                            && (preview.hovered || closeBtnArea.containsMouse)
                            && !preview.Drag.active
                            && preview.width >= 54 && preview.height >= 36
                        anchors { top: parent.top; right: parent.right; margins: 4 }
                        width: 20; height: 20; radius: 10
                        z: 10
                        color: closeBtnArea.containsMouse
                            ? Appearance.m3colors.m3error
                            : Qt.alpha(Appearance.m3colors.m3surfaceContainerLowest, 0.88)
                        border.width: 1
                        border.color: closeBtnArea.containsMouse ? Appearance.m3colors.m3error : Qt.rgba(1, 1, 1, 0.22)
                        Behavior on color { ColorAnimation { duration: 110 } }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 13
                            color: closeBtnArea.containsMouse ? Appearance.m3colors.m3onError : Appearance.m3colors.m3onSurface
                        }
                        MouseArea {
                            id: closeBtnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: preview.hovered = true
                            onClicked: mouse => {
                                mouse.accepted = true;
                                if (preview.windowData?.address)
                                    Hyprland.dispatch(`hl.dsp.window.close({window = "address:${preview.windowData.address}"})`);
                            }
                        }
                    }
                }
            }

            // Occupied workspace caption badges (top-left, clear of bottom window titles) + drag-to-swap handle!
            Repeater {
                model: root.visibleWorkspaces
                delegate: Rectangle {
                    id: wsBadge
                    required property var modelData
                    required property int index
                    readonly property int ws: modelData.id
                    readonly property int count: HyprlandData.windowStatsByWorkspace[ws]?.count ?? 0
                    visible: !modelData.isNewSlot && count > 0

                    readonly property real restX: (root.workspaceImplicitWidth + root.workspaceSpacing) * root.slotCol(index) + 6
                    readonly property real restY: (root.workspaceImplicitHeight + root.workspaceSpacing) * root.slotRow(index) + 6
                    x: restX
                    y: restY
                    width: Math.min(badgeRow.implicitWidth + 12, Math.max(24, root.workspaceImplicitWidth - 12))
                    height: 19
                    radius: 9.5
                    z: Drag.active ? root.windowDraggingZ : (root.windowZ + 6)
                    color: Drag.active
                        ? Appearance.m3colors.m3tertiaryContainer
                        : Qt.alpha(Appearance.m3colors.m3surfaceContainerLowest, swapArea.containsMouse ? 0.92 : 0.76)
                    border.width: Drag.active || swapArea.containsMouse ? 1 : 0
                    border.color: Drag.active
                        ? Appearance.m3colors.m3tertiary
                        : Appearance.m3colors.m3primary

                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2

                    Row {
                        id: badgeRow
                        anchors.centerIn: parent
                        spacing: 3
                        MaterialSymbol {
                            visible: swapArea.containsMouse || wsBadge.Drag.active
                            anchors.verticalCenter: parent.verticalCenter
                            text: "swap_horiz"
                            iconSize: 12
                            color: wsBadge.Drag.active ? Appearance.m3colors.m3onTertiaryContainer : Appearance.m3colors.m3primary
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: (swapArea.containsMouse || wsBadge.Drag.active)
                                ? (wsBadge.ws + " · " + wsBadge.count)
                                : String(wsBadge.ws)
                            textFormat: Text.PlainText
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            color: wsBadge.Drag.active ? Appearance.m3colors.m3onTertiaryContainer : Appearance.m3colors.m3onSurface
                        }
                    }

                    MouseArea {
                        id: swapArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        drag.target: wsBadge
                        onPressed: mouse => {
                            root.contextMenuWindow = null;
                            root.swappingFromWorkspace = wsBadge.ws;
                            wsBadge.Drag.active = true;
                            wsBadge.Drag.source = wsBadge;
                            wsBadge.Drag.hotSpot.x = mouse.x;
                            wsBadge.Drag.hotSpot.y = mouse.y;
                        }
                        onReleased: {
                            const src = root.swappingFromWorkspace;
                            const dst = root.draggingTargetWorkspace;
                            wsBadge.Drag.active = false;
                            root.swappingFromWorkspace = -1;
                            root.draggingTargetWorkspace = -1;
                            wsBadge.x = wsBadge.restX;
                            wsBadge.y = wsBadge.restY;
                            if (src > 0 && dst > 0 && src !== dst)
                                root.swapWorkspaces(src, dst);
                        }
                        onClicked: {
                            GlobalStates.overviewOpen = false;
                            Hyprland.dispatch(`hl.dsp.focus({ workspace = ${wsBadge.ws} })`);
                        }

                        StyledToolTip {
                            extraVisibleCondition: false
                            alternativeVisibleCondition: swapArea.containsMouse && !wsBadge.Drag.active
                            text: "Click to focus WS " + wsBadge.ws + " · Drag onto another workspace to swap all windows"
                        }
                    }
                }
            }

            // Focused workspace vibrant highlight frame
            Rectangle {
                id: focusedWorkspaceIndicator
                readonly property int activeSlotIdx: root.workspaceIndexMap[root.effectiveActiveWorkspaceId] ?? -1
                visible: activeSlotIdx >= 0
                property int rowIndex: activeSlotIdx >= 0 ? root.slotRow(activeSlotIdx) : 0
                property int colIndex: activeSlotIdx >= 0 ? root.slotCol(activeSlotIdx) : 0
                x: (root.workspaceImplicitWidth + root.workspaceSpacing) * colIndex
                y: (root.workspaceImplicitHeight + root.workspaceSpacing) * rowIndex
                z: root.windowZ + 4
                width: root.workspaceImplicitWidth
                height: root.workspaceImplicitHeight
                color: Qt.alpha(root.activeBorderColor, 0.06)
                property bool workspaceAtLeft: colIndex === 0
                property bool workspaceAtRight: colIndex === root.gridColumns - 1
                property bool workspaceAtTop: rowIndex === 0
                property bool workspaceAtBottom: rowIndex === root.gridRows - 1
                topLeftRadius: (workspaceAtLeft && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                topRightRadius: (workspaceAtRight && workspaceAtTop) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                bottomLeftRadius: (workspaceAtLeft && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                bottomRightRadius: (workspaceAtRight && workspaceAtBottom) ? root.largeWorkspaceRadius : root.smallWorkspaceRadius
                border.width: 2
                border.color: root.activeBorderColor
                Behavior on x { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
                Behavior on y { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
            }
        }

        // --- QUIET CONTEXTUAL FOOTER (only whispers hovered window title in daily view; full edit hint + corner resize grip in Edit Mode) ---
        RowLayout {
            id: footerBar
            z: 5
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                leftMargin: overviewBackground.padding
                rightMargin: overviewBackground.padding
                bottomMargin: root.customizeOpen ? (overviewBackground.padding - 2) : 10
            }
            height: overviewBackground.footerHeight
            spacing: 8

            // Whisper-clean single line in daily view (appears on window hover); structured edit bar in Edit Mode
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: root.customizeOpen || root.resizingTiles ? 26 : 20
                radius: height / 2
                color: (root.customizeOpen || root.resizingTiles) ? Appearance.liquidGlass.panelChipColor : "transparent"
                border.width: (root.customizeOpen || root.resizingTiles) ? 1 : 0
                border.color: root.resizingTiles ? Qt.alpha(Appearance.m3colors.m3primary, 0.55) : Appearance.liquidGlass.panelChipBorderColor
                opacity: overviewBackground.showFooterStrip ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

                RowLayout {
                    anchors { fill: parent; leftMargin: root.customizeOpen ? 10 : 2; rightMargin: root.customizeOpen ? 10 : 2 }
                    spacing: 6

                    MaterialSymbol {
                        visible: root.resizingTiles || root.hoveredWindowData !== null || root.customizeOpen
                        text: root.resizingTiles ? "open_in_full"
                            : root.hoveredWindowData ? "web_asset"
                            : "edit"
                        iconSize: 13
                        color: (root.resizingTiles || root.hoveredWindowData) ? Appearance.m3colors.m3primary : Appearance.m3colors.m3onSurfaceVariant
                    }

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        font.pixelSize: 11
                        font.weight: (root.resizingTiles || root.hoveredWindowData) ? Font.Medium : Font.Normal
                        color: (root.resizingTiles || root.hoveredWindowData) ? Appearance.m3colors.m3onSurface : Appearance.m3colors.m3onSurfaceVariant
                        text: {
                            if (root.resizingTiles) {
                                return "Resizing workspace tiles: " + root.workspaceImplicitWidth + "×" + root.workspaceImplicitHeight
                                    + " px (" + Math.round(root.scaleX * 100) + "%) — release to save";
                            }
                            if (root.hoveredWindowData) {
                                const w = root.hoveredWindowData;
                                const flags = [];
                                if (w.floating) flags.push("Floating");
                                if (w.pinned) flags.push("Pinned");
                                if ((w.fullscreen ?? 0) > 0) flags.push("Fullscreen");
                                if (w.xwayland) flags.push("XWayland");
                                const meta = "WS " + (w.workspace?.id ?? "?")
                                    + (w.class ? " · " + w.class : "")
                                    + (flags.length ? " · " + flags.join(", ") : "");
                                return (w.title || w.class || "Window") + "   ·   " + meta;
                            }
                            return "Edit mode · Drag header to move · Drag corner grip or Ctrl+Scroll to resize · Right-click windows for actions";
                        }
                    }
                }
            }

            // Bottom-right live diagonal resize grip — shown in Edit Mode only!
            Rectangle {
                id: resizeGrip
                visible: root.customizeOpen && (Config.options.overview.showInlineControls !== false)
                implicitWidth: 26
                implicitHeight: 26
                radius: 13
                color: resizeGripArea.pressed || resizeGripArea.containsMouse
                    ? Appearance.m3colors.m3primaryContainer
                    : Appearance.liquidGlass.panelChipColor
                border.width: 1
                border.color: resizeGripArea.pressed || resizeGripArea.containsMouse
                    ? Appearance.m3colors.m3primary
                    : Appearance.liquidGlass.panelChipBorderColor
                Behavior on color { ColorAnimation { duration: 110 } }

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "open_in_full"
                    rotation: 90
                    iconSize: 14
                    color: resizeGripArea.pressed || resizeGripArea.containsMouse
                        ? Appearance.m3colors.m3onPrimaryContainer
                        : Appearance.m3colors.m3onSurface
                }

                MouseArea {
                    id: resizeGripArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.SizeFDiagCursor
                    property real startGlobalX: 0
                    property real startGlobalY: 0
                    property real startTileW: 200

                    onPressed: mouse => {
                        root.contextMenuWindow = null;
                        const ref = root.QsWindow.window?.contentItem ?? root.parent;
                        const pt = mapToItem(ref, mouse.x, mouse.y);
                        startGlobalX = pt.x;
                        startGlobalY = pt.y;
                        startTileW = root.workspaceImplicitWidth;
                        root.liveResizeScale = startTileW / Math.max(1, root.usableWidth);
                        root.resizingTiles = true;
                    }
                    onPositionChanged: mouse => {
                        if (!pressed) return;
                        const ref = root.QsWindow.window?.contentItem ?? root.parent;
                        const pt = mapToItem(ref, mouse.x, mouse.y);
                        const dxPerTile = (pt.x - startGlobalX) / Math.max(1, root.gridColumns);
                        const dyPerTile = ((pt.y - startGlobalY) * root.tileAspectRatio) / Math.max(1, root.gridRows);
                        const deltaW = Math.abs(dxPerTile) >= Math.abs(dyPerTile) ? dxPerTile : dyPerTile;
                        const nextTileW = Math.max(72, Math.min(root.maxTileWidthCombined, startTileW + deltaW));
                        root.liveResizeScale = Math.max(0.06, Math.min(0.45, nextTileW / Math.max(1, root.usableWidth)));
                    }
                    onReleased: {
                        if (root.liveResizeScale > 0) {
                            Config.options.overview.tileWidth = 0;
                            Config.options.overview.scale = Math.round(root.liveResizeScale * 100) / 100;
                        }
                        root.resizingTiles = false;
                        root.liveResizeScale = 0;
                    }

                    StyledToolTip {
                        extraVisibleCondition: false
                        alternativeVisibleCondition: resizeGripArea.containsMouse && !resizeGripArea.pressed
                        text: "Drag to resize workspace preview views (" + root.workspaceImplicitWidth + "×" + root.workspaceImplicitHeight + " px)"
                    }
                }
            }
        }

        // --- RIGHT-CLICK WINDOW CONTEXT ACTION POPOVER ---
        Rectangle {
            id: windowContextMenu
            visible: root.contextMenuWindow !== null
            z: 50
            x: root.contextMenuX
            y: root.contextMenuY
            width: 226
            height: ctxCol.implicitHeight + 14
            radius: 16
            color: Qt.alpha(Appearance.m3colors.m3surfaceContainerHigh, 0.96)
            border.width: 2
            border.color: Qt.alpha(Appearance.m3colors.m3primary, 0.45)

            ColumnLayout {
                id: ctxCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 7 }
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8; Layout.rightMargin: 8; Layout.topMargin: 2; Layout.bottomMargin: 4
                    text: root.contextMenuWindow ? (root.contextMenuWindow.title || root.contextMenuWindow.class || "Window") : ""
                    textFormat: Text.PlainText
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    color: Appearance.m3colors.m3primary
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Appearance.liquidGlass.panelChipBorderColor }

                OverviewContextRow {
                    iconName: "open_in_browser"
                    labelText: "Focus window"
                    onClicked: {
                        const addr = root.contextMenuWindow?.address;
                        root.contextMenuWindow = null;
                        if (addr) {
                            GlobalStates.overviewOpen = false;
                            Hyprland.dispatch(`hl.dsp.focus({ window = "address:${addr}" })`);
                        }
                    }
                }
                OverviewContextRow {
                    iconName: "picture_in_picture_alt"
                    labelText: root.contextMenuWindow?.floating ? "Tile window" : "Float window"
                    onClicked: {
                        const addr = root.contextMenuWindow?.address;
                        root.contextMenuWindow = null;
                        if (addr) Hyprland.dispatch(`hl.dsp.window.float({ action = "toggle", window = "address:${addr}" })`);
                    }
                }
                OverviewContextRow {
                    iconName: "keep"
                    labelText: root.contextMenuWindow?.pinned ? "Unpin window" : "Pin across workspaces"
                    onClicked: {
                        const addr = root.contextMenuWindow?.address;
                        root.contextMenuWindow = null;
                        if (addr) Hyprland.dispatch(`hl.dsp.window.pin({ window = "address:${addr}" })`);
                    }
                }
                OverviewContextRow {
                    visible: (root.contextMenuWindow?.workspace?.id ?? -1) !== root.effectiveActiveWorkspaceId
                    iconName: "move_to_inbox"
                    labelText: "Bring to current (WS " + root.effectiveActiveWorkspaceId + ")"
                    onClicked: {
                        const addr = root.contextMenuWindow?.address;
                        root.contextMenuWindow = null;
                        if (addr) Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${root.effectiveActiveWorkspaceId}, follow = false, window = "address:${addr}" })`);
                    }
                }
                OverviewContextRow {
                    iconName: "add_to_queue"
                    labelText: "Move to new empty (WS " + root.firstEmptyWorkspaceId + ")"
                    onClicked: {
                        const addr = root.contextMenuWindow?.address;
                        const dest = root.firstEmptyWorkspaceId;
                        root.contextMenuWindow = null;
                        if (addr) Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${dest}, follow = false, window = "address:${addr}" })`);
                    }
                }
                OverviewContextRow {
                    iconName: "layers"
                    labelText: "Send to scratchpad"
                    onClicked: {
                        const addr = root.contextMenuWindow?.address;
                        root.contextMenuWindow = null;
                        if (addr) Hyprland.dispatch(`hl.dsp.window.move({ workspace = "special:special", follow = false, window = "address:${addr}" })`);
                    }
                }
                Repeater {
                    model: HyprlandData.monitors.filter(m => m && m.id !== (root.contextMenuWindow?.monitor ?? -1))
                    delegate: OverviewContextRow {
                        required property var modelData
                        iconName: "monitor"
                        labelText: "Send to " + (modelData.name || "other display")
                        onClicked: {
                            const addr = root.contextMenuWindow?.address;
                            const targetWs = modelData.activeWorkspace?.id ?? 1;
                            root.contextMenuWindow = null;
                            if (addr) Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${targetWs}, follow = false, window = "address:${addr}" })`);
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Appearance.liquidGlass.panelChipBorderColor }

                OverviewContextRow {
                    iconName: "close"
                    labelText: "Close window"
                    destructive: true
                    onClicked: {
                        const addr = root.contextMenuWindow?.address;
                        root.contextMenuWindow = null;
                        if (addr) Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${addr}" })`);
                    }
                }
            }
        }
    }
}
