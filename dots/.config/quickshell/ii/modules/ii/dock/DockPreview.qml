pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.widgets

PopupWindow {
    id: popup
    required property Item button
    required property int inward
    signal selected()
    readonly property bool hovered: pointer.hovered
    readonly property var windows: button?.app?.toplevels ?? []
    readonly property int cardWidth: Math.min(192, Math.max(96, (button?.QsWindow.window?.screen?.width ?? 600) - 24))
    visible: !!button && windows.length > 0
    color: "transparent"
    anchor.item: button
    anchor.edges: inward
    anchor.gravity: inward
    anchor.adjustment: PopupAdjustment.Slide
    onButtonChanged: if (button) Qt.callLater(() => anchor.updateAnchor())
    implicitWidth: Math.min((cardWidth + 4) * windows.length + 8, Math.max(100, (button?.QsWindow.window?.screen?.width ?? 600) - 16))
    implicitHeight: 148

    GlassSurface {
        anchors.fill: parent
        radius: Appearance.rounding.normal
        surfaceRole: "popup"
        baseColor: Appearance.liquidGlass.panelGlassBaseColor
        surfaceOpacity: Math.max(0.68, Appearance.liquidGlass.barBaseOpacity)
    }
    HoverHandler { id: pointer; blocking: false }
    ListView {
        id: cards
        anchors.fill: parent
        anchors.margins: 6
        clip: true
        orientation: ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        spacing: 4
        model: popup.windows
        ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }
        WheelHandler {
            enabled: cards.contentWidth > cards.width
            onWheel: event => {
                const delta = event.pixelDelta.x || event.pixelDelta.y || (event.angleDelta.x || event.angleDelta.y);
                cards.contentX = Math.max(0, Math.min(cards.contentWidth - cards.width, cards.contentX - delta));
                event.accepted = true;
            }
        }
        delegate: Item {
            id: card
            required property var modelData
            width: popup.cardWidth
            height: cards.height
            RippleButton {
                anchors.fill: parent
                Accessible.name: card.modelData?.title || popup.button?.label || "Window"
                onClicked: { card.modelData?.activate(); popup.selected(); }
                middleClickAction: () => card.modelData?.close()
                contentItem: Item {
                    ScreencopyView {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 14
                        captureSource: card.modelData
                        live: popup.visible
                        paintCursor: false
                        constraintSize: Qt.size(card.width - 12, card.height - 38)
                    }
                }
            }
            StyledText {
                anchors { left: parent.left; leftMargin: 6; right: close.left; top: parent.top; topMargin: 6 }
                text: card.modelData?.title || popup.button?.label || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.liquidGlass.barForegroundColor
            }
            RippleButton {
                id: close
                anchors { right: parent.right; top: parent.top }
                width: 28; height: 28
                Accessible.name: "Close window"
                onClicked: card.modelData?.close()
                contentItem: MaterialSymbol {
                    text: "close"; iconSize: 16
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    color: Appearance.liquidGlass.barForegroundColor
                }
            }
        }
    }
}
