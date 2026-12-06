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

    // Sleek, subtle Apple Liquid Glass optics:
    // Crystal-clear glass core + ONE razor-fine 1.0px directional specular edge (no thick milky bevel halo).
    float depth = max(-sdf, 0.0);
    vec2 outward = sdGlassGradient(p, halfSize - vec2(0.75), ubuf.uRadii);

    // --- 1. Crystal-Clear Glass Body ---
    float baseAlpha = clamp(ubuf.uBaseColor.a, 0.0, 0.92);
    float bodyAlpha = baseAlpha;
    float verticalGrad = clamp(1.0 - qt_TexCoord0.y, 0.0, 1.0);
    vec3 bodyRGB = mix(ubuf.uBaseColor.rgb, ubuf.uAccentColor.rgb, (0.02 + 0.03 * verticalGrad) * intensity);

    // --- 2. Razor-Fine 1px Directional Specular Glass Rim ---
    // Catches ambient light softly on the top-left curve and reflects a fainter opposite bounce on bottom-right.
    float keyDir = dot(outward, normalize(vec2(-0.32, -0.94)));
    float rim1px = (1.0 - smoothstep(0.0, 1.05, depth)) * smoothstep(-0.65, 0.25, -sdf);
    float rimSubtle = (1.0 - smoothstep(0.0, 2.2, depth)) * 0.16;

    float topCatch    = pow(max(keyDir, 0.0), 1.45);
    float bottomCatch = pow(max(-keyDir, 0.0), 1.65);

    float rimStrength = mix(0.68, 0.80, darkMode) * pow(intensity, 0.92);
    vec3 primarySpecular = ubuf.uRimColor.rgb * (
        rim1px    * (0.10 + 0.44 * topCatch) +
        rimSubtle * (0.04 + 0.14 * topCatch)
    ) * rimStrength;

    vec3 causticColor = mix(ubuf.uRimColor.rgb, ubuf.uAccentColor.rgb, 0.35);
    vec3 secondaryCaustic = causticColor * (
        rim1px    * (0.04 + 0.22 * bottomCatch) +
        rimSubtle * (0.02 + 0.07 * bottomCatch)
    ) * rimStrength;

    // --- 3. Whisper-Fine Prismatic Edge Glint (confined strictly to the 1px rim) ---
    float angle = atan(outward.y, outward.x);
    vec3 spectrum = 0.56 + 0.44 * cos(6.2831853 * (angle * 0.31831 + vec3(0.04, 0.35, 0.68)));
    vec3 prismTint = mix(vec3(1.0), spectrum, 0.78);
    float prismMask = rim1px * (0.25 + 0.75 * abs(keyDir));
    vec3 prismaticRim = prismTint * prismMask * 0.22 * dispersion * rimStrength;

    // --- 4. Interactive Pointer-Reactive Specular Glint ---
    vec3 pointerGlint = vec3(0.0);
    if (ubuf.uPointerActive > 0.001) {
        vec2 ptrPx = ubuf.uPointer * size;
        vec2 toPtr = ptrPx - fragPx;
        float distPx = length(toPtr);
        float radiusPx = clamp(max(size.x, size.y) * 0.30, 56.0, 180.0);
        float falloff = exp(-(distPx * distPx) / (radiusPx * radiusPx * 0.32));

        float pRim = (rim1px * 0.72 + rimSubtle * 0.30) * falloff;
        float pCore = falloff * 0.04;
        vec3 glintTint = mix(ubuf.uRimColor.rgb, ubuf.uAccentColor.rgb, 0.20);
        pointerGlint = glintTint * (pRim * 0.60 + pCore) * ubuf.uPointerActive * rimStrength;
    }

    // Subtle micro-dither to prevent 8-bit banding
    float dither = (hash12(fragPx) - 0.5) * (1.0 / 255.0);

    vec3 opticalLight = primarySpecular + secondaryCaustic + prismaticRim + pointerGlint;

    // Premultiplied compositing output: clean crystal transmission + razor-thin luminous rim
    vec3 premulBody = bodyRGB * bodyAlpha;
    float specAlpha = clamp(max(max(opticalLight.r, opticalLight.g), opticalLight.b), 0.0, 1.0);
    float outAlpha = specAlpha + bodyAlpha * (1.0 - specAlpha);
    vec3 outRGB = clamp(opticalLight + (1.0 - specAlpha) * premulBody + vec3(dither * outAlpha), vec3(0.0), vec3(outAlpha));

    fragColor = vec4(outRGB * mask, outAlpha * mask) * ubuf.qt_Opacity;
}
