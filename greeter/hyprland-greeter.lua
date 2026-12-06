-- Native Wayland greeter compositor config for Hyprland 0.57+ Lua (ii-greeter / greetd).
-- Runs strictly isolated as the `greeter` user (never loads user dotfiles or plugins).

-- Load host-specific monitor profile written by ii-greeter-sync if available;
-- otherwise apply clean fallback extended geometry.
local ok_mon, _ = pcall(dofile, "/var/cache/ii-greeter/monitors.lua")
if not ok_mon then
    hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.0 })
end

-- Always keep a catch-all rule so newly connected or laptop displays never stay blank.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.0 })

-- Optional keyboard layout overrides written by ii-greeter-sync.
local kb_layout = "us"
local kb_options = "grp:win_space_toggle"
local primary_mon = ""
local bg_rgba = "rgba(141314FF)"
local ok_meta, meta = pcall(dofile, "/var/cache/ii-greeter/compositor-meta.lua")
if ok_meta and type(meta) == "table" then
    if type(meta.kb_layout) == "string" and meta.kb_layout ~= "" then kb_layout = meta.kb_layout end
    if type(meta.kb_options) == "string" then kb_options = meta.kb_options end
    if type(meta.primary_monitor) == "string" and meta.primary_monitor ~= "" then primary_mon = meta.primary_monitor end
    if type(meta.background_rgba) == "string" and meta.background_rgba ~= "" then bg_rgba = meta.background_rgba end
end

hl.config({
    general = {
        border_size = 0,
        gaps_in = 0,
        gaps_out = 0,
    },
    decoration = {
        rounding = 0,
        dim_inactive = false,
        blur = { enabled = false },
        shadow = { enabled = false },
    },
    animations = {
        enabled = false,
    },
    input = {
        kb_layout = kb_layout,
        kb_options = kb_options,
        numlock_by_default = true,
        -- Prevent brushing the mouse onto a secondary display from stealing keyboard focus!
        follow_mouse = 0,
        accel_profile = "flat",
        sensitivity = 0.0,
    },
    cursor = {
        default_monitor = primary_mon,
        inactive_timeout = 5.0,
    },
    xwayland = {
        enabled = false,
    },
    ecosystem = {
        no_update_news = true,
        no_donation_nag = true,
    },
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        force_default_wallpaper = 0,
        background_color = bg_rgba,
        enable_anr_dialog = false,
        disable_autoreload = true,
        disable_watchdog_warning = true,
    },
})

hl.layer_rule({ match = { namespace = "ii-greeter.*" }, no_anim = true })

hl.on("hyprland.start", function ()
    hl.exec_cmd("hyprctl setcursor Bibata-Modern-Classic 24")
    hl.exec_cmd("hyprctl dispatch focusmonitor " .. primary_mon)
    hl.exec_cmd("hyprctl dispatch movecursor 960 540")
    -- Launch Quickshell greeter; when it exits (after Greetd.launch or error), cleanly exit Hyprland.
    hl.exec_cmd("/usr/local/libexec/ii-greeter-session")
end)
