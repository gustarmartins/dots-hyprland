pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings

SettingsButton {
    id: root
    property var model: []
    property string textRole: ""
    property string title: "Choose an option"
    property bool alphabetical: false
    property int chosenIndex: 0
    property int currentIndex: chosenIndex
    readonly property int count: model?.length ?? 0
    readonly property string currentText: labelAt(currentIndex)
    property string displayText: currentText
    readonly property alias popup: sheet
    signal activated(int index)
    signal choiceUnavailable()

    function labelAt(index) {
        if (index < 0 || index >= count) return "";
        const entry = model[index];
        return String((textRole ? entry[textRole] : entry) ?? "");
    }
    function keyAt(index) {
        const entry = model[index];
        return entry?.key ?? entry?.id ?? entry?.value ?? labelAt(index);
    }
    function selectRow(row) {
        if (!row || !enabled) return;
        let index = row.index;
        if (index < 0 || index >= count || keyAt(index) !== row.key) {
            const matches = Array.from({length:count}, (_, i) => i).filter(i => keyAt(i) === row.key);
            if (matches.length !== 1) { choiceUnavailable(); return; }
            index = matches[0];
        }
        chosenIndex = index;
        sheet.close();
        activated(index);
    }

    Layout.fillWidth: true
    Accessible.name: title + (displayText ? ", " + displayText : "")
    Accessible.role: Accessible.ComboBox
    text: displayText
    onClicked: sheet.open()
    contentItem: RowLayout {
        StyledText {
            Layout.fillWidth: true
            text: root.displayText
            textFormat: Text.PlainText
            color: Appearance.m3colors.m3onSurface
            elide: Text.ElideRight
        }
        MaterialSymbol { text: "unfold_more"; iconSize: 20; color: Appearance.m3colors.m3primary }
    }

    Popup {
        id: sheet
        // Keep pointer, wheel and keyboard events inside the sidebar's grabbed surface.
        popupType: Popup.Item
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(480, Math.max(1, (parent?.width ?? 480) - 40))
        height: Math.min(Math.max(1, (parent?.height ?? 480) - 32), implicitHeight)
        padding: 14
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        property bool nameOrder: root.alphabetical
        readonly property var rows: {
            if (!visible) return [];
            const query = search.text.trim().toLocaleLowerCase();
            const items = [];
            for (let i = 0; i < root.count; i++) {
                const label = root.labelAt(i);
                const key = label.toLocaleLowerCase();
                if (key.includes(query)) items.push({index:i, key:root.keyAt(i), label:label,
                    sortKey:key.replace(/\d+/g, digits => digits.padStart(12, "0"))});
            }
            if (nameOrder) items.sort((a, b) => a.sortKey.localeCompare(b.sortKey) || a.index - b.index);
            return items;
        }

        function move(delta) {
            list.currentIndex = Math.max(0, Math.min(list.count - 1, list.currentIndex + delta));
            list.positionViewAtIndex(list.currentIndex, ListView.Contain);
        }
        onAboutToShow: search.clear()
        onOpened: {
            list.currentIndex = Math.max(0, rows.findIndex(row => row.index === root.currentIndex));
            list.positionViewAtIndex(list.currentIndex, ListView.Contain);
            if (search.visible) search.forceActiveFocus();
            else list.forceActiveFocus();
        }
        background: Rectangle {
            radius: Appearance.rounding.normal
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.color: Appearance.m3colors.m3outlineVariant
        }
        contentItem: ColumnLayout {
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                StyledText { Layout.fillWidth: true; text: root.title; font.weight: Font.DemiBold; elide: Text.ElideRight }
                SettingsButton {
                    visible: root.count > 6 || root.alphabetical
                    text: sheet.nameOrder ? "Order: A–Z" : "Order: Original"
                    Accessible.name: "Change list order, " + text
                    onClicked: { sheet.nameOrder = !sheet.nameOrder; list.currentIndex = 0; list.positionViewAtBeginning(); }
                }
            }
            MaterialTextField {
                id: search
                Layout.fillWidth: true
                visible: root.count > 6 || root.alphabetical
                placeholderText: "Search"
                Accessible.name: "Search " + root.title
                onTextChanged: { list.currentIndex = 0; list.positionViewAtBeginning(); }
                Keys.onDownPressed: sheet.move(1)
                Keys.onUpPressed: sheet.move(-1)
                onAccepted: root.selectRow(sheet.rows[list.currentIndex])
            }
            StyledText {
                visible: !list.count
                Layout.fillWidth: true
                text: search.text ? "No matches" : "No entries available"
                color: Appearance.m3colors.m3onSurfaceVariant
            }
            ListView {
                id: list
                objectName: "policyChoices"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: Math.min(root.count, 8) * 40
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: sheet.rows
                keyNavigationWraps: false
                Keys.onReturnPressed: root.selectRow(sheet.rows[currentIndex])
                Keys.onEnterPressed: root.selectRow(sheet.rows[currentIndex])
                ScrollBar.vertical: StyledScrollBar { policy: list.contentHeight > list.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }
                delegate: ItemDelegate {
                    id: choice
                    required property var modelData
                    required property int index
                    readonly property string itemLabel: modelData.label
                    width: list.width - (list.contentHeight > list.height ? 12 : 0)
                    height: 40
                    highlighted: ListView.isCurrentItem
                    Accessible.name: itemLabel
                    onClicked: root.selectRow(modelData)
                    background: Rectangle {
                        radius: Appearance.rounding.small
                        color: choice.highlighted || choice.hovered ? Appearance.colors.colSecondaryContainer : "transparent"
                    }
                    contentItem: RowLayout {
                        StyledText { Layout.fillWidth: true; text: choice.itemLabel; textFormat: Text.PlainText; elide: Text.ElideRight }
                        MaterialSymbol { visible: choice.modelData.index === root.currentIndex; text: "check"; iconSize: 18; color: Appearance.m3colors.m3primary }
                    }
                }
            }
        }
    }
}
