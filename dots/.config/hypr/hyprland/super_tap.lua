-- Keep tap detection in the compositor. GlobalShortcut.onReleased also fires
-- after shortcuts, and a catchall bind does not observe already-bound keys.
local module = {}

local MAX_TAP_SECONDS = 0.30
local REVERT_WINDOW_SECONDS = 0.60

local active_cancel = nil

local function now_seconds()
    local f = io.open("/proc/uptime", "r")
    if not f then
        return nil
    end
    local line = f:read("*l")
    f:close()
    local up = line and line:match("^(%S+)")
    return up and tonumber(up) or nil
end

function module.cancel()
    if active_cancel then
        active_cancel()
    end
end

local function snapshot_state()
    local win = hl.get_active_window()
    local mon = hl.get_active_monitor()
    local ws = mon and hl.get_active_workspace(mon) or nil
    local sp = mon and hl.get_active_special_workspace(mon) or nil
    return {
        win_addr = win and win.address or nil,
        win_x = win and win.at and win.at.x or nil,
        win_y = win and win.at and win.at.y or nil,
        win_w = win and win.size and win.size.x or nil,
        win_h = win and win.size and win.size.y or nil,
        win_float = win and win.floating or nil,
        win_fs = win and win.fullscreen or nil,
        ws_name = ws and (ws.addressable_name or ws.name) or nil,
        sp_name = sp and (sp.addressable_name or sp.name) or nil,
    }
end

local function state_changed(a, b)
    if not a or not b then
        return false
    end
    return a.win_addr ~= b.win_addr
        or a.win_x ~= b.win_x
        or a.win_y ~= b.win_y
        or a.win_w ~= b.win_w
        or a.win_h ~= b.win_h
        or a.win_float ~= b.win_float
        or a.win_fs ~= b.win_fs
        or a.ws_name ~= b.ws_name
        or a.sp_name ~= b.sp_name
end

function module.bind(on_tap)
    local down = {}
    local last_key = nil
    local candidate = nil
    local armed_at = nil
    local armed_snapshot = nil
    local last_tap_at = nil

    local function clear_pending()
        candidate = nil
        armed_at = nil
        armed_snapshot = nil
    end

    -- External callers (e.g. SUPER+gesture callbacks) also revert an accidental
    -- tap if the user lifted Super milliseconds before lifting their fingers.
    active_cancel = function()
        clear_pending()
        local now = now_seconds()
        if last_tap_at and now and (now - last_tap_at) <= REVERT_WINDOW_SECONDS then
            last_tap_at = nil
            on_tap()
        end
    end

    -- Hyprland reports XKB keycodes before evaluating binds. Track the actual
    -- keys rather than assuming the physical location of either Super key.
    hl.on("input.keyboard.key", function(keycode, _, state)
        last_key = keycode
        if state == 1 then
            if not down[keycode] then
                clear_pending()
                last_tap_at = nil
            end
            down[keycode] = true
        else
            down[keycode] = nil
        end
    end)

    -- Cancel pending Super tap if any compositor or layer action runs while held.
    for _, ev in ipairs({
        "window.open",
        "window.active",
        "window.move_to_workspace",
        "window.fullscreen",
        "window.close",
        "window.pin",
        "workspace.active",
        "workspace.special_active",
        "layer.opened",
        "layer.closed",
    }) do
        hl.on(ev, clear_pending)
    end

    local function arm()
        local first = next(down)
        if first and first == last_key and next(down, first) == nil then
            candidate = first
            armed_at = now_seconds()
            armed_snapshot = snapshot_state()
        end
    end

    local function release()
        local snap = armed_snapshot
        local t0 = armed_at
        local tapped = candidate ~= nil and candidate == last_key and next(down) == nil
        clear_pending()
        if not tapped or state_changed(snap, snapshot_state()) then
            return
        end
        local now = now_seconds()
        if t0 and now and (now - t0) > MAX_TAP_SECONDS then
            return
        end
        last_tap_at = now
        on_tap()
    end

    for _, key in ipairs({ "SUPER_L", "SUPER_R" }) do
        hl.bind("SUPER + " .. key, arm, { transparent = true, description = "Shell: Toggle search (tap only)" })
        hl.bind(key, release, { ignore_mods = true, transparent = true, release = true })
    end

    -- Observe buttons and wheel actions without consuming clicks, shadowing
    -- window drag/resize binds, or changing submaps.
    for _, key in ipairs({ "mouse:272", "mouse:273", "mouse:274", "mouse:275",
        "mouse:276", "mouse:277", "mouse:278", "mouse:279",
        "mouse_up", "mouse_down", "mouse_left", "mouse_right" }) do
        hl.bind(key, function()
            clear_pending()
            last_tap_at = nil
        end, { ignore_mods = true, transparent = true,
            non_consuming = true, submap_universal = true })
    end
end

return module
