hl.bind("CTRL + SUPER + Slash", hl.dsp.exec_cmd("xdg-open ~/.config/illogical-impulse/config.json"),
    { description = "User: Edit shell config" })
hl.bind("CTRL + SUPER + ALT + Slash", hl.dsp.exec_cmd("xdg-open ~/.config/hypr/custom/keybinds.lua"),
    { description = "User: Edit extra keybinds" })
hl.bind("SUPER + Space", hl.dsp.exec_cmd("hyprctl switchxkblayout all next"),
    { description = "User: Toggle keyboard layout" })

hl.bind("SUPER + CTRL + O", hl.dsp.exec_cmd("$HOME/.local/bin/notes"),
    { description = "Notes: Browse saved references" })
hl.bind("SUPER + SHIFT + O", hl.dsp.exec_cmd("$HOME/.local/bin/notes new"),
    { description = "Notes: Capture a quick note" })

-- Keep the inherited code editor and color picker shortcuts.
require("hyprland.dankcalendar").bind("SUPER + CTRL + C", hl.dsp.exec_cmd("flatpak run com.danklinux.dankcalendar"),
    { description = "Calendar: Open DankCalendar" })
require("hyprland.dankcalendar").bind("SUPER + CTRL + SHIFT + C", hl.dsp.exec_cmd("flatpak run com.danklinux.dankcalendar show --view agenda"),
    { description = "Calendar: Open agenda view" })

hl.bind("SUPER + F11", hl.dsp.exec_cmd("~/.config/hypr/custom/scripts/toggle-float.sh"),
    { description = "User: Toggle master float" })
hl.bind("SUPER + F12", hl.dsp.exec_cmd("~/.config/hypr/custom/scripts/exempt-float-size.py"),
    { description = "User: Exempt focused app from float sizing" })
hl.bind("SUPER + SHIFT + F12", hl.dsp.exec_cmd("~/.config/hypr/custom/scripts/exempt-float-size.py --title"))
hl.bind("SUPER + CTRL + F11", hl.dsp.exec_cmd("~/.config/hypr/custom/scripts/save-float-position-app.sh"),
    { description = "User: Save app float geometry" })
hl.bind("SUPER + CTRL + F12", hl.dsp.exec_cmd("~/.config/hypr/custom/scripts/save-float-position.sh"),
    { description = "User: Save window float geometry" })
hl.bind("SUPER + F10", hl.dsp.exec_cmd("~/.config/hypr/custom/scripts/geo-daemon.sh --toggle-geo"),
    { description = "User: Toggle geometry restore" })
hl.bind("SUPER + F1", hl.dsp.exec_cmd("~/.config/hypr/custom/scripts/toggle-gpu-perf.sh"),
    { description = "User: Toggle AMD GPU power mode" })
hl.bind("SUPER + F2", hl.dsp.exec_cmd("~/.config/hypr/do.sh"))

local mail = require("custom.mail")

-- Never close a stale active window left behind on a hidden special workspace.
-- This happens when the special workspace is hidden over an empty workspace.
hl.unbind("SUPER + Q")
hl.bind("SUPER + Q", function()
    local monitor = hl.get_active_monitor()
    local window = hl.get_active_window()
    if not monitor or not window or not window.workspace then
        return
    end

    local workspace = hl.get_active_workspace(monitor)
    local special_workspace = hl.get_active_special_workspace(monitor)
    -- Named and special workspaces have nil numeric IDs in Hyprland 0.57.
    -- Native workspace equality compares identity without equating nil IDs.
    local window_is_visible =
        window.workspace == workspace or window.workspace == special_workspace

    if not window_is_visible then
        hl.notification.create({
            text = "Close blocked: no focused window on the visible workspace",
            timeout = 2500,
        })
        return
    end

    if mail.close_or_hide(window) then
        return
    end

    hl.dispatch(hl.dsp.window.close())
end, { description = "Window: Close visible focused window" })

-- Use the emulator's native fullscreen path so its menus and render surface agree.
hl.unbind("SUPER + F")
hl.bind("SUPER + F", function()
    local window = hl.get_active_window()
    if window and window.class == "osu!" then
        hl.dispatch(hl.dsp.send_shortcut({ mods = "ALT", key = "Return", window = window }))
        return
    end
    if window and (window.class == "dev.eglantine.eglantine"
        or window.class == "Eglantine" or window.class == "eglantine") then
        -- Eglantine hides its menu bar in fullscreen so its QAction Ctrl+N may not exit;
        -- send its QShortcut Exit Fullscreen (Ctrl+B) when already fullscreen.
        local is_fullscreen =
            (window.fullscreen and window.fullscreen ~= 0)
            or (window.fullscreen_client and window.fullscreen_client ~= 0)
        local key = is_fullscreen and "b" or "n"
        hl.dispatch(hl.dsp.send_shortcut({ mods = "CTRL", key = key, window = window }))
        return
    end
    if window and (window.class == "dev.eden_emu.eden" or window.class == "eden") then
        hl.dispatch(hl.dsp.send_shortcut({ mods = "CTRL", key = "b", window = window }))
        return
    end

    hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
end, { description = "Window: Fullscreen (native in osu!, Eden and Eglantine)" })

hl.bind("SUPER + ALT + A",
    hl.dsp.exec_cmd("pkill rofi; rofi -show animations -modi 'animations:~/.config/hypr/custom/scripts/hypr_anim.sh'"),
    { description = "User: Select animation profile" })

hl.bind("SUPER + Period", hl.dsp.window.set_prop({ prop = "opaque", value = "toggle" }))
hl.bind("SUPER + Comma", hl.dsp.window.set_prop({ prop = "no_blur", value = "toggle" }))

hl.bind("ALT + Tab", hl.dsp.window.cycle_next())
hl.bind("ALT + Tab", hl.dsp.window.bring_to_top())
hl.bind("ALT + SHIFT + Tab", hl.dsp.window.cycle_next({ next = false }))
hl.bind("ALT + SHIFT + Tab", hl.dsp.window.bring_to_top())
hl.bind("ALT + Q", hl.dsp.focus({ last = true }))
hl.bind("ALT + Q", hl.dsp.window.bring_to_top())

local directions = {
    Left = { -30, 0 },
    Right = { 30, 0 },
    Up = { 0, -30 },
    Down = { 0, 30 },
}
for key, delta in pairs(directions) do
    hl.bind("SUPER + CTRL + " .. key,
        hl.dsp.window.move({ x = delta[1], y = delta[2], relative = true }), { repeating = true })
    hl.bind("SUPER + ALT + " .. key,
        hl.dsp.window.resize({ x = delta[1], y = delta[2], relative = true }), { repeating = true })
end
hl.bind("SUPER + ALT + C", hl.dsp.window.center())
hl.bind("SUPER + Z", hl.dsp.window.alter_zorder({ mode = "top" }))
hl.bind("SUPER + SHIFT + Z", hl.dsp.window.alter_zorder({ mode = "bottom" }))

hl.bind("CTRL + SUPER + M", hl.dsp.exec_cmd("kitty --class vmscope-float $HOME/.local/bin/vmscope watch"),
    { description = "User: VM sysctl scope" })
hl.bind("SUPER + F5", hl.dsp.exec_cmd("~/.config/hypr/custom/scripts/game-window.sh game"),
    { description = "Game: Toggle game mode on focused window" })
hl.bind("SUPER + F6", hl.dsp.exec_cmd("~/.config/hypr/custom/scripts/game-window.sh tear"),
    { description = "Game: Toggle tearing on focused window" })
hl.bind("SUPER + F7", hl.dsp.exec_cmd("~/.config/hypr/custom/scripts/game-window.sh status"),
    { description = "Game: Focused window VRR and tearing status" })
hl.bind("SUPER + SHIFT + F5", hl.dsp.exec_cmd("~/.config/hypr/custom/scripts/game-window.sh persist"),
    { description = "Game: Persist game mode for this app class" })

hl.bind("SUPER + F9", hl.dsp.exec_cmd("$HOME/.local/bin/obsctl toggle"),
    { description = "OBS: Start/stop recording", locked = true })
hl.bind("SUPER + SHIFT + F9", hl.dsp.exec_cmd("$HOME/.local/bin/obsctl pause"),
    { description = "OBS: Pause/resume recording", locked = true })
hl.bind("SUPER + ALT + F9", hl.dsp.exec_cmd("$HOME/.local/bin/obsctl split"),
    { description = "OBS: Split recording file", locked = true })

-- Keep hidden scratchpad transfers local to the sending monitor.
require("custom.scratchpad")

-- Read the preference in the child so a slow home filesystem cannot block Hyprland.
hl.bind("SUPER + CTRL + Return", hl.dsp.exec_cmd([[
    pref="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/emergency-terminal.state"
    mode=on
    if [ -r "$pref" ]; then read -r mode < "$pref" || :; fi
    [ "$mode" = off ] && exit 0
    export HISTFILE=/dev/null
    exec foot --config=/dev/null --override=workers=1 --override=scrollback.lines=256 \
        --app-id=com.mekki.emergency-terminal --title='Emergency terminal' /bin/bash --noprofile --norc -i
]]), { description = "App: Emergency terminal (foot)" })
