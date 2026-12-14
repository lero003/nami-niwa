// Each branch is rendered in its own moving frame. The frame spans the Mac
// and one metric. Endpoints stay pinned as waves pass through the strands.
let connectionShader = #"""
float3 linkColor(uint slot, float phase) {
    if (slot == 0u) return float3(0.83,0.92,1.0);
    if (slot == 1u) return mix(float3(0.04,0.46,0.98),float3(0.18,1.0,0.76),phase);
    // Hue separates strands visually, independent of the radio band.
    float hue = fract(0.618034*float(slot-2u)+0.04+0.105*phase);
    float3 tint = 0.5+0.5*cos(6.283185*(hue+float3(0.0,0.667,0.333)));
    return 0.125 + 0.87*tint*tint;
}

Dot connectionDot(uint vid, constant Params& p, constant float4* fronts,
                  constant float4* points) {
    uint count = uint(p.links.x);
    uint nodes = count*2304u;
    uint perRecord = uint(p.links.z);
    uint end = nodes + 46080u + (count-2u)*perRecord;
    float time = p.clock.x;
    float aspect = p.links.y;
    float2 pos;
    float3 color;
    float size, light;
    float a = random01(vid+13241u), b = random01(vid+715u);
    float c = random01(vid+5521u), d = random01(vid+92661u);
    if (vid < nodes) {
        uint slot = vid / 2304u;
        uint j = vid % 2304u;
        float4 node = points[slot];
        float t = time*(0.25+float(slot)*0.023);
        float angle = 6.283185*a+t;
        float r = 0.017 + 0.044*b*b;
        float2 offset = float2(cos(angle),sin(angle)*0.62);
        float s = sin(t+slot), k=cos(t+slot);
        offset = float2(offset.x*k-offset.y*s,offset.x*s+offset.y*k);
        color = linkColor(slot,0.64);
        light = (0.09+0.44*c*c)*node.w;
        size = 1.3+1.8*d;
        if (j < 3u) {
            r = 0;
            size = j==0u ? 11.0 : (j==1u ? 52.0 : 170.0);
            light = j==0u ? 3.2 : (j==1u ? 0.84 : 0.19);
            if (j == 0u) color = mix(color,float3(1),0.72);
        } else if (j < 800u) {
            r = 0.028 + 0.002*sin(3*angle+t);
            light *= 0.64;
        } else {
            r *= 0.65 + 1.38*d;
            light *= (1.0-b*0.86);
        }
        if (slot > 1u) {
            r *= 0.41;
            size *= j < 3u ? 0.56 : 0.80;
            light *= j < 3u ? 0.84*smoothstep(0.0,0.5,node.w) : 0.50;
        }
        pos = node.xy + offset*r*float2(1,aspect)*(slot==0u ? 1.30 : 1.0);
    } else if (vid < end) {
        uint index = vid-nodes;
        bool main = index < 46080u;
        uint lane = main ? 1u : 2u + (index-46080u)/perRecord;
        uint j = main ? index : (index-46080u)%perRecord;
        float4 node = points[lane];
        float2 start = points[0].xy;
        float2 axis = (node.xy-start)/float2(1,aspect);
        float span = length(axis);
        float2 normal = normalize(float2(-axis.y,axis.x));
        float seed = float(lane)*1.91;
        float motion = main ? p.energy.x : 0.0;
        float noise = main ? (p.links.w > 0 ? p.camera.w : 0.24) : (node.z >= 0 ? node.z : 0.24);
        float t = time*(main ? 0.77 : 0.54);
        float strand = float(j%13u)/12.0;
        float u = fract(a + time*(0.038 + 0.009*strand));
        float envelope = pow(max(0.0,sin(3.14159*u)),0.83);
        float pulse = 0, twist = 0;
        // Only a measured change at the Mac launches a transient. It fans out from
        // the common center, never from a cached light as if that network had changed.
        if (main || u < 0.40) {
            for (uint i=0;i<uint(p.waves.x);++i) {
                float4 w = fronts[i];
                float x = main ? u : u*2.1;
                float z = (x-w.z*1.18)/0.11;
                float gain = w.w*exp(-z*z);
                if (!main) gain *= 0.55*(1.0-smoothstep(0.16,0.4,u));
                pulse += gain;
                twist += gain * sign(w.y)*cos(2.7*z);
            }
            pulse = min(1.0,pulse);
            twist = tanh(twist);
        }
        float disturbance = pulse + motion*0.74;
        float freq = 8.7*u - t + 2.2*strand + seed;
        float curl = 14.4*u + t*1.26 - 3.4*strand;
        float roll = 6.28*strand + 5*u - t*0.52;
        float ripple = sin(freq) + 0.45*cos(curl) + 0.55*sin(roll);
        float width = main ? 0.071 : 0.019;
        if (main) width *= 1.0 + 0.85*(p.camera.z - 0.5);
        width *= 0.83 + 0.85*noise;
        float veil = 0.006 + ((main ? 0.095 : 0.022) + noise*0.08 + 0.13*disturbance)*pow(b,4.0);
        float h = width*ripple + (main ? 0.062 : 0.017)*(strand-0.5) + (main ? 0.16 : 0.09)*twist;
        h += (c-0.5)*veil + disturbance*0.055*sin(31*u+5*strand-3*t);
        float depth = (width*cos(roll) + (d-0.5)*veil + 0.06*sin(curl))*envelope;
        float rollView = p.camera.y-0.29;
        float rise = (h*envelope*cos(rollView)-depth*sin(rollView));
        float z = h*envelope*sin(rollView)+depth*cos(rollView);
        float scale = 1.0/(1.0 - 0.63*z);
        float2 v = axis*u + normal*rise;
        pos = start + v*float2(1,aspect)*scale;
        float glint = pow(max(0.0,cos(13*u+2*strand-seed-t)),6.0);
        float fire = pow(d,9.0);
        color = linkColor(lane,0.50+0.48*sin(4.2*u+strand*2+t*0.4));
        color = mix(color,float3(0.76,0.9,1),0.37*exp(-6*u) + 0.22*pulse);
        size = (1.42+1.24*c+2.45*fire+0.86*disturbance)*scale;
        light = (0.095+0.14*d+0.48*fire)*(0.6+glint+0.24*sin(roll));
        light *= (0.12 + 0.88*envelope)*(1.0+2.9*disturbance);
        light *= node.w*(main ? 1.86 : 1.23*sqrt(16000.0/float(perRecord)))*span;
        if (j >= (main ? 38000u : perRecord*4u/5u)) {
            float halo = main ? p.waves.y : 0.0;
            size *= 5.4 + 6.0*halo;
            light *= 0.056 + 0.04*halo;
        }
    } else {
        pos = float2(2.2*a-1.1+0.025*sin(0.3*time+b*80),2*b-1+0.041*cos(0.18*time+c*50));
        color = float3(0.52,0.64,1.0);
        size = 1.3+2.3*c*c;
        light = (0.05+0.14*d)*(.55+.4*sin(a*45+time*0.24));
    }
    float fade = mix(smoothstep(-0.84,-0.60,pos.y)*(1.0-smoothstep(0.64,0.91,pos.y)),1.0,p.energy.w);
    Dot result;
    result.position = float4(pos,0.5,1);
    result.size = max(1.0, size*p.clock.y);
    result.light = color*light*fade;
    return result;
}
"""#
