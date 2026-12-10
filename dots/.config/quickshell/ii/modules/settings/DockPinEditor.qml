pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import "root:/modules/common/functions/DockApps.js" as Apps

ColumnLayout {
    id: root
    required property var pins
    signal edited(var next)
    spacing: 8
    property string source: ""
    property var candidates: []
    property string status: ""
    property int limit: 8
    readonly property bool trends: Config.options.dock.usageSuggestions && Config.options.cryod.enabled
    readonly property bool busy: snapshot.running || ranking.running
    readonly property var results: {
        const search = filter.text.trim().toLowerCase();
        if (source === "installed" && search) {
            return DesktopEntries.applications.values.filter(app =>
                app.name.toLowerCase().includes(search) || app.id.toLowerCase().includes(search))
                .map(app => ({id: app.id, name: app.name, icon: app.icon, available: true}))
                .sort((a, b) => a.name.localeCompare(b.name));
        }
        return candidates;
    }

    function lookup(id) { return Apps.desktopEntry(id, DesktopEntries); }
    function pinned(id) {
        const key = Apps.key(id, lookup);
        return pins.some(pin => Apps.key(pin, lookup) === key);
    }
    function move(index, by) {
        const next = Array.from(pins);
        const destination = index + by;
        if (destination < 0 || destination >= next.length) return;
        next.splice(destination, 0, next.splice(index, 1)[0]);
        edited(next);
    }
    function start(which) {
        if (busy) return;
        filter.clear();
        candidates = [];
        status = "";
        limit = 8;
        source = which;
        if (which === "open") snapshot.running = true;
        else ranking.running = true;
    }
    function collect(rows, usage) {
        const found = new Map();
        const ignored = Apps.patterns(Config.options.dock.ignoredAppRegexes);
        for (const row of rows) {
            if (!usage && (row.mapped === false || row.hidden === true)) continue;
            const raw = usage ? row.id : row.class || row.initialClass;
            if (!raw || ignored.some(pattern => pattern.test(raw))) continue;
            const entry = lookup(raw) || (!usage && row.initialClass ? lookup(row.initialClass) : null);
            const id = entry?.id || raw;
            const key = id.toLowerCase();
            const option = found.get(key) || {id, name: entry?.name || raw, icon: entry?.icon,
                available: !!entry, count: 0, ms: 0};
            option.count++;
            option.ms += usage ? row.focusedMs : 0;
            found.set(key, option);
        }
        candidates = Array.from(found.values()).sort((a, b) =>
            (usage ? b.ms - a.ms : 0) || a.name.localeCompare(b.name));
    }

    onTrendsChanged: if (!trends && source === "usage") {
        source = ""; candidates = []; status = "";
        ranking.running = false;
    }

    Process {
        id: snapshot
        command: ["timeout", "4", "hyprctl", "-j", "clients"]
        stdout: StdioCollector { id: openResult }
        onExited: code => {
            if (root.source !== "open") return;
            try {
                if (code !== 0) throw Error();
                root.collect(JSON.parse(openResult.text), false);
                root.status = root.candidates.length ? "Open apps at last fetch" : "No matching open apps on this desktop.";
            } catch (_) { root.status = "Could not read open apps from Hyprland. Fetch again to retry."; }
        }
    }
    Process {
        id: ranking
        // env gives a normal exit status when the optional helper is absent.
        command: ["/usr/bin/env", "PATH=" + Quickshell.env("HOME") + "/.local/bin:/usr/bin",
            "cryod-dock-usage", "rank"]
        stdout: StdioCollector { id: usageResult }
        stderr: StdioCollector { id: usageError }
        onExited: code => {
            if (root.source !== "usage" || !root.trends) return;
            if (code === 127) { root.status = "Install cryod-dock-usage from CryoManager Desktop to read usage."; return; }
            if (code !== 0) {
                const prefix = "CryoD dock usage unavailable: ";
                const message = usageError.text.trim();
                root.status = message.startsWith(prefix) && message.length > prefix.length
                    ? message.slice(prefix.length, prefix.length + 400) : "Usage history could not be read.";
                return;
            }
            try {
                const reply = JSON.parse(usageResult.text);
                if (reply.version !== 1 || !Array.isArray(reply.apps)) throw Error();
                root.collect(reply.apps, true);
                root.status = root.candidates.length ? "Focused time · last 7 days"
                    : "No focused time recorded in the last 7 days. CryoD needs an active focus feed. New totals are saved every 30 seconds.";
            } catch (_) { root.status = "CryoD usage history could not be read."; }
        }
    }

    component AppIcon: Item {
        id: tile
        required property string appId
        property var iconName
        readonly property string themeName: iconName || root.lookup(appId)?.icon || ""
        readonly property string path: themeName.length ? Quickshell.iconPath(themeName, true) : ""
        implicitWidth: 26; implicitHeight: 26
        IconImage { anchors.fill: parent; visible: tile.path.length > 0; source: tile.path }
        Rectangle {
            anchors.fill: parent
            visible: !tile.path.length
            color: Appearance.m3colors.m3secondaryContainer
            radius: 7
            MaterialSymbol {
                anchors.centerIn: parent
                text: "apps"; iconSize: 16
                color: Appearance.m3colors.m3onSecondaryContainer
            }
        }
    }
    component PinAction: SettingsButton {
        required property string symbol
        required property string label
        implicitWidth: 34
        implicitHeight: 32
        leftPadding: 4; rightPadding: 4
        topPadding: 3; bottomPadding: 3
        Accessible.name: label
        contentItem: MaterialSymbol {
            text: parent.symbol
            iconSize: 17
            color: Appearance.m3colors.m3onSurface
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    Repeater {
        model: root.pins
        delegate: RowLayout {
            id: pin
            required property int index
            required property string modelData
            readonly property var entry: {
                const entries = DesktopEntries.applications.values;
                return root.lookup(modelData);
            }
            Layout.fillWidth: true
            spacing: 6
            AppIcon { appId: pin.modelData; iconName: pin.entry?.icon }
            StyledText {
                Layout.fillWidth: true
                text: pin.entry?.name || (pin.modelData + " · while running")
                textFormat: Text.PlainText
                elide: Text.ElideRight
            }
            PinAction { objectName: "dock-earlier-" + pin.modelData; symbol: "arrow_upward"; label: "Move " + pin.modelData + " earlier"; enabled: pin.index > 0; onClicked: root.move(pin.index, -1) }
            PinAction { objectName: "dock-later-" + pin.modelData; symbol: "arrow_downward"; label: "Move " + pin.modelData + " later"; enabled: pin.index + 1 < root.pins.length; onClicked: root.move(pin.index, 1) }
            PinAction { objectName: "dock-remove-" + pin.modelData; symbol: "close"; label: "Remove " + pin.modelData; onClicked: root.edited(root.pins.filter((_, i) => i !== pin.index)) }
        }
    }
    MaterialTextField {
        id: filter
        objectName: "dock-app-search"
        Layout.fillWidth: true
        placeholderText: "Search installed apps"
        Accessible.name: placeholderText
        enabled: !root.busy
        onTextEdited: {
            root.source = "installed";
            root.candidates = [];
            root.status = "";
            root.limit = 8;
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 8
        SettingsButton {
            objectName: "dock-fetch-open"
            text: "Fetch open apps"
            enabled: !root.busy
            onClicked: root.start("open")
        }
        SettingsButton {
            objectName: "dock-most-used"
            visible: root.trends
            enabled: !root.busy
            text: "Most used"
            onClicked: root.start("usage")
        }
    }
    StyledText {
        Layout.fillWidth: true
        visible: Config.options.dock.usageSuggestions && (!root.trends ||
            !(Config.options.cryod.protectForeground || Config.options.cryod.protectVisible))
        text: !root.trends ? "Enable the integration in Super+I → CryoD to use suggestions."
            : "Enable foreground or visible-window protection in CryoD to supply new focus samples."
        wrapMode: Text.WordWrap
        color: Appearance.m3colors.m3onSurfaceVariant
        font.pixelSize: Appearance.font.pixelSize.small
    }
    StyledText {
        Layout.fillWidth: true
        visible: text.length > 0
        text: root.busy ? "Reading apps…" : root.status || (root.source === "installed" && filter.text.trim() && !root.results.length ? "No matching installed apps." : "")
        wrapMode: Text.WordWrap
        font.pixelSize: Appearance.font.pixelSize.small
        color: Appearance.m3colors.m3onSurfaceVariant
    }
    Repeater {
        model: root.results.slice(0, root.limit)
        delegate: RowLayout {
            id: result
            required property var modelData
            readonly property bool pinned: root.pinned(modelData.id)
            Layout.fillWidth: true
            AppIcon { appId: result.modelData.id; iconName: result.modelData.icon }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    Layout.fillWidth: true
                    text: result.modelData.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                }
                StyledText {
                    Layout.fillWidth: true
                    text: !result.modelData.available ? "Appears in the dock while running" : root.source === "usage"
                        ? (result.modelData.ms < 60000 ? "<1 min" : Math.floor(result.modelData.ms / 60000) + " min")
                        : root.source === "open" ? result.modelData.count + (result.modelData.count === 1 ? " window" : " windows") : result.modelData.id
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Appearance.m3colors.m3onSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }
            }
            SettingsButton {
                objectName: "dock-pin-" + result.modelData.id
                text: result.pinned ? "Pinned" : result.modelData.available ? "Pin" : "Pin while running"
                Accessible.name: text + " " + result.modelData.name
                enabled: !result.pinned
                onClicked: if (!root.pinned(result.modelData.id)) root.edited([...root.pins, result.modelData.id])
            }
        }
    }
    SettingsButton {
        visible: root.results.length > root.limit
        text: "Show more apps"
        onClicked: root.limit += 16
    }
}
