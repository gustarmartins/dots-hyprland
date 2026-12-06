-- iOS Liquid Glass: official dots-hyprland animation preset modeled on
-- Apple's iOS 26 / macOS 26 ProMotion spring physics and WWDC18/23/25
-- SwiftUI/UIKit fluid interfaces, calibrated directly to Hyprland 0.57's
-- analytical damped harmonic oscillator (real-time spring ODE).
--
-- Spatial geometry uses real physical springs (no sluggish ease-in dead zone
-- on frame 1); optical opacity uses fast decoupled curves so live Hyprland
-- acrylic refraction blooms smoothly without flashing or lingering ghost frames.
hl.config({ animations = { enabled = true } })

-- Analytical real-time springs (mass = 1.0):
--   iosGlassLaunch   : zeta = 0.842, ~0.7% buoyant glass settle, t99 ~257ms
--   iosGlassDismiss  : zeta = 1.006, critically damped immediate retreat, t99 ~255ms
--   iosGlassMove     : zeta = 0.898, taut ProMotion tile/resize glide, t99 ~257ms
--   iosGlassSheetIn  : zeta = 0.850, Control Center / Spotlight liquid bloom, t99 ~243ms
--   iosGlassSheetOut : zeta = 1.016, swift critically damped tuck-away, t99 ~245ms
--   iosGlassSpace    : zeta = 0.920, macOS/iPadOS momentum workspace coast, t99 ~333ms
hl.curve("iosGlassLaunch", {
    type = "spring",
    mass = 1.0,
    stiffness = 305.0,
    damping = 29.4,
})
hl.curve("iosGlassDismiss", {
    type = "spring",
    mass = 1.0,
    stiffness = 720.0,
    damping = 54.0,
})
hl.curve("iosGlassMove", {
    type = "spring",
    mass = 1.0,
    stiffness = 420.0,
    damping = 36.8,
})
hl.curve("iosGlassSheetIn", {
    type = "spring",
    mass = 1.0,
    stiffness = 350.0,
    damping = 31.8,
})
hl.curve("iosGlassSheetOut", {
    type = "spring",
    mass = 1.0,
    stiffness = 760.0,
    damping = 56.0,
})
hl.curve("iosGlassSpace", {
    type = "spring",
    mass = 1.0,
    stiffness = 280.0,
    damping = 30.8,
})

-- Decoupled optical curves: opacity never overshoots. Entrances reach full
-- readability early while the glass lens finishes settling; exits clear cleanly
-- slightly before the closing scale completes.
hl.curve("iosOpticalReveal", {
    type = "bezier",
    points = {{ 0.08, 0.94 }, { 0.16, 1.0 }},
})
hl.curve("iosOpticalExit", {
    type = "bezier",
    points = {{ 0.34, 0.0 }, { 0.78, 0.22 }},
})
hl.curve("iosOpticalSmooth", {
    type = "bezier",
    points = {{ 0.20, 0.85 }, { 0.20, 1.0 }},
})

-- Windows: buoyant 86% fluid launch with immediate velocity and a subtle
-- Liquid Glass settle; dismissals retreat crisply with zero rubbery bounce.
hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.8, spring = "iosGlassLaunch", style = "popin 86%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 2.4, spring = "iosGlassDismiss", style = "popin 90%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.2, spring = "iosGlassMove", style = "slide" })

-- Optical window opacity & state transitions
hl.animation({ leaf = "fadeIn", enabled = true, speed = 2.1, bezier = "iosOpticalReveal" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.5, bezier = "iosOpticalExit" })
hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 1.9, bezier = "iosOpticalSmooth" })
hl.animation({ leaf = "fadeShadow", enabled = true, speed = 2.3, bezier = "iosOpticalSmooth" })
hl.animation({ leaf = "fadeGlow", enabled = true, speed = 2.3, bezier = "iosOpticalSmooth" })
hl.animation({ leaf = "fadeDim", enabled = true, speed = 2.2, bezier = "iosOpticalSmooth" })

-- Liquid Glass shell surfaces (bars, Control Center sidebars, launcher, OSD, popups):
-- restrained 93%->100% scale keeps panels anchored while conveying optical depth.
hl.animation({ leaf = "layersIn", enabled = true, speed = 3.4, spring = "iosGlassSheetIn", style = "popin 93%" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 2.2, spring = "iosGlassSheetOut", style = "popin 96%" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.8, bezier = "iosOpticalReveal" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.4, bezier = "iosOpticalExit" })
hl.animation({ leaf = "fadePopupsIn", enabled = true, speed = 1.5, bezier = "iosOpticalReveal" })
hl.animation({ leaf = "fadePopupsOut", enabled = true, speed = 1.2, bezier = "iosOpticalExit" })
hl.animation({ leaf = "fadeDpms", enabled = true, speed = 3.4, bezier = "iosOpticalSmooth" })

-- Spaces: continuous macOS/iPadOS-style momentum glide with restrained crossfade.
-- Special workspace crossfades in place so floating scratchpad windows never
-- inherit stale off-screen render offsets.
hl.animation({ leaf = "workspaces", enabled = true, speed = 4.6, spring = "iosGlassSpace", style = "slidefade 24%" })
hl.animation({ leaf = "workspacesIn", enabled = true, speed = 4.6, spring = "iosGlassSpace", style = "slidefade 24%" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 4.2, spring = "iosGlassSpace", style = "slidefade 24%" })
hl.animation({ leaf = "specialWorkspaceIn", enabled = true, speed = 2.6, bezier = "iosOpticalReveal", style = "fade" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 1.8, bezier = "iosOpticalExit", style = "fade" })

-- Finishing details: zero idle redraw loops.
hl.animation({ leaf = "border", enabled = true, speed = 2.1, bezier = "iosOpticalSmooth" })
hl.animation({ leaf = "borderangle", enabled = false })
hl.animation({ leaf = "shadowangle", enabled = false })
hl.animation({ leaf = "glowangle", enabled = false })
hl.animation({ leaf = "zoomFactor", enabled = true, speed = 3.2, spring = "iosGlassMove" })
hl.animation({ leaf = "monitorAdded", enabled = true, speed = 2.4, bezier = "iosOpticalSmooth" })
