local M = {}
local config = os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")
local handles = {}

function M.sync()
    local prefs = io.open(config .. "/illogical-impulse/dankcalendar.conf", "r")
    local enabled, shortcuts = false, true
    if prefs then
        for line in prefs:lines() do
            if line == "enabled=yes" then enabled = true end
            if line == "shortcuts=no" then shortcuts = false end
        end
        prefs:close()
    else
        local legacy = io.open(config .. "/systemd/user/graphical-session.target.wants/dankcalendar-flatpak.service", "r")
        if legacy then
            enabled = true
            legacy:close()
        end
    end
    for _, handle in ipairs(handles) do
        handle:set_enabled(enabled and shortcuts)
    end
end

function M.bind(keys, command, options)
    table.insert(handles, hl.bind(keys, command, options))
    M.sync()
end

return M
