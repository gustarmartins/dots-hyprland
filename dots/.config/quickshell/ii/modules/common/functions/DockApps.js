.pragma library

function desktopEntry(id, entries) {
    if (!id) return null;
    return entries.heuristicLookup(id) || (id.endsWith(".desktop") ? entries.heuristicLookup(id.slice(0, -8)) : null);
}

// Use the desktop file ID for launching and a case-insensitive key for comparisons.
function identity(id, lookup) {
    const raw = String(id ?? "").trim();
    if (!raw) return "";
    return lookup(raw)?.id ?? raw;
}

function key(id, lookup) {
    return identity(id, lookup).toLowerCase();
}

function patterns(strings) {
    const result = [];
    for (const value of strings) {
        try { if (value) result.push(new RegExp(value, "i")); } catch (_) {}
    }
    return result;
}

function groups(pins, windows, ignored, lookup, initialClass) {
    const apps = new Map();
    function add(raw, pinned, launcher) {
        const id = launcher?.id || String(raw ?? "").trim();
        if (!id) return null;
        const key = id.toLowerCase();
        if (!apps.has(key)) apps.set(key, {appId: id, pinned, launchable: !!launcher, toplevels: []});
        return apps.get(key);
    }
    for (const pin of pins) add(pin, true, lookup(pin));
    const pinCount = apps.size;
    for (const win of windows) {
        if (!win?.appId || ignored.some(re => re.test(win.appId))) continue;
        const launcher = lookup(win.appId) || lookup(initialClass(win) || "");
        const app = add(win.appId, false, launcher);
        if (app) app.toplevels.push(win);
    }
    const result = Array.from(apps.values());
    if (pinCount && result.length > pinCount)
        result.splice(pinCount, 0, {appId: "SEPARATOR", pinned: false, toplevels: []});
    return result;
}
