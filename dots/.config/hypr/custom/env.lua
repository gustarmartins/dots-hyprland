hl.env("EDITOR", "kate")
hl.env("LIBVA_DRIVER_NAME", "radeonsi")
hl.env("MOZ_ENABLE_WAYLAND", "1")
hl.env("MOZ_WAYLAND_USE_VAAPI", "1")
hl.env("GTK_IM_MODULE", "xim")

-- Keep the system Fontconfig/FreeType defaults. The previous forced TrueType
-- interpreter and stem-darkening override produced softer text than Hyprland's default rendering.
