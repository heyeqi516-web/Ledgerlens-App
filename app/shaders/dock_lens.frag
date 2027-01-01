// A single backdrop for the long capsule and the moving thumb.
// Work in physical pixels. No frames, history or external textures are retained.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;       // supplied by Flutter's image filter
uniform vec4 uBounds;     // physical origin, width, height
uniform vec4 uLens;       // local centre x, width, height, press
uniform vec2 uLook;       // dark mode, signed travel
uniform sampler2D uInput;
out vec4 fragColor;

vec2 texel(vec2 p) {
    vec2 uv = clamp(p / uSize, vec2(0.0), vec2(1.0));
#ifdef IMPELLER_TARGET_OPENGLES
    uv.y = 1.0 - uv.y;
#endif
    return uv;
}

vec4 sampleAt(vec2 p) { return texture(uInput, texel(p)); }

// Capsule cross section. Distance increases towards the interior. Return
// the outward normal and the optical depth of the nearest curved wall.
vec3 section(vec2 p, vec2 halfSize) {
    float r = min(halfSize.x, halfSize.y);
    vec2 arm = max(halfSize - r, vec2(0.0));
    vec2 delta = p - clamp(p, -arm, arm);
    float n = length(delta);
    return vec3(delta / max(n, 0.001), r - n);
}

float bevel(float depth, float width) {
    float t = clamp(depth / width, 0.0, 1.0);
    float fall = 1.0 - t;
    return fall * fall * (1.0 + t);
}

vec4 refractPage(vec2 px) {
    vec2 size = uBounds.zw;
    // A retained backdrop can be a full render target, or a surface
    // cropped to the clip. In the latter case its origin is local.
    vec2 pad = 0.5 * (uSize - size);
    vec2 start = mix(pad, uBounds.xy, step(uBounds.xy + size - 1.0, uSize));
    vec2 p = px - start;
    float h = size.y;
    vec3 wall = section(p - size * 0.5, size * 0.5);
    if (wall.z < -1.0) {
        return sampleAt(px);
    }
    vec3 thumb = section(p - vec2(uLens.x, h * 0.5), uLens.yz * 0.5);
    float lift = uLens.w;
    float inside = smoothstep(-0.012*h, 0.018*h, thumb.z);
    float rim = bevel(wall.z, 0.216*h);
    float cut = bevel(thumb.z, 0.18*h) * inside;
    // Both curved walls bend the live page. The flat part of the glass
    // transmits it nearly straight; pressing increases the optical depth.
    vec2 bend = wall.xy * (0.184 * rim) + thumb.xy * ((0.108 + 0.09 * lift) * cut);
    bend += (p - vec2(uLens.x, h * 0.5)) / h * (0.057 + 0.085 * lift) * inside;
    vec2 q = px - bend * h;
    float edge = max(rim, cut);
    // Use a single live backdrop. A different rotation per device pixel
    // removes the parallel copies produced by a sparse, fixed blur kernel.
    // Unlike a frame-dependent jitter it cannot shimmer while stationary.
    float turn = 6.2831853 * fract(52.982 * fract(dot(floor(px), vec2(.06711,.00584))));
    float radius = h * mix(.096, .010, edge);
    vec2 ray = vec2(cos(turn), sin(turn)) * radius;
    const mat2 golden = mat2(-.737369, .67549, -.67549, -.737369);
    vec4 soft = vec4(0.);
    for (int i = 0; i < 16; ++i) {
        float t = (float(i) + .5) / 16.;
        soft += sampleAt(q + ray * sqrt(t)) * (1.6 - 1.2*t);
        ray = golden * ray;
    }
    soft *= .0625;
    vec2 dispersion = bend * (0.048*h);
    vec3 split = vec3(sampleAt(q + dispersion).r, soft.g, sampleAt(q - dispersion).b);
    vec3 color = mix(soft.rgb, split, edge * 0.44);
    float lum = dot(color, vec3(0.213, 0.715, 0.072));
    // Attenuate only high-contrast backgrounds behind ink. Uniform white
    // or black pages keep their tone and the rim stays optically clear.
    float dark = uLook.x;
    float glare = mix(1.0 - lum, lum, dark);
    float veil = smoothstep(0.19, 0.91, glare) * (1.0 - edge) * 0.66;
    color = mix(vec3(lum), color, 1.12);
    color = mix(color, mix(vec3(0.98, 0.99, 1.0), vec3(0.065, 0.09, 0.14), dark), veil);
    vec2 sun = normalize(vec2(-0.66 + 0.48 * uLook.y, -0.84));
    float reflection = dot(wall.xy, sun);
    float arc = pow(abs(reflection), 4.0) * rim;
    float shine = pow(abs(dot(thumb.xy, sun)), 5.0) * cut;
    color += (1.0 - color) * (arc * 0.38 + shine * (0.41 + lift * 0.34));
    color *= 1.0 - (rim - arc) * 0.13;
    return vec4(clamp(color, vec3(0.0), vec3(soft.a)), soft.a);
}

void main() {
    fragColor = refractPage(FlutterFragCoord().xy);
}
