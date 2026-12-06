-- Generic Hyprland Lua monitor baseline.
-- Put machine-specific monitor geometry in ~/.config/hypr/custom/monitors.lua
-- (loaded automatically below if present) or edit your live ~/.config/hypr/monitors.lua.
local ok, policies = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/vrr-policies.lua")
policies = ok and policies or { monitors = {} }

local monitors = {
    primary = {
        output = "",
        mode = "preferred",
        position = "auto",
        scale = "auto",
        transform = 0,
        vrr = policies.global or -1,
    },
}

local custom_path = os.getenv("HOME") .. "/.config/hypr/custom/monitors.lua"
local custom_ok, custom = pcall(dofile, custom_path)
if custom_ok and type(custom) == "table" then
    return custom
end

hl.monitor(monitors.primary)
for output, entry in pairs(policies.monitors or {}) do
    if entry.profile then
        local saved = {}
        for k, v in pairs(entry.profile) do saved[k] = v end
        saved.vrr = entry.policy
        hl.monitor(saved)
    end
end
return monitors
