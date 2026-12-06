pragma ComponentBehavior: Bound

import "periodic_table.js" as PTable
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

Item {
    id: root
    readonly property var elements: PTable.elements
    readonly property var series: PTable.series
    property real spacing: 6
    property string hoveredFamily: ""
    property string pinnedFamily: ""
    readonly property string activeFamily: hoveredFamily !== "" ? hoveredFamily : pinnedFamily
    readonly property bool isDark: Appearance.m3colors.darkmode

    implicitWidth: mainLayout.implicitWidth
    implicitHeight: mainLayout.implicitHeight

    Column {
        id: mainLayout
        anchors.centerIn: parent
        spacing: root.spacing

        Repeater { // Main table rows
            model: root.elements

            delegate: Row { // Table cells
                id: tableRow
                spacing: root.spacing
                required property var modelData

                Repeater {
                    model: tableRow.modelData
                    delegate: ElementTile {
                        required property var modelData
                        element: modelData
                        activeFamily: root.activeFamily
                        onClicked: {
                            if (element.type !== "empty") {
                                root.pinnedFamily = (root.pinnedFamily === element.type) ? "" : element.type;
                            }
                        }
                    }
                }
            }
        }

        Item {
            id: gap
            implicitHeight: 20
        }

        Repeater { // Lanthanide & Actinide rows
            model: root.series

            delegate: Row { // Table cells
                id: seriesTableRow
                spacing: root.spacing
                required property var modelData

                Repeater {
                    model: seriesTableRow.modelData
                    delegate: ElementTile {
                        required property var modelData
                        element: modelData
                        activeFamily: root.activeFamily
                        onClicked: {
                            if (element.type !== "empty") {
                                root.pinnedFamily = (root.pinnedFamily === element.type) ? "" : element.type;
                            }
                        }
                    }
                }
            }
        }
    }

    // Interactive color legend nestled in the empty columns (cols 3-12, rows 1-3)
    Flow {
        id: legend
        x: mainLayout.x + (70 + root.spacing) * 2 + 12
        y: mainLayout.y + 8
        width: (70 + root.spacing) * 10 - 24
        spacing: 8

        Repeater {
            model: PTable.familyOrder
            delegate: Rectangle {
                id: chip
                required property string modelData
                readonly property var fam: PTable.families[modelData]
                readonly property bool isSelected: root.activeFamily === modelData
                readonly property color chipBg: root.isDark ? fam.darkBg : fam.lightBg
                readonly property color chipBorder: root.isDark ? fam.darkBorder : fam.lightBorder
                readonly property color chipAccent: root.isDark ? fam.darkAccent : fam.lightAccent

                radius: Appearance.rounding.small
                implicitWidth: chipRow.implicitWidth + 18
                implicitHeight: 30
                color: isSelected
                    ? (root.isDark ? fam.darkHover : fam.lightHover)
                    : chipBg
                border.width: isSelected ? 1.5 : 1
                border.color: ColorUtils.transparentize(chipBorder, isSelected ? 0.05 : 0.40)
                opacity: (root.activeFamily !== "" && !isSelected) ? 0.45 : 1.0

                Behavior on opacity {
                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                }

                Row {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 7

                    Rectangle {
                        width: 10
                        height: 10
                        radius: 5
                        anchors.verticalCenter: parent.verticalCenter
                        color: chip.chipAccent
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: chip.fam.label
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: chip.isSelected ? Font.DemiBold : Font.Normal
                        color: root.isDark ? "#ECEFF4" : "#2E3440"
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.hoveredFamily = chip.modelData
                    onExited: if (root.hoveredFamily === chip.modelData) root.hoveredFamily = ""
                    onClicked: root.pinnedFamily = (root.pinnedFamily === chip.modelData) ? "" : chip.modelData
                }
            }
        }
    }
}
