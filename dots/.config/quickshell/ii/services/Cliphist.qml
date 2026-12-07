pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    // property string cliphistBinary: FileUtils.trimFileProtocol(`${Directories.home}/.cargo/bin/stash`)
    property string cliphistBinary: FileUtils.trimFileProtocol(`${Directories.home}/.local/bin/cliphist`)
    readonly property string decodeCacheDir: Directories?.cliphistDecode ?? "/tmp/quickshell/media/cliphist"
    property real pasteDelay: 0.05
    property string pressPasteCommand: "ydotool key -d 1 29:1 47:1 47:0 29:0"
    property bool sloppySearch: Config.options?.search.sloppy ?? false
    property real scoreThreshold: 0.2
    property list<string> entries: []
    property bool captureEnabled: false
    property bool refreshPending: false

    // The shell owns capture, so restarting after a compositor crash restores
    // it even when Hyprland's login-only commands are not run again.
    function start() {
        captureEnabled = true
        textWatcher.running = true
        imageWatcher.running = true
        refresh()
    }

    ClipboardWatcher {
        id: textWatcher
        mimeType: "text"
        cliphistBinary: root.cliphistBinary
        captureEnabled: root.captureEnabled
        onStored: root.refresh()
    }
    ClipboardWatcher {
        id: imageWatcher
        mimeType: "image"
        cliphistBinary: root.cliphistBinary
        captureEnabled: root.captureEnabled
        onStored: root.refresh()
    }

    readonly property var preparedEntries: entries.map(a => ({
        name: Fuzzy.prepare(`${a.replace(/^\s*\S+\s+/, "")}`),
        entry: a
    }))
    function fuzzyQuery(search: string): var {
        if (search.trim() === "") {
            return entries;
        }
        if (root.sloppySearch) {
            const results = entries.slice(0, 100).map(str => ({
                entry: str,
                score: Levendist.computeTextMatchScore(str.toLowerCase(), search.toLowerCase())
            })).filter(item => item.score > root.scoreThreshold)
                .sort((a, b) => b.score - a.score)
            return results
                .map(item => item.entry)
        }

        return Fuzzy.go(search, preparedEntries, {
            all: true,
            key: "name"
        }).map(r => {
            return r.obj.entry
        });
    }

    function entryIsImage(entry) {
        return !!(/^\d+\t\[\[.*binary data.*\d+x\d+.*\]\]$/.test(entry))
    }

    function decodeImageCommand(entry, dstPath, forceDecode = false) {
        const checkExisting = forceDecode ? "" : '[ -s "$dst" ] && exit 0; ';
        return [
            "bash",
            "-c",
            'dst="$1"; entry="$2"; bin="$3"; ' +
            checkExisting +
            'mkdir -p "$(dirname "$dst")" && ' +
            'tmp="${dst}.tmp.$$" && ' +
            'printf "%s\\n" "$entry" | "$bin" decode > "$tmp" && ' +
            '[ -s "$tmp" ] && mv -f "$tmp" "$dst" || { rm -f "$tmp"; exit 1; }',
            "qs-cliphist-decode",
            dstPath,
            entry,
            root.cliphistBinary
        ];
    }

    function refresh() {
        if (readProc.running) {
            refreshPending = true
            return
        }
        refreshPending = false
        readProc.buffer = []
        readProc.running = true
    }

    function copy(entry) {
        if (root.cliphistBinary.includes("cliphist")) // Classic cliphist
            Quickshell.execDetached(["bash", "-c", `printf '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy`]);
        else { // Stash
            const entryNumber = entry.split("\t")[0];
            Quickshell.execDetached(["bash", "-c", `${root.cliphistBinary} decode ${entryNumber} | wl-copy`]);
        }
    }

    function paste(entry) {
        if (root.cliphistBinary.includes("cliphist")) // Classic cliphist
            Quickshell.execDetached(["bash", "-c", `printf '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy && wl-paste`]);
        else { // Stash
            const entryNumber = entry.split("\t")[0];
            Quickshell.execDetached(["bash", "-c", `${root.cliphistBinary} decode ${entryNumber} | wl-copy; ${root.pressPasteCommand}`]);
        }
    }

    function superpaste(count, isImage = false) {
        // Find entries
        const targetEntries = entries.filter(entry => {
            if (!isImage) return true;
            return entryIsImage(entry);
        }).slice(0, count)
        const pasteCommands = [...targetEntries].reverse().map(entry => `printf '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy && sleep ${root.pasteDelay} && ${root.pressPasteCommand}`)
        // Act
        Quickshell.execDetached(["bash", "-c", pasteCommands.join(` && sleep ${root.pasteDelay} && `)]);
    }

    Process {
        id: deleteProc
        property string entry: ""
        property string deletingId: ""
        command: ["bash", "-c", `printf '%s\\n' '${StringUtils.shellSingleQuoteEscape(deleteProc.entry)}' | ${root.cliphistBinary} delete`]
        function deleteEntry(entry) {
            const match = entry.match(/^(\d+)\t/);
            deleteProc.deletingId = match ? match[1] : "";
            deleteProc.entry = entry;
            deleteProc.running = true;
            deleteProc.entry = "";
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0 && deleteProc.deletingId) {
                Quickshell.execDetached(["rm", "-f", `${root.decodeCacheDir}/${deleteProc.deletingId}`]);
            }
            deleteProc.deletingId = "";
            root.refresh();
        }
    }

    function deleteEntry(entry) {
        deleteProc.deleteEntry(entry);
    }

    Process {
        id: wipeProc
        command: [root.cliphistBinary, "wipe"]
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                Quickshell.execDetached(["bash", "-c", `rm -rf '${root.decodeCacheDir}'; mkdir -p '${root.decodeCacheDir}'`]);
            }
            root.refresh();
        }
    }

    function wipe() {
        wipeProc.running = true;
    }

    Connections {
        target: Quickshell
        function onClipboardTextChanged() {
            delayedUpdateTimer.restart()
        }
    }

    Timer {
        id: delayedUpdateTimer
        interval: Config.options.hacks.arbitraryRaceConditionDelay
        repeat: false
        onTriggered: {
            root.refresh()
        }
    }

    Process {
        id: readProc
        // Build a private JS array, then publish the complete list once.
        property var buffer: []

        command: [root.cliphistBinary, "list"]

        stdout: SplitParser {
            onRead: (line) => {
                readProc.buffer.push(line)
            }
        }

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                const current = root.entries;
                if (current.length !== buffer.length || buffer.some((value, i) => value !== current[i])) {
                    root.entries = buffer;
                    if (!pruneCacheProc.running)
                        pruneCacheProc.running = true;
                }
            } else {
                console.error("[Cliphist] Failed to refresh with code", exitCode, "and status", exitStatus)
            }
            if (root.refreshPending) Qt.callLater(root.refresh)
        }
    }

    Process {
        id: pruneCacheProc
        command: [
            "bash",
            "-c",
            'cd "$1" 2>/dev/null || exit 0; ls -1t -- [0-9]* 2>/dev/null | tail -n +65 | xargs -r rm -f --',
            "qs-cliphist-prune",
            root.decodeCacheDir
        ]
    }

    IpcHandler {
        target: "cliphistService"

        function update(): void {
            root.refresh()
        }

        function status(): string {
            return JSON.stringify({
                captureEnabled: root.captureEnabled,
                textRunning: textWatcher.running,
                imageRunning: imageWatcher.running,
                textPid: textWatcher.processId,
                imagePid: imageWatcher.processId,
                entryCount: root.entries.length
            })
        }
    }
}
