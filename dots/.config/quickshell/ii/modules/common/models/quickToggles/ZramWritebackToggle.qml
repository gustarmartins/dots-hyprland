import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.models.quickToggles
import qs.services

QuickToggleModel {
    id: root
    name: Translation.tr("ZRAM writeback")
    property var selection: null
    property string readError: ""

    icon: "save"
    statusText: selection?.label ?? (readError || Translation.tr("Reading saved mode"))
    toggled: !!selection && !selection.rescue && selection.capReached
    altActionOnRightClick: true
    altActionRequiresHold: true
    altHoldDurationMs: 1100
    altHoldLabel: Translation.tr("Writeback all")

    mainAction: () => {
        if (!root.selection) {
            fetchBudget.running = true
            return
        }
        MemoryTools.submit(root.selection.request)
        refreshDelay.restart()
    }

    altAction: () => {
        MemoryTools.run("writeback-all")
        refreshDelay.restart()
    }

    Process {
        id: fetchBudget
        running: false
        command: ["/usr/bin/python3", "-B", MemoryTools.script, "writeback-tile"]
        stdout: StdioCollector {
            id: response
        }
        onExited: code => {
            try {
                const result = JSON.parse(response.text)
                if (code !== 0 || !result.ok || !Array.isArray(result.request) || !result.label)
                    throw new Error(result.error || Translation.tr("Saved writeback mode unavailable"))
                root.selection = result
                root.readError = ""
            } catch (error) {
                root.selection = null
                root.readError = error.message || Translation.tr("Saved writeback mode unavailable")
            }
        }
    }

    Connections {
        target: MemoryTools
        function onApplied(args) {
            if (root.pollingEnabled && args[0] === "set" && (args[1] === "WRITEBACK_MODE" || args[1].startsWith("AGE_")))
                fetchBudget.running = true
        }
    }

    Timer {
        id: refreshDelay
        interval: 1500
        repeat: false
        onTriggered: fetchBudget.running = true
    }

    Timer {
        interval: 10000
        running: root.pollingEnabled
        repeat: true
        triggeredOnStart: true
        onTriggered: fetchBudget.running = true
    }

    tooltipText: [root.selection?.label || root.readError,
                  root.selection?.rescue ? Translation.tr("Writes all eligible ZRAM pages to the backing device.") : "",
                  root.selection?.allowance,
                  Translation.tr("Hold right-click to write all eligible pages past the guarded quota.")].filter(Boolean).join("\n")
}
