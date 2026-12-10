"""Check the quota output's actual QTextDocument without opening a window."""
import os
from pathlib import Path
import tempfile
import unittest

os.environ["QT_QPA_PLATFORM"] = "offscreen"
from PySide6.QtCore import QUrl
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlComponent, QQmlEngine, QJSValue
from PySide6.QtQuick import QQuickItem


class QuotaResultText(unittest.TestCase):
    def test_report_error_clear_and_second_report_use_visible_text(self):
        app = QGuiApplication.instance() or QGuiApplication([])
        shell = Path(__file__).resolve().parents[1]/"dots/.config/quickshell/ii"
        panel = (shell/"modules/ii/sidebarRight/quickToggles/BuildQuotaPanel.qml").read_text()
        pos = panel.index('    StyledTextArea {\n        objectName: "quotaResult"')
        result = panel[pos:panel.rindex("}")].replace("StyledTextArea {", "TextArea {", 1)
        result = result.replace('objectName: "quotaResult"', 'objectName: "quotaResult"\n function visiblePlainText() { return getText(0, length) }')
        result = result.replace("StringUtils.escapeHtml", "root.escapeHtml").replace("BuildQuota.error", "root.problem")
        result = result.replace("Appearance.rounding.small", "4")
        for field, value in (("m3onSurfaceVariant", "#bbbbbb"), ("m3onSurface", "#eeeeee"),
                             ("m3primary", "#aaaaff"), ("m3surfaceContainer", "#181818"), ("m3outlineVariant", "#555555")):
            result = result.replace("Appearance.m3colors." + field, '"' + value + '"')
        js = (shell/"modules/common/functions/StringUtils.qml").read_text()
        escape = js[js.index("    function escapeHtml(str)"):].split("\n    }", 1)[0] + "\n    }"
        source = '''import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
Item {
 id: root
 property var jobReport: null
 property var displayedJob: null
 property string response: ""
 property string problem: ""
''' + escape + "\n" + result + "\n}"
        engine = QQmlEngine()
        with tempfile.TemporaryDirectory() as temp:
            fixture = Path(temp)/"Report.qml"; fixture.write_text(source)
            loader = QQmlComponent(engine, QUrl.fromLocalFile(str(fixture)))
            root = loader.create()
            self.assertIsNotNone(root, [e.toString() for e in loader.errors()])
            item = root.findChild(QQuickItem, "quotaResult")
            def visible_text():
                app.processEvents()
                return item.visiblePlainText().replace("\u2029", "\n")
            job = {"label":"ninja · PID 42", "project":"Game & <Release>", "facts":[["CPU choice","Boost"]]}
            for _ in range(2):
                root.setProperty("jobReport", {"title":"Build CPU cap removed","summary":"Boost applied."})
                root.setProperty("displayedJob", job)
                self.assertIn("Build CPU cap removed", visible_text())
                self.assertIn("Game & <Release>", visible_text())
                root.setProperty("jobReport", QJSValue(QJSValue.NullValue))
                root.setProperty("displayedJob", QJSValue(QJSValue.NullValue))
                self.assertEqual(visible_text(), "")
                self.assertFalse(item.isVisible())
                root.setProperty("response", "First line\nSecond <literal> & value")
                self.assertEqual(visible_text(), "First line\nSecond <literal> & value")
                root.setProperty("response", "")
                root.setProperty("problem", "Build <42> already exited")
                self.assertEqual(visible_text(), "Build <42> already exited")
                root.setProperty("problem", "")
                self.assertEqual(visible_text(), "")
                self.assertFalse(item.isVisible())
