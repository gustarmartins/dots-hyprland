hl.env("EDITOR", "kate")
hl.env("MOZ_ENABLE_WAYLAND", "1")
hl.env("MOZ_WAYLAND_USE_VAAPI", "1")

-- Keep the system Fontconfig/FreeType defaults. The previous forced TrueType
-- interpreter and stem-darkening override produced softer text than Hyprland's default rendering.
