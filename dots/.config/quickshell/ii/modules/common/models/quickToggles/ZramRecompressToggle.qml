import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.models.quickToggles
import qs.services

QuickToggleModel {
    id: root
    name: Translation.tr("Recompress")
    property string mode: "tier1"

    icon: "compress"
    statusText: mode
    toggled: false
    altActionOnRightClick: true

    mainAction: () => {
        MemoryTools.run("recompress-run")
    }

    altAction: () => {
        MemoryTools.run("recompress-cycle")
    }

    Process {
        id: fetchMode
        running: true
        command: ["bash", "-c", "PATH=\"$HOME/.local/bin:$PATH\" exec memory-tools.sh recompress-status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const s = text.trim()
                if (s.length > 0) root.mode = s
            }
        }
    }

    Connections {
        target: MemoryTools
        function onApplied(args) {
            if ((args[0] === "run" && args[1] === "recompress-cycle") ||
                (args[0] === "set" && args[1] === "RECOMPRESS_TIER"))
                fetchMode.running = true
        }
    }

    tooltipText: Translation.tr("Left: recompress eligible idle pages at the selected tier. Right: choose ZSTD 3 → 9 → 15.")
}
