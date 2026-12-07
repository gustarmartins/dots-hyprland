#version 300 es
#define ALLOW_INCLUDES
#extension GL_ARB_shading_language_include : enable
precision highp float;

in vec2 v_texcoord;
layout(location = 0) out vec4 fragColor;
uniform sampler2D tex;       // Hyprland's Kawase-filtered backdrop
uniform sampler2D sharpTex;  // the same live frame before downsampling
uniform int acrylicEnabled;
uniform vec4 acrylicExtent;
uniform float acrylicRadius;
uniform float acrylicRoundingPower;
uniform float acrylicRefraction;
uniform float acrylicBulb;
uniform float acrylicClarity;
uniform float acrylicAberration;
uniform vec4 acrylicTint;
uniform float acrylicStrength;
uniform int acrylicTransferFunction;
uniform float acrylicLuminanceScale;
uniform float noise;
uniform float brightness;

#include "defines.h"
#if USE_CM
uniform int sourceTF;
uniform int targetTF;
#include "CM.glsl"
#endif
#include "cm_helpers.glsl"
#include "blurFinish.glsl"

// Distance to the compositor's rounded box, with a unit outward normal.
float contour(vec2 p, vec2 halfSize, float radius, float power, out vec2 normal) {
    vec2 q = abs(p) - halfSize + radius;
    vec2 corner = max(q, vec2(0.0));
    float largest = max(corner.x, corner.y);
    if (largest > 0.0) {
        vec2 unit = corner / largest;
        if (power == 2.0) {
            normal = sign(p) * normalize(unit);
            return largest * length(unit) - radius;
        }
        vec2 weights = pow(unit, vec2(max(power - 1.0, 0.001)));
        normal = sign(p) * normalize(weights);
        return largest * pow(dot(unit, weights), 1.0 / power) - radius;
    }
    normal = sign(p) * (q.x > q.y ? vec2(1, 0) : vec2(0, 1));
    return max(q.x, q.y) - radius;
}

vec4 prepared(vec2 uv, vec2 inset) {
    return texture(sharpTex, clamp(uv, inset, 1.0 - inset));
}

// The 5x5 binomial kernel collapses to nine bilinear reads at 1.2 px spacing.
// Its central peak softens fine type without producing multiple edged copies.
vec4 apertureSample(vec2 uv, vec2 a, vec2 b, vec2 inset, float radius) {
    vec4 center = prepared(uv, inset);
    if (radius < 0.02)
        return center;
    vec4 axial = prepared(uv + a, inset) + prepared(uv - a, inset) +
                 prepared(uv + b, inset) + prepared(uv - b, inset);
    vec4 corners = prepared(uv + a + b, inset) + prepared(uv - a + b, inset) +
                   prepared(uv + a - b, inset) + prepared(uv - a - b, inset);
    return (36.0 * center + 30.0 * axial + 25.0 * corners) / 256.0;
}

vec4 glass(vec4 plain, vec2 uvDx, vec2 uvDy) {
    vec2 halfSize = max(0.5 * acrylicExtent.zw, vec2(0.5));
    vec2 p = gl_FragCoord.xy - acrylicExtent.xy - halfSize;
    float shortAxis = min(halfSize.x, halfSize.y);
    float radius = clamp(acrylicRadius, 0.0, shortAxis);
    float power = clamp(acrylicRoundingPower, 1.0, 10.0);
    vec2 normal;
    float sd = contour(p, halfSize, radius, power, normal);
    float aa = max(fwidth(sd), 0.75);
    float coverage = 1.0 - smoothstep(-aa, aa, sd);
    if (coverage <= 0.0)
        return plain;

    // A rolled shoulder meets a shallow, continuously bowed face. Give the
    // optical shoulder room to turn even when the outline has square corners.
    float width = min(max(acrylicBulb, 1.0), 0.8 * shortAxis);
    float shoulderSD = sd;
    if (radius < width)
        shoulderSD = contour(p, halfSize, width, power, normal);
    float shoulder = smoothstep(-width, 0.0, shoulderSD);
    vec2 local = clamp(p / halfSize, -1.0, 1.0);
    vec2 aspect = shortAxis / halfSize;
    vec2 bow = local * (0.65 + 0.35 * aspect) * (1.0 - 0.55 * local.yx * local.yx);
    // Gradients of two broad, oblique variations in glass thickness. A straight
    // background line now bends within the face, even far from a window edge.
    // The profile is fixed to the pane, so still content does not swim at idle.
    const vec2 first = vec2(3.15, 2.65);
    const vec2 second = vec2(-1.90, 3.50);
    vec2 slope = 2.25 * sin(dot(first, local) + 0.35) * normalize(first * aspect)
               + 1.65 * sin(dot(second, local) - 0.85) * normalize(second * aspect);
    float body = mix(0.40, 1.0, smoothstep(16.0, 110.0, shortAxis)) * (1.0 - shoulder);
    vec3 surface = normalize(vec3(1.15 * bow + body * slope + 4.6 * shoulder * normal, 1.0));
    vec3 ray = refract(vec3(0, 0, -1), surface, 1.0 / 1.5);
    vec2 travel = ray.xy / -ray.z;
    // Respect the native provider's damage margin and scale down for thin bars.
    float reach = acrylicRefraction * min(1.0, shortAxis / 52.0) * acrylicStrength;
    vec2 pixels = travel / max(1.0, length(travel)) * reach;
    vec2 offset = pixels.x * uvDx + pixels.y * uvDy;
    vec2 inset = 0.5 / vec2(textureSize(sharpTex, 0));
    float spread = acrylicAberration * shoulder;
    vec2 uv = v_texcoord + offset * (1.0 - 0.5 * spread);

    // Blur and detail follow the same ray. Mixing a stationary copy here
    // leaves a second outline on moving text. Both endpoints cover the rim.
    // On large reading panels, keep vivid curved refraction across the face
    // while gently smoothing micro-text chatter inside the flat reading core.
    float clarity = clamp(acrylicClarity, 0.0, 1.0);
    float clarity2 = clarity * clarity;
    float panelFactor = smoothstep(56.0, 140.0, shortAxis);
    float interiorSoften = (1.0 - shoulder) * panelFactor * smoothstep(0.0, 0.14, 1.0 - clarity);
    float detail = acrylicStrength * clarity2 * clarity2 * mix(1.0, 0.88, interiorSoften);
    float aperture = min(1.65, 9.0 * (1.0 - clarity)) * (1.0 + 0.08 * shoulder + 0.08 * interiorSoften);
    vec2 tapA = aperture * uvDx;
    vec2 tapB = aperture * uvDy;
    vec4 light = vec4(0);
    if (detail < 1.0)
        light = toLinear(texture(tex, clamp(uv, inset, 1.0 - inset)), acrylicTransferFunction);
    if (detail > 0.0) {
        vec4 sharp = apertureSample(uv, tapA, tapB, inset, aperture);
        if (spread * length(pixels) > 0.30) {
            vec4 red = apertureSample(v_texcoord + offset, tapA, tapB, inset, aperture);
            vec4 blue = apertureSample(v_texcoord + offset * (1.0 - spread), tapA, tapB, inset, aperture);
            sharp.r = red.r * sharp.a / max(red.a, 0.001);
            sharp.b = blue.b * sharp.a / max(blue.a, 0.001);
        }
        light = mix(light, toLinear(sharp, acrylicTransferFunction), detail);
    }

    float transmission = exp(-acrylicTint.a * (0.45 + 0.55 * shoulder) * acrylicStrength);
    light.rgb = mix(acrylicTint.rgb * light.a, light.rgb, transmission);
    float rim = 1.0 - smoothstep(0.0, 2.5, -sd);
    float outerEdge = 1.0 - smoothstep(0.0, 1.25, -sd);
    float key = dot(normal, vec2(-0.50, 0.866));
    float reflection = rim * (0.036 + 0.17 * max(key, 0.0));
    reflection += 0.085 * shoulder * pow(max(dot(surface, normalize(vec3(-0.4, 0.65, 1.0))), 0.0), 16.0);
    light.rgb *= 1.0 - (0.14 * rim * max(-key, 0.0) + 0.06 * outerEdge) * acrylicStrength;
    light.rgb += vec3(acrylicLuminanceScale * light.a * reflection * acrylicStrength);
    return mix(plain, fromLinear(light, acrylicTransferFunction), coverage);
}

void main() {
    vec2 uvDx = dFdx(v_texcoord);
    vec2 uvDy = dFdy(v_texcoord);
    vec4 color = texture(tex, v_texcoord);
    if (acrylicEnabled != 0 && acrylicStrength > 0.0)
        color = glass(color, uvDx, uvDy);
    fragColor = blurFinish(color, v_texcoord, noise, brightness
#if USE_CM
                           , sourceTF, targetTF, convertMatrix, srcTFRange, dstTFRange
#endif
    );
}
