#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 uSize;
    vec4 uRadii;        // x: topLeft, y: topRight, z: bottomRight, w: bottomLeft
    vec4 uBaseColor;    // straight RGBA glass body base (alpha = optical opacity)
    vec4 uAccentColor;  // Material You accent tint
    vec4 uRimColor;     // Specular/Fresnel highlight tint
    vec2 uPointer;      // normalized [0..1] pointer position inside item
    float uPointerActive;
    float uIntensity;   // 0..1 optical bevel, Fresnel & caustic strength
    float uDispersion;  // 0..1 chromatic prismatic rim dispersion
    float uBevelWidth;  // px width of curved lens rim
    float uDarkMode;    // 1.0 dark theme, 0.0 light theme
    float uBackdropLuma;// 0..1 estimated backdrop luminance
} ubuf;

float smootherstep(float e0, float e1, float x) {
    float t = clamp((x - e0) / max(e1 - e0, 0.0001), 0.0, 1.0);
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

float cornerRadiusFor(vec2 p, vec4 r) {
    vec2 lr = (p.x > 0.0) ? vec2(r.y, r.z) : vec2(r.x, r.w);
    return (p.y > 0.0) ? lr.y : lr.x;
}

float pNorm(vec2 v, float power) {
    vec2 a = max(abs(v), vec2(0.0));
    if (a.x <= 0.0 && a.y <= 0.0) return 0.0;
    return pow(pow(a.x, power) + pow(a.y, power), 1.0 / power);
}

float sdGlassShape(vec2 p, vec2 halfSize, vec4 radii, out float usedRadius, out float usedPower) {
    float minHalf = max(min(halfSize.x, halfSize.y), 1.0);
    float r = clamp(cornerRadiusFor(p, radii), 0.0, minHalf);
    // Use exact circular capsule arcs on pills so straight-to-curve joins are C1-continuous with zero corner kink;
    // gently use squircle superellipses only on larger rounded rectangles/cards.
    float capsuleFactor = smoothstep(minHalf * 0.58, minHalf * 0.85, r);
    float power = mix(2.35, 2.0, capsuleFactor);
    usedRadius = r;
    usedPower = power;

    vec2 q = abs(p) - (halfSize - vec2(r));
    vec2 outside = max(q, vec2(0.0));
    float cornerDist = (outside.x > 0.0 || outside.y > 0.0)
        ? (power <= 2.01 ? length(outside) : pNorm(outside, power))
        : 0.0;
    return cornerDist + min(max(q.x, q.y), 0.0) - r;
}

vec2 sdGlassGradient(vec2 p, vec2 halfSize, vec4 radii) {
    float eps = 0.35;
    float rTmp, pTmp;
    float dx = sdGlassShape(p + vec2(eps, 0.0), halfSize, radii, rTmp, pTmp)
             - sdGlassShape(p - vec2(eps, 0.0), halfSize, radii, rTmp, pTmp);
    float dy = sdGlassShape(p + vec2(0.0, eps), halfSize, radii, rTmp, pTmp)
             - sdGlassShape(p - vec2(0.0, eps), halfSize, radii, rTmp, pTmp);
    vec2 g = vec2(dx, dy);
    float len = length(g);
    return len > 0.0001 ? (g / len) : vec2(0.0, -1.0);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

void main() {
    vec2 size = max(ubuf.uSize, vec2(2.0));
    vec2 halfSize = size * 0.5;
    vec2 fragPx = qt_TexCoord0 * size;
    vec2 p = fragPx - halfSize;

    // Inset by 0.5px so the anti-aliased edge stays cleanly inside the item bounds with zero clipping.
    float usedRadius, usedPower;
    float sdf = sdGlassShape(p, halfSize - vec2(0.75), ubuf.uRadii, usedRadius, usedPower);

    // Analytic subpixel anti-aliasing (avoids 2x2 quad stair-stepping from fwidth on curved pill caps).
    float mask = 1.0 - smoothstep(-0.70, 0.70, sdf);
    if (mask <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    float intensity = clamp(ubuf.uIntensity, 0.0, 1.0);
    float dispersion = clamp(ubuf.uDispersion, 0.0, 1.0);
    float darkMode = clamp(ubuf.uDarkMode, 0.0, 1.0);
    float backdropLuma = clamp(ubuf.uBackdropLuma, 0.0, 1.0);

    // Refined Apple-inspired Liquid Glass optics:
    // - Clear refractive lens shoulder along the curved bevel
    // - Calm, high-contrast reading core on substantive surfaces (while preserving 4% ultra-clear bars)
    // - Dual-tone chamfered edge (outer contrast hairline + inner luminous specular rim) so glass
    //   never vanishes against pure white windows or pure black terminals.
    float depth = max(-sdf, 0.0);
    vec2 outward = sdGlassGradient(p, halfSize - vec2(0.75), ubuf.uRadii);
    float bevelPx = clamp(ubuf.uBevelWidth, 6.0, max(6.0, min(halfSize.x, halfSize.y) * 0.45));
    float shoulderBand = 1.0 - smootherstep(0.0, bevelPx, depth);
    float coreMask = 1.0 - shoulderBand;

    // --- 1. Depth-Graded Optical Glass Body ---
    float baseAlpha = clamp(ubuf.uBaseColor.a, 0.0, 0.94);
    float panelBodyFactor = smoothstep(0.10, 0.34, baseAlpha);
    // Keep outer lens shoulder airy for live refraction; gently anchor the reading core for legibility.
    float shoulderClear = mix(1.0, 0.90, shoulderBand * intensity * 0.55 * panelBodyFactor);
    float coreLegibilityBoost = 0.065 * coreMask * panelBodyFactor * mix(0.65, 1.0, darkMode)
                              * mix(0.85, 1.15, darkMode > 0.5 ? backdropLuma : (1.0 - backdropLuma));
    float bodyAlpha = clamp(baseAlpha * shoulderClear + coreLegibilityBoost, 0.0, 0.95);

    float verticalGrad = clamp(1.0 - qt_TexCoord0.y, 0.0, 1.0);
    // Subtle top sky-sheen + grounded bottom absorption for natural three-dimensional slab depth.
    vec3 coolHighlight = mix(ubuf.uRimColor.rgb, ubuf.uAccentColor.rgb, 0.32);
    vec3 bodyRGB = mix(ubuf.uBaseColor.rgb, ubuf.uAccentColor.rgb, (0.025 + 0.045 * verticalGrad) * intensity);
    bodyRGB = mix(bodyRGB, coolHighlight, pow(verticalGrad, 2.2) * 0.06 * intensity * panelBodyFactor);
    // Gentle darkening at the lower inner edge creates crisp depth separation.
    bodyRGB *= mix(1.0, 0.94, (1.0 - verticalGrad) * 0.65 * darkMode * panelBodyFactor);

    // --- 2. Dual-Tone Chamfered Edge: Outer Contrast Hairline + Inner Specular Rim ---
    float keyDir = dot(outward, normalize(vec2(-0.34, -0.94)));
    // Outer 1.1px dark edge groove prevents luminous rim from washing out over bright white windows.
    float outerGroove = (1.0 - smoothstep(0.0, 1.15, depth)) * smoothstep(-0.70, 0.15, -sdf);
    float outerDarkStrength = mix(0.14, 0.36, darkMode) * mix(0.85, 1.25, backdropLuma)
                            * smoothstep(0.02, 0.16, baseAlpha + 0.06);

    // Inset 1.15px directional luminous specular lip right inside the outer hairline.
    float rim1px = (1.0 - smoothstep(0.0, 1.35, abs(depth - 0.85))) * smoothstep(-0.40, 0.35, -sdf);
    float rimShoulder = (1.0 - smoothstep(0.0, max(3.0, bevelPx * 0.24), depth)) * 0.18;

    float topCatch    = pow(max(keyDir, 0.0), 1.38);
    float bottomCatch = pow(max(-keyDir, 0.0), 1.60);

    float rimStrength = mix(0.72, 0.88, darkMode) * pow(intensity, 0.90);
    vec3 primarySpecular = ubuf.uRimColor.rgb * (
        rim1px      * (0.14 + 0.52 * topCatch) +
        rimShoulder * (0.03 + 0.16 * topCatch)
    ) * rimStrength;

    vec3 causticColor = mix(ubuf.uRimColor.rgb, ubuf.uAccentColor.rgb, 0.38);
    vec3 secondaryCaustic = causticColor * (
        rim1px      * (0.06 + 0.26 * bottomCatch) +
        rimShoulder * (0.02 + 0.08 * bottomCatch)
    ) * rimStrength;

    // --- 3. Whisper-Fine Prismatic Edge Dispersion (confined strictly to the chamfered rim) ---
    float angle = atan(outward.y, outward.x);
    vec3 spectrum = 0.56 + 0.44 * cos(6.2831853 * (angle * 0.31831 + vec3(0.04, 0.35, 0.68)));
    vec3 prismTint = mix(vec3(1.0), spectrum, 0.80);
    float prismMask = rim1px * (0.28 + 0.72 * abs(keyDir));
    vec3 prismaticRim = prismTint * prismMask * 0.25 * dispersion * rimStrength;

    // --- 4. Interactive Pointer-Reactive Specular Glint ---
    vec3 pointerGlint = vec3(0.0);
    if (ubuf.uPointerActive > 0.001) {
        vec2 ptrPx = ubuf.uPointer * size;
        vec2 toPtr = ptrPx - fragPx;
        float distPx = length(toPtr);
        float radiusPx = clamp(max(size.x, size.y) * 0.30, 56.0, 200.0);
        float falloff = exp(-(distPx * distPx) / (radiusPx * radiusPx * 0.32));

        float pRim = (rim1px * 0.78 + rimShoulder * 0.34) * falloff;
        float pCore = falloff * 0.045;
        vec3 glintTint = mix(ubuf.uRimColor.rgb, ubuf.uAccentColor.rgb, 0.22);
        pointerGlint = glintTint * (pRim * 0.64 + pCore) * ubuf.uPointerActive * rimStrength;
    }

    // Subtle micro-dither + delicate frosted grain (zero flicker, eliminates 8-bit banding)
    float grain = (hash12(fragPx) - 0.5);
    float dither = grain * (1.0 / 255.0 + 0.008 * panelBodyFactor * (1.0 - shoulderBand));

    // Apply outer contrast hairline onto the body before adding luminous edge highlights
    vec3 edgeAnchorColor = darkMode > 0.5 ? vec3(0.02, 0.02, 0.03) : vec3(0.08, 0.09, 0.12);
    float grooveAlpha = outerGroove * outerDarkStrength;
    vec3 anchoredRGB = mix(bodyRGB, edgeAnchorColor, grooveAlpha * 0.72);
    float anchoredAlpha = clamp(bodyAlpha + grooveAlpha * (1.0 - bodyAlpha) * 0.65, 0.0, 0.96);

    vec3 opticalLight = primarySpecular + secondaryCaustic + prismaticRim + pointerGlint;

    // Premultiplied compositing output: clean depth-graded glass + razor-sharp dual-tone optical rim
    vec3 premulBody = anchoredRGB * anchoredAlpha;
    float specAlpha = clamp(max(max(opticalLight.r, opticalLight.g), opticalLight.b), 0.0, 1.0);
    float outAlpha = specAlpha + anchoredAlpha * (1.0 - specAlpha);
    vec3 outRGB = clamp(opticalLight + (1.0 - specAlpha) * premulBody + vec3(dither * outAlpha), vec3(0.0), vec3(outAlpha));

    fragColor = vec4(outRGB * mask, outAlpha * mask) * ubuf.qt_Opacity;
}
