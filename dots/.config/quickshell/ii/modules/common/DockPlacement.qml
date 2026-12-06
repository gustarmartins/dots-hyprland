pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root
    readonly property var edges: ["auto", "top", "right", "bottom", "left"]
    readonly property var alignments: ["start", "center", "end"]
    readonly property var fullscreenPolicies: ["hide", "solitary", "hover", "show"]
    readonly property int gap: Math.max(2, Appearance.sizes.hyprlandGapsOut)
    property var barZones: ({})

    function setBarZone(output, depth) {
        if (!output || (barZones[output] ?? 0) === depth) return;
        const next = Object.assign({}, barZones);
        if (depth !== 0) next[output] = depth;
        else delete next[output];
        barZones = next;
    }

    function overrideFor(output) {
        return Config.options.dock.monitorOverrides.find(row => row?.output === output) ?? {};
    }

    function hasPinList(value) {
        // Qt exposes nested QVariantList values as array-like QML sequences.
        return value !== null && typeof value === "object" && typeof value.length === "number";
    }

    function updateOverride(output, patch) {
        const rows = Array.from(Config.options.dock.monitorOverrides);
        const index = rows.findIndex(row => row?.output === output);
        const entry = Object.assign({}, rows[index], {output}, patch);
        for (const key of Object.keys(entry)) {
            if (entry[key] === undefined || entry[key] === "") delete entry[key];
        }
        if (index >= 0) rows.splice(index, 1);
        if (Object.keys(entry).length > 1) rows.push(entry);
        return rows;
    }

    function edgeFor(output) {
        const requested = overrideFor(output).edge || Config.options.dock.edge;
        if (requested === "hidden" || ["top", "right", "bottom", "left"].includes(requested)) return requested;
        return ({top: "bottom", bottom: "top", left: "right", right: "left"})[BarPlacement.edgeFor(output)] ?? "bottom";
    }

    function barDepth(edge) {
        if (edge === "hidden") return 0;
        const depth = edge === "left" || edge === "right" ? Appearance.sizes.verticalBarWidth : Appearance.sizes.barHeight;
        const hugged = Config.options.bar.showBackground && Config.options.bar.cornerStyle === 0;
        return depth + (hugged ? Appearance.rounding.screenRounding : 0);
    }

    function isSolitary(monitor) {
        if (!monitor) return false;
        if (/^(?:0x)?[0-9a-f]+$/i.test(monitor.solitary ?? "") && !/^(?:0x)?0+$/i.test(monitor.solitary)) return true;
        // An overlay can itself prevent solitary scanout. Yield during compositor
        // transitions too, so mapping the dock cannot create a show/hide loop.
        const reasons = monitor.solitaryBlockedBy;
        return reasons === null || (reasons != null && typeof reasons !== "string" && Array.from(reasons).every(r => ["OVERLAYS", "FADEOUT", "ALPHA", "OFFSET", "TRANSFORM"].includes(r)));
    }
}
