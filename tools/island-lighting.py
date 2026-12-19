#!/usr/bin/env python3
"""Derive LiquidIslandMusic lighting without modifying Vendor or live Theseus.
Preserves the original Theseus Clear side-band dark rim (GLASS_BAND_EXTENT_PT /
GLASS_BAND_REMAP) untouched from Vendor, keeps the 1.3x edge glow gain with 0.8
linear mix (-20% visible white edge glow), and keeps the opaque non-black
backdrop outside the circular SDF for CABackdropLayer continuous corner clipping.
"""
from pathlib import Path
import argparse, hashlib, json

P = Path(__file__).resolve().parents[1]
VENDOR = P / 'Vendor/Theseus/Sources/Theseus/Shaders/TheseusShaders.metal'
GAIN = 1.3
EDGE_GLOW_MIX = 0.8

HELPER = '''// LiquidIslandMusic: lighting gain helper (original Theseus Clear side band preserved).
static float liIslandEdgeAmplitude(float value) { return value * 1.3f; }

'''

GLOW_COMPOSITE = '''    if (light > 0.0) {
        float3 baseClamped = clamp(color, 0.0, 1.0);
        float3 glowed = clamp(color + liIslandEdgeAmplitude(light) * (glassVibrancy(color, params.glassHighlight) - color), 0.0, 1.0);
        color = mix(baseClamped, glowed, 0.8);
    }'''

OPAQUE_FEATHER_BEFORE = '''        if (dist < 0.5 * feather) {
            if (feather > 0.0) {
                color.a *= half(clamp(0.5 - dist / feather, 0.0, 1.0));
            }
        } else if (params.glassRim.x > 0.0) {'''

OPAQUE_FEATHER_AFTER = '''        if (dist < 0.5 * feather) {
            if (feather > 0.0 && params.glassRim.x <= 0.0) {
                color.a *= half(clamp(0.5 - dist / feather, 0.0, 1.0));
            }
        } else if (params.glassRim.x > 0.0) {'''

OPAQUE_OUTSIDE_BEFORE = '            color = half4(0.0h, 0.0h, 0.0h, half(shade));'
OPAQUE_OUTSIDE_AFTER = '''            float3 outsideBackdrop = float3(sourceTexture.sample(textureSampler, in.texCoord).rgb) * (1.0 - shade);
            color = half4(half3(clamp(outsideBackdrop, 0.0, 1.0)), 1.0h);'''

FULL_REFRACT_BEFORE = '''                    float2 z = nativeGlass
                        ? q - ng * innerOff'''
FULL_REFRACT_AFTER = '''                    float2 liRel = (q - scaledCenter) / max(warpHalf, float2(1.0));
                    float liR2 = clamp(dot(liRel, liRel), 0.0, 2.0);
                    float2 liDomeOff = liRel * (0.40 + 0.60 * liR2) * (min(warpHalf.x, warpHalf.y) * 0.10 * share);
                    float2 z = nativeGlass
                        ? q - ng * innerOff - liDomeOff'''

PATCHES = (
    ('    float2 pixelPos = in.texCoord * params.viewSize;',
     '    bool liClipped = params.lens26.x <= 0.5 && params.lens26Blue1.z > 0.5;\n'
     '    float2 liVisibleSize = liClipped ? params.lens26Blue1.zw : params.viewSize;\n'
     '    float2 pixelPos = (liClipped ? params.lens26Blue1.xy : float2(0.0)) + in.texCoord * liVisibleSize;', 1),
    ('            float2 toUV = params.stretchScale / max(params.viewSize, float2(1.0));',
     '            float2 toUV = params.stretchScale / max(liVisibleSize, float2(1.0));', 1),
    ('static half4 glassRimComposite(', HELPER + 'static half4 glassRimComposite(', 1),
    ('params.glassShadow.x * clamp(ring, 0.0, 1.0)',
     'liIslandEdgeAmplitude(params.glassShadow.x) * clamp(ring, 0.0, 1.0)', 1),
    ('glassDropShadow(dropD, params.glassShadow.z, params.glassShadow.y)',
     'glassDropShadow(dropD, params.glassShadow.z, liIslandEdgeAmplitude(params.glassShadow.y))', 2),
    ('    color += light * (glassVibrancy(color, params.glassHighlight) - color);',
     GLOW_COMPOSITE, 1),
    (OPAQUE_FEATHER_BEFORE, OPAQUE_FEATHER_AFTER, 1),
    (OPAQUE_OUTSIDE_BEFORE, OPAQUE_OUTSIDE_AFTER, 1),
    (FULL_REFRACT_BEFORE, FULL_REFRACT_AFTER, 1),
)


def transform(source):
    out = source
    for before, after, count in PATCHES:
        if out.count(before) != count:
            raise ValueError('lighting anchor mismatch: ' + before)
        out = out.replace(before, after)
    return out


def build(output):
    raw = VENDOR.read_bytes()
    source = raw.decode()
    generated = transform(source)
    output = Path(output)
    output.write_text(generated)
    return {
        'gain': GAIN,
        'edgeGlowMix': EDGE_GLOW_MIX,
        'edgeGlowReductionPercent': 20,
        'increasePercent': 30,
        'originalSideBandRestored': True,
        'opaqueBackdropOutsideSDF': True,
        'vendorSHA256': hashlib.sha256(raw).hexdigest(),
        'generatedSHA256': hashlib.sha256(generated.encode()).hexdigest(),
        'patchSites': sum(count for _, _, count in PATCHES),
        'vendorUnmodified': True,
    }


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(build(args.output), indent=2))
