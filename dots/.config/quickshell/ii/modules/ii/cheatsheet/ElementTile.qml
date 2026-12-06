import "periodic_table.js" as PTable
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick

RippleButton {
    id: root
    required property var element
    property string activeFamily: ""

    readonly property bool isEmpty: element.type === "empty"
    readonly property var family: PTable.families[element.type] ?? null
    readonly property bool isDark: Appearance.m3colors.darkmode
    readonly property bool isDimmed: !isEmpty && activeFamily !== "" && activeFamily !== element.type
    readonly property bool isSpotlit: !isEmpty && activeFamily !== "" && activeFamily === element.type

    readonly property color tileBg: family
        ? (isDark ? family.darkBg : family.lightBg)
        : Appearance.colors.colLayer2
    readonly property color tileHover: family
        ? (isDark ? family.darkHover : family.lightHover)
        : Appearance.colors.colLayer2Hover
    readonly property color tileBorder: family
        ? (isDark ? family.darkBorder : family.lightBorder)
        : "transparent"
    readonly property color tileAccent: family
        ? (isDark ? family.darkAccent : family.lightAccent)
        : Appearance.colors.colSecondary
    readonly property color tileMeta: isDark ? "#D8DEE9" : "#2E3440"

    enabled: !isEmpty
    opacity: isEmpty ? 0 : (isDimmed ? 0.28 : 1.0)
    scale: isSpotlit ? 1.04 : 1.0
    implicitHeight: 70
    implicitWidth: 70
    colBackground: tileBg
    colBackgroundHover: tileHover
    colRipple: ColorUtils.transparentize(tileAccent, 0.72)
    buttonRadius: Appearance.rounding.small

    Behavior on opacity {
        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
    }
    Behavior on scale {
        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
    }

    Rectangle {
        anchors.fill: parent
        radius: root.buttonRadius
        color: "transparent"
        border.width: root.isSpotlit ? 2 : 1
        border.color: root.isEmpty
            ? "transparent"
            : ColorUtils.transparentize(root.tileBorder, root.isSpotlit ? 0.05 : 0.45)
    }

    StyledText {
        id: elementNumber
        anchors {
            top: parent.top
            left: parent.left
            topMargin: 4
            leftMargin: 6
        }
        color: ColorUtils.transparentize(root.tileMeta, 0.15)
        text: root.element.number > 0 ? root.element.number : ""
        font.pixelSize: Appearance.font.pixelSize.smallest
        font.weight: Font.Medium
    }

    StyledText {
        id: elementWeight
        anchors {
            top: parent.top
            right: parent.right
            topMargin: 4
            rightMargin: 5
        }
        color: ColorUtils.transparentize(root.tileMeta, 0.30)
        text: root.element.weight > 0 ? root.element.weight : ""
        font.pixelSize: Appearance.font.pixelSize.smallest
    }

    StyledText {
        id: elementSymbol
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 1
        color: root.tileAccent
        font.pixelSize: Appearance.font.pixelSize.huge
        font.weight: Font.DemiBold
        text: root.element.symbol
    }

    StyledText {
        id: elementName
        anchors {
            bottom: parent.bottom
            bottomMargin: 4
            left: parent.left
            right: parent.right
            leftMargin: 3
            rightMargin: 3
        }
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        font.pixelSize: Appearance.font.pixelSize.smallest
        color: ColorUtils.transparentize(root.tileMeta, 0.12)
        text: root.element.name
    }
}
