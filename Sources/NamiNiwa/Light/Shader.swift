// Shared with the screen saver. All particle positions are procedural.
let gardenShader = #"""
#include <metal_stdlib>
using namespace metal;

struct Params {
    float4 clock; // elapsed seconds, pixel scale, vertical fit, light-trail mode
    float4 camera; // yaw, pitch, signal, noise
    float4 energy; // change, palette, visibility, zen
    float4 waves; // active wave count, excess RSSI variation
};

struct Dot {
    float4 position [[position]];
    float size [[point_size]];
    float3 light;
};

float random01(uint n) {
    n ^= n >> 16; n *= 0x7feb352du; n ^= n >> 15; n *= 0x846ca68bu; n ^= n >> 16;
    return float(n) / 4294967296.0;
}

float3 palette(float x, float mode) {
    float3 left = float3(0.12, 0.92, 0.85);
    float3 middle = float3(0.49, 0.58, 1.0);
    float3 right = float3(1.0, 0.58, 0.27);
    if (mode > 1.5) {
        left = float3(0.72,0.38,1.0); middle = float3(1.0,0.28,0.51); right = float3(1.0,0.76,0.32);
    } else if (mode > 0.5) {
        left = float3(0.12,0.42,1.0); middle = float3(0.06,0.95,1.0); right = float3(0.64,1.0,0.71);
    }
    return mix(mix(left, middle, smoothstep(-0.71,0.07,x)), right, smoothstep(0.06,0.7,x));
}

// A narrow crest followed by a lower trough. Front radius and fade are
// shared by the surface, the light trails and the sparkling crest particles.
float2 displacement(float2 pos, constant float4* fronts, uint count) {
    float height = 0.0, glow = 0.0;
    for (uint i = 0; i < count; ++i) {
        float4 front = fronts[i];
        float d = length(pos - front.xy) - front.z;
        if (abs(d) > 0.23) continue;
        float u = d / (0.044 + 0.022 * front.w);
        float envelope = front.w * exp(-u*u);
        height += envelope * (1.0 - 1.85*u*u);
        glow += envelope;
    }
    return float2(0.135*tanh(height*1.35), min(1.0, glow));
}

vertex Dot garden(uint id [[vertex_id]], constant Params& p [[buffer(0)]],
                  constant float4* fronts [[buffer(1)]]) {
    float t = p.clock.x;
    float strength = p.camera.z;
    float noise = p.camera.w;
    float change = p.energy.x;
    uint count = uint(p.waves.x);
    bool crest = id >= 178200u;
    bool halo = id >= 143200u && !crest;
    if (halo) id = (id - 143200u) * 4u;
    float a = random01(id + 324u), b = random01(id + 839239u), c = random01(id + 18562u);
    float3 v;
    float intensity, size, hue;
    bool trails = p.clock.w > 0.5;
    if (crest) {
        uint i = (id - 178200u) / 1024u;
        float4 front = fronts[i];
        float angle = 6.283185 * (float(id % 1024u) + a) / 1024.0;
        float2 pos = front.xy + (front.z + (b-0.5)*(0.012 + 0.035*c)) * float2(cos(angle),sin(angle));
        float lift = displacement(pos, fronts, count).x;
        v = float3(pos.x, lift + (c-0.5)*0.023 + 0.014*sin(4*angle+t), pos.y);
        // Bright arcs appear most clearly as the wave travels outward.
        float shimmer = 0.58 + 0.42*pow(abs(cos(angle*3.0 + t)), 4.0);
        intensity = (0.24+2.1*a*a) * front.w * shimmer * smoothstep(0.0,0.095,front.z);
        hue = front.x * 1.6;
        size = 2.2 + 4.4*c*c;
    } else if (id < 108000 && !trails) {
        // A folded sheet of points. Two superimposed ring waves meet on the sheet.
        float x = (float(id % 600u) + a * 0.6) / 600.0 * 3.0 - 1.5;
        float z = (float(id / 600u) + b * 0.6) / 180.0 * 1.56 - 0.78;
        float r = length(float2(x + 0.595, z));
        float s = length(float2(x - 0.595, z));
        float w = sin(5.5*x - 3.2*z + t*0.38) + 0.52*sin(8*z + 3.5*x - t*0.29);
        float l = sin(10*x + 7*z + t*0.61 + 1.4*w);
        float ripple = sin(21*r - 1.55*t) * exp(-1.95*r) + cos(23*s - 1.31*t) * exp(-2.4*s);
        float y = (0.092 + 0.055*change)*w + 0.038*l + (0.058 + change*0.105)*ripple;
        y += (c-0.5) * (0.006 + 0.038*noise + change*0.06);
        y *= smoothstep(0.0,0.34,min(r,s));
        v = float3(x, y, z);
        hue = x + 0.14*w - 0.18*z;
        float edge = 1.0 - smoothstep(0.34,0.78,abs(z));
        float glint = pow(max(0.0,cos(19*z + 1.8*w + l - t*0.4)),10.0);
        intensity = edge * (0.17 + 0.53*glint + 0.09*l) * (0.36 + a*a + 0.44*strength);
        size = 1.55 + 1.7*b*b + 0.65*glint;
    } else if (id < 140000) {
        // Each stream traces a continuous orbit with a noisy, tapering wake.
        uint i = trails ? id : id - 108000;
        uint group = i % (trails ? 6u : 3u);
        float g = float(group);
        float u = fract(a + t*(0.065+0.003*g));
        float lag = u*u;
        float h = t * 0.51 - lag * 4.5 + g*2.39996;
        float angle = b*6.283185;
        float spread = (0.004 + lag*(0.095+noise*0.07) + change*0.05) * c;
        if (trails) {
            float slow = t*0.127;
            v = float3(0.66*sin(1.25*h + slow) + 0.18*cos(h*2.3),
                       0.265*cos(h*1.68 + sin(slow+g)) + 0.09*sin(h*3.13 + slow),
                       0.44*sin(h*1.91 - slow));
            v += float3(cos(angle)*0.4, sin(angle), cos(angle))*spread;
            hue = sin(0.5*g + 0.7*h + slow);
            intensity = (0.04+0.38*c*c) * (1.0-u) * smoothstep(0.0,0.13,u);
            size = 1.6 + 3.7*b*b + 4.0*lag;
        } else {
            float x = u*2.08-1.04;
            float envelope = sin(u*3.14159);
            float wave = sin(5*x + t*0.42+g*0.58);
            float y = envelope*(0.11*wave + 0.061*cos(7*x-t*0.37+g*0.57)+0.052);
            float thickness = (0.008+0.037*noise+0.044*change+0.033*(1.0-wave))*c*c;
            v = float3(x,y + thickness*sin(angle),0.16*cos(5*x + g + t*0.4) + thickness*cos(angle));
            hue = x + 0.11*g - 0.19;
            intensity = envelope*envelope*(0.07+0.36*b*b)*(0.7+strength);
            size = 1.6 + 2.5*c*c;
        }
    } else {
        // Slowly drifting dust, with a few out-of-focus motes near the viewer.
        float q = random01(id + 10101u);
        v = float3((a-0.5)*3.1+0.055*sin(t*0.15+40*b),
                   (b-0.5)*1.3+0.052*sin(t*0.19+20*c),
                   (c-0.5)*2.1);
        hue = v.x+0.4*sin(6*b);
        size = (c > 0.93 ? 13.0 : 4.1)*q*q + 1.2;
        intensity = (0.25+0.19*sin(t*0.7+40*a))*(c > 0.93 ? 0.26 : 1.0);
    }
    float glow = 0;
    if (count != 0 && id < 140000u) {
        float2 response = displacement(v.xz, fronts, count);
        v.y += response.x * (trails ? 0.72 : 1.0);
        glow = response.y;
        size *= 1.0 + 0.30*glow;
        intensity *= 1.0 + 2.6*glow;
    }
    float yaw = p.camera.x, pitch = p.camera.y;
    float x = v.x*cos(yaw) + v.z*sin(yaw);
    float z = v.z*cos(yaw) - v.x*sin(yaw);
    float y = v.y*cos(pitch) - z*sin(pitch);
    float scale = 1.0 / (1.0 - z*0.32);
    float2 screen = float2(x,y*p.clock.z) * scale;
    float fade = 1.0 - smoothstep(0.54,1.0,abs(screen.y))*(1.0-0.8*p.energy.w);
    float3 tint = mix(palette(hue, p.energy.y), float3(0.92,0.98,1.0), glow*0.48);
    Dot d;
    d.position = float4(screen,0.5,1);
    d.size = max(1.0,size*p.clock.y*scale);
    float exposure = trails ? 1.04 + 0.36*strength : 1.55;
    // A soft surge of light on the flowing strands, leaving the sky still.
    if (id < 140000u) {
        exposure *= 1.0 + change * (trails ? 1.15 : 0.86);
        tint = mix(tint, float3(0.9, 0.96, 1.0), 0.16*change);
    }
    // Slow, cool highlights separate sustained changes from the impulse rings.
    if (id < 140000u && (trails || id >= 108000u)) {
        float gleam = p.waves.y * exp(-3.4*v.x*v.x);
        tint = mix(tint, float3(0.64,0.90,1.0), gleam*0.83);
        exposure *= 1.0 + 2.3*gleam;
        d.size *= 1.0 + 0.48*gleam;
    }
    d.light = mix(tint,float3(1),0.21*a*a)*intensity*fade*p.energy.z*exposure;
    if (halo) {
        d.size *= 5.0;
        d.light *= 0.048;
    }
    return d;
}

fragment float4 illuminate(Dot d [[stage_in]], float2 uv [[point_coord]]) {
    float2 f = uv*2.0 - 1.0;
    float r2 = dot(f,f);
    float glow = 0.68*exp(-6.0*r2) + 0.32*max(0.0,1.0-r2);
    return float4(d.light*glow, 0.0);
}
"""#
