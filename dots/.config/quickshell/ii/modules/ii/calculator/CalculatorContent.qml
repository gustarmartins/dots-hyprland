pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "../../common/functions/MathEval.js" as MathEval
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Item {
    id: root
    property bool compact: false
    signal closeRequested()

    property string expression: ""
    property string liveResult: ""
    property string lastAnswer: ""
    property bool copiedFlash: false

    implicitWidth: compact ? 340 : Math.min(820, (QsWindow?.window?.screen?.width ?? 1920) * 0.52)
    implicitHeight: compact ? mainCol.implicitHeight : (QsWindow?.window?.screen?.height ?? 1080) * 0.65

    function focusInput() {
        exprField.forceActiveFocus();
        exprField.cursorPosition = exprField.text.length;
    }

    function recompute() {
        qalcTimer.stop();
        if (qalcProc.running) qalcProc.running = false;
        const expr = root.expression.trim();
        if (!expr) {
            root.liveResult = "";
            return;
        }
        const instant = MathEval.evaluate(expr, false);
        if (instant !== null) {
            root.liveResult = instant;
            return;
        }
        // Fall back to qalc for unit/currency conversions (e.g. "64 GiB to GB")
        qalcTimer.restart();
    }

    function insertToken(tok) {
        const pos = exprField.cursorPosition;
        const cur = root.expression;
        root.expression = cur.slice(0, pos) + tok + cur.slice(pos);
        exprField.cursorPosition = pos + tok.length;
        exprField.forceActiveFocus();
    }

    function backspace() {
        const pos = exprField.cursorPosition;
        if (pos <= 0) return;
        const cur = root.expression;
        root.expression = cur.slice(0, pos - 1) + cur.slice(pos);
        exprField.cursorPosition = pos - 1;
        exprField.forceActiveFocus();
    }

    function clearAll() {
        root.expression = "";
        root.liveResult = "";
        exprField.forceActiveFocus();
    }

    function commitResult() {
        const expr = root.expression.trim();
        if (!expr) return;
        let res = root.liveResult;
        if (!res) {
            const instant = MathEval.evaluate(expr, false);
            if (instant !== null) res = instant;
        }
        if (!res) return;
        root.lastAnswer = res;
        const prev = GlobalStates.calculatorHistory ?? [];
        const entry = { expr: expr, result: res };
        const next = [entry].concat(prev.filter(h => !(h.expr === expr && h.result === res))).slice(0, 20);
        GlobalStates.calculatorHistory = next;
        root.expression = res;
        exprField.cursorPosition = res.length;
        exprField.forceActiveFocus();
    }

    function copyResult() {
        const value = root.liveResult || root.expression.trim();
        if (!value) return;
        Quickshell.clipboardText = value;
        root.copiedFlash = true;
        copiedTimer.restart();
    }

    onExpressionChanged: recompute()

    Timer {
        id: copiedTimer
        interval: 1200
        onTriggered: root.copiedFlash = false
    }

    Timer {
        id: qalcTimer
        interval: 220
        onTriggered: {
            const expr = root.expression.trim();
            if (!expr) return;
            qalcProc.pendingExpr = expr;
            qalcProc.command = ["qalc", "-t", MathEval.normalizeForQalc(expr)];
            qalcProc.running = true;
        }
    }

    Process {
        id: qalcProc
        property string pendingExpr: ""
        stdout: SplitParser {
            onRead: data => {
                if (qalcProc.pendingExpr === root.expression.trim()) {
                    const out = data.trim();
                    if (out && !out.startsWith("error:")) {
                        root.liveResult = out;
                    }
                }
            }
        }
    }

    readonly property var sciButtons: [
        { label: "(", token: "(" },
        { label: ")", token: ")" },
        { label: "^", token: "^" },
        { label: "√", token: "sqrt(" },
        { label: "π", token: "pi" },
        { label: "%", token: "%" },
    ]

    readonly property var padButtons: [
        { label: "C", action: "clear", tone: "danger" },
        { label: "⌫", action: "back", tone: "secondary" },
        { label: "Ans", action: "ans", tone: "secondary" },
        { label: "÷", token: " / ", tone: "op" },

        { label: "7", token: "7" },
        { label: "8", token: "8" },
        { label: "9", token: "9" },
        { label: "×", token: " * ", tone: "op" },

        { label: "4", token: "4" },
        { label: "5", token: "5" },
        { label: "6", token: "6" },
        { label: "−", token: " - ", tone: "op" },

        { label: "1", token: "1" },
        { label: "2", token: "2" },
        { label: "3", token: "3" },
        { label: "+", token: " + ", tone: "op" },

        { label: "0", token: "0" },
        { label: ".", token: "." },
        { label: ",", token: "," },
        { label: "=", action: "commit", tone: "primary" },
    ]

    RowLayout {
        id: outerRow
        anchors.fill: parent
        spacing: 16

        ColumnLayout {
            id: mainCol
            Layout.fillWidth: true
            Layout.fillHeight: !root.compact
            Layout.preferredWidth: root.compact ? 340 : 380
            spacing: 10

            // Display card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: displayCol.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1
                border.width: 1
                border.color: Appearance.colors.colLayer0Border

                ColumnLayout {
                    id: displayCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6

                    TextField {
                        id: exprField
                        Layout.fillWidth: true
                        text: root.expression
                        onTextChanged: if (root.expression !== text) root.expression = text
                        placeholderText: Translation.tr("Type math (e.g. 131072 * 1,25 or 64 GiB to GB)")
                        placeholderTextColor: Appearance.colors.colSubtext
                        color: Appearance.colors.colOnLayer1
                        selectionColor: Appearance.colors.colSecondaryContainer
                        selectedTextColor: Appearance.colors.colOnSecondaryContainer
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: root.compact ? 17 : 20
                        background: null
                        padding: 2
                        Keys.onReturnPressed: root.commitResult()
                        Keys.onEnterPressed: root.commitResult()
                        Keys.onEscapePressed: root.closeRequested()
                        Keys.onPressed: event => {
                            if (event.modifiers === Qt.ControlModifier && event.key === Qt.Key_C && selectedText === "") {
                                root.copyResult();
                                event.accepted = true;
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideLeft
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: root.compact ? 24 : 28
                            font.weight: Font.DemiBold
                            color: root.liveResult ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                            text: root.liveResult ? `= ${root.liveResult}` : "= 0"
                        }

                        RippleButton {
                            implicitWidth: 34
                            implicitHeight: 34
                            buttonRadius: Appearance.rounding.small
                            colBackground: root.copiedFlash
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colLayer2
                            onClicked: root.copyResult()
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: root.copiedFlash ? "check" : "content_copy"
                                iconSize: 18
                                color: root.copiedFlash
                                    ? Appearance.colors.colOnPrimary
                                    : Appearance.colors.colOnLayer2
                            }
                        }
                    }
                }
            }

            // Scientific row
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: root.sciButtons
                    delegate: RippleButton {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: root.compact ? 32 : 36
                        buttonRadius: Appearance.rounding.small
                        colBackground: Appearance.colors.colLayer1
                        onClicked: root.insertToken(modelData.token)
                        contentItem: StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: modelData.label
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.normal
                            color: Appearance.colors.colOnLayer1
                        }
                    }
                }
            }

            // Main keypad
            GridLayout {
                Layout.fillWidth: true
                columns: 4
                columnSpacing: 6
                rowSpacing: 6

                Repeater {
                    model: root.padButtons
                    delegate: RippleButton {
                        required property var modelData
                        readonly property string tone: modelData.tone ?? "num"
                        Layout.fillWidth: true
                        implicitHeight: root.compact ? 42 : 48
                        buttonRadius: Appearance.rounding.small
                        colBackground: tone === "primary" ? Appearance.colors.colPrimary
                            : tone === "op" ? Appearance.colors.colSecondaryContainer
                            : tone === "danger" ? ColorUtils.transparentize(Appearance.m3colors.m3errorContainer, 0.15)
                            : tone === "secondary" ? Appearance.colors.colLayer2
                            : Appearance.colors.colLayer1
                        onClicked: {
                            if (modelData.action === "clear") root.clearAll();
                            else if (modelData.action === "back") root.backspace();
                            else if (modelData.action === "ans") { if (root.lastAnswer) root.insertToken(root.lastAnswer); }
                            else if (modelData.action === "commit") root.commitResult();
                            else if (modelData.token !== undefined) root.insertToken(modelData.token);
                        }
                        contentItem: StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: modelData.label
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: root.compact ? 16 : 18
                            font.weight: (tone === "primary" || tone === "op") ? Font.DemiBold : Font.Medium
                            color: tone === "primary" ? Appearance.colors.colOnPrimary
                                : tone === "op" ? Appearance.colors.colOnSecondaryContainer
                                : tone === "danger" ? Appearance.m3colors.m3onErrorContainer
                                : Appearance.colors.colOnLayer1
                        }
                    }
                }
            }

            // Compact inline history strip (shown only in Bar popup when history is non-empty)
            ColumnLayout {
                visible: root.compact && (GlobalStates.calculatorHistory?.length ?? 0) > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        text: Translation.tr("Recent")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    Item { Layout.fillWidth: true }
                    RippleButton {
                        implicitWidth: clearTxt.implicitWidth + 12
                        implicitHeight: 22
                        buttonRadius: Appearance.rounding.small
                        colBackground: "transparent"
                        onClicked: GlobalStates.calculatorHistory = []
                        contentItem: StyledText {
                            id: clearTxt
                            anchors.centerIn: parent
                            text: Translation.tr("Clear")
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                Repeater {
                    model: (GlobalStates.calculatorHistory ?? []).slice(0, 3)
                    delegate: RippleButton {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 28
                        buttonRadius: Appearance.rounding.small
                        colBackground: Appearance.colors.colLayer1
                        onClicked: {
                            root.expression = modelData.result;
                            root.focusInput();
                        }
                        contentItem: RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: modelData.expr
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }
                            StyledText {
                                text: `= ${modelData.result}`
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: Appearance.colors.colPrimary
                            }
                        }
                    }
                }
            }
        }

        // Full side history pane in Cheatsheet tab mode
        Rectangle {
            visible: !root.compact
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 220
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: Appearance.colors.colLayer0Border

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        text: Translation.tr("History")
                        font.pixelSize: Appearance.font.pixelSize.title
                        color: Appearance.colors.colOnLayer1
                    }
                    Item { Layout.fillWidth: true }
                    RippleButton {
                        visible: (GlobalStates.calculatorHistory?.length ?? 0) > 0
                        implicitWidth: clearFullTxt.implicitWidth + 14
                        implicitHeight: 26
                        buttonRadius: Appearance.rounding.small
                        colBackground: Appearance.colors.colLayer2
                        onClicked: GlobalStates.calculatorHistory = []
                        contentItem: StyledText {
                            id: clearFullTxt
                            anchors.centerIn: parent
                            text: Translation.tr("Clear")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer2
                        }
                    }
                }

                StyledText {
                    visible: (GlobalStates.calculatorHistory?.length ?? 0) === 0
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: Translation.tr("Press Enter or = to save calculations here. Click any entry to reuse its result, or Ctrl+C to copy.\n\nSupports decimal commas (131072 * 1,25), hex/bin (0xff), trig/log, and qalc unit conversions.")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }

                StyledFlickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: histCol.implicitHeight
                    clip: true

                    ColumnLayout {
                        id: histCol
                        width: parent.width
                        spacing: 6

                        Repeater {
                            model: GlobalStates.calculatorHistory ?? []
                            delegate: RippleButton {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: histItemCol.implicitHeight + 12
                                buttonRadius: Appearance.rounding.small
                                colBackground: Appearance.colors.colLayer2
                                onClicked: {
                                    root.expression = modelData.result;
                                    root.focusInput();
                                }
                                contentItem: ColumnLayout {
                                    id: histItemCol
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    spacing: 2
                                    StyledText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: modelData.expr
                                        font.family: Appearance.font.family.monospace
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignRight
                                        elide: Text.ElideLeft
                                        text: `= ${modelData.result}`
                                        font.family: Appearance.font.family.monospace
                                        font.pixelSize: Appearance.font.pixelSize.large
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colPrimary
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
