#include <metal_stdlib>
using namespace metal;

// Rivelo in vetro del marchio, per macOS, iPadOS e iOS.
//
// Portato dallo shader WebGL che la pagina iniziale del sito usa per lo
// stesso effetto, a sua volta derivato da zanwei/glass-icon-reveal (MIT):
// https://github.com/zanwei/glass-icon-reveal
//
// La matematica è identica — rifrazione attraverso una lastra con lo spigolo
// arrotondato, dispersione per lunghezza d'onda, fuoco agli angoli — così le
// due versioni si assomigliano davvero invece di somigliarsi all'incirca.
//
// La struttura degli uniform rispecchia campo per campo quella dichiarata in
// Swift: prima tutti gli scalari, poi i vettori a due, poi quelli a quattro.
// Scambiare due righe qui dentro senza farlo anche là significa leggere un
// campo al posto di un altro, e lo shader non se ne accorge.

struct GlassUniforms {
    float tile;
    float texSize;
    float boxFrac;
    float plateScale;
    float shapeN;
    float cornerN;
    float optics;
    float plateAlpha;
    float logoHalf;
    float bold;
    float blur;
    float frost;
    float dome;
    float drop;
    float pinch;
    float tilt;
    float rim;
    float halo;
    float shadow;
    float ghost;
    float ripR;
    float ripA;
    float bare;
    float reach;
    float cornerPull;
    float streak;
    float widen;
    float slab;
    float etaSpread;
    float focus;
    float focusK;
    float focusSplit;
    float rimLine;
    float cornerOn;
    float dissolve;
    float glow;
    float faceDisp;
    float vivid;
    float disp;
    float doubleBevel;
    float bevelW;
    float spec;
    float iconPlate;
    float useColor;
    float lightScene;
    float lightGlass;
    float keep;
    float sheen;
    float sweep;
    float lightAng;
    float2 center;
    float2 logoOff;
    float2 pad;
    float4 bg;
    float4 plateCol;
    float4 logoCol;
};

struct VertexOut {
    float4 position [[position]];
};

// Triangolo che copre lo schermo, senza buffer di vertici.
vertex VertexOut glass_vertex(uint vid [[vertex_id]]) {
    const float2 p[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
    VertexOut o;
    o.position = float4(p[vid], 0.0, 1.0);
    return o;
}

static inline float2 rot(float2 v, float a) {
    float c = cos(a), s = sin(a);
    return float2(c * v.x - s * v.y, s * v.x + c * v.y);
}

static inline float gauss(float x, float c, float w) { float d = (x - c) / w; return exp(-0.5 * d * d); }
static inline float band(float x, float a, float b, float w) {
    return smoothstep(a - w, a, x) * (1.0 - smoothstep(b, b + w, x));
}
static inline float bump(float x, float c, float w) { float d = (x - c) / w; return exp(-0.5 * d * d); }

// Spettro visibile, dal rosso (0) al violetto (1).
static inline float3 spectrum(float x) {
    return float3(bump(x, 0.34, 0.2) + 0.08 * bump(x, 0.93, 0.05),
                  bump(x, 0.58, 0.1),
                  bump(x, 0.8, 0.11));
}

static inline float hashNoise(float2 p) {
    return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453);
}

// Campo della superellisse. Restituisce la distanza con segno (− dentro);
// g vale 1 sul bordo.
static inline float shapeField(float2 p, float scale, float n,
                               thread float2 &nOut, thread float &g, thread float2 &dg) {
    float2 pp = p / scale;
    float2 a = max(fabs(pp), float2(1e-6));
    g = pow(pow(a.x, n) + pow(a.y, n), 1.0 / n);
    dg = sign(pp) * pow(a, float2(n - 1.0)) * pow(max(g, 1e-6), 1.0 - n);
    float dgl = max(length(dg), 1e-6);
    nOut = dg / dgl;
    return (g - 1.0) / dgl * scale;
}

// Raggio di curvatura del contorno che passa per p.
static inline float contourRadius(float2 p, float scale, float n) {
    float2 a = max(fabs(p / scale), float2(1e-4));
    float2 a1 = pow(a, float2(n - 1.0));
    float2 a2 = pow(a, float2(n - 2.0));
    float k = (n - 1.0) * (a2.x * a1.y * a1.y + a2.y * a1.x * a1.x) / pow(max(dot(a1, a1), 1e-30), 1.5);
    return scale / max(k, 1e-3);
}

// Dove guarda il vetro attraversato a x = s / bwF: una lastra alta `slab`
// sopra il logo, con lo spigolo a quarto di cerchio di raggio bwF. Una linea
// di vista verticale si piega verso l'interno per la legge di Snell, quindi
// il bordo esterno pesca più in profondità e la vista rientra sulla faccia.
static inline float2 refractSample(float x, float bwF, float eta, float R, float2 dirOut,
                                   float2 p, float dome, float offMul, float optics, float slab) {
    float u = clamp(1.0 - x, 0.0, 0.995);
    float th = asin(u), thr = asin(u / eta);
    float z = slab + bwF * sqrt(1.0 - u * u);
    float off = offMul * z * tan(th - thr);
    off = off / (1.0 + off / (6.0 * R));
    return p - (dirOut * off + p * dome) * optics;
}

struct LogoSample { float3 color; float alpha; };

// aa: impronta di un pixel dello schermo in unità della tessera.
static LogoSample logoAt(float2 q, float blur, float aa,
                         constant GlassUniforms &U,
                         texture2d<float> sdfTex, texture2d<float> colTex, sampler smp) {
    float L = U.logoHalf;
    float k = 0.5 * U.boxFrac / L;
    float2 uv = float2(0.5 + (q.x - U.logoOff.x) * k, 0.5 - (q.y - U.logoOff.y) * k);
    float d = sdfTex.sample(smp, uv).r / k;
    float w = 0.75 * aa + blur;
    float a = 1.0 - smoothstep(-w, w, d - U.bold * L);
    float3 c = U.logoCol.rgb;
    if (U.useColor > 0.5) {
        float lod = log2(max(1.0, w * k * U.texSize));
        float4 c0 = colTex.sample(smp, uv, level(lod));
        float4 c1 = colTex.sample(smp, uv, level(lod + 3.0));
        float4 c2 = colTex.sample(smp, uv, level(7.0));
        c = c2.rgb / max(c2.a, 1e-4);
        c = mix(c, c1.rgb / max(c1.a, 1e-4), smoothstep(0.0, 0.06, c1.a));
        c = mix(c, c0.rgb / max(c0.a, 1e-4), smoothstep(0.02, 0.3, c0.a));
    }
    LogoSample out;
    out.color = c;
    out.alpha = a;
    return out;
}

fragment float4 glass_fragment(VertexOut in [[stage_in]],
                               constant GlassUniforms &U [[buffer(0)]],
                               texture2d<float> sdfTex [[texture(0)]],
                               texture2d<float> colTex [[texture(1)]],
                               sampler smp [[sampler(0)]]) {
    float px = 2.0 / U.tile;
    // Metal conta le righe dall'alto, WebGL dal basso: si ribalta la y così
    // la cronologia e le luci restano quelle della versione web.
    float2 frag = float2(in.position.x, U.center.y * 2.0 - in.position.y);
    float2 p = (frag - U.center) * px;

    LogoSample lg = logoAt(p, U.blur, px, U, sdfTex, colTex, smp);
    float3 plain = mix(U.bg.rgb, lg.color, lg.alpha * U.bare);

    float2 nOut, dg; float g;
    float sd = shapeField(p, U.plateScale, U.shapeN, nOut, g, dg);
    float s = -sd;
    float bw = max(U.bevelW, 0.004) * U.plateScale;
    float x = clamp(s / bw, 0.0, 1.0);
    float R = contourRadius(p, U.plateScale, U.shapeN);
    float2 pq = p * p;
    float diag = 4.0 * pq.x * pq.y / max((pq.x + pq.y) * (pq.x + pq.y), 1e-6);
    float tilt = mix(1.0 - U.tilt, 1.0, smoothstep(-0.02, 0.02, p.x * p.y));
    float pinchPart = U.pinch * min(g * g, 1.0) * diag * diag * tilt;
    float dome = U.dome * (1.0 - min(g * g, 1.0)) + pinchPart;
    float2 dirOut = normalize(mix(nOut, p / max(length(p), 1e-4), 0.2));
    float cornerness = max(smoothstep(0.1, 0.9, 4.0 * nOut.x * nOut.x * nOut.y * nOut.y),
                           smoothstep(0.15, 0.75, diag));
    float offMul = 1.0 + 0.4 * max(U.cornerPull - 1.0, 0.0) * tilt * cornerness * U.cornerOn;
    float2 focus = sign(p) * (pow(0.5, 1.0 / U.shapeN) - U.focus * 0.70710678) * U.plateScale;
    float focusW = tilt * cornerness * U.optics * U.cornerOn;
    float bwF = max(U.reach, 0.004) * (1.0 + U.widen * tilt * cornerness * U.cornerOn);
    float xf = clamp(s / bwF, 0.0, 1.0);
    float2 qc = refractSample(xf, bwF, 1.5, R, dirOut, p, dome, offMul, U.optics, U.slab);
    float foot = max(max(length(dfdx(qc)), length(dfdy(qc))), 0.25 * px);

    float3 bg = U.bg.rgb;
    float3 lift = mix(U.bg.rgb + float3(0.06), mix(U.bg.rgb, float3(1.0), 0.55), U.lightScene);
    if (U.ghost > 0.001) {
        float2 gn, gdg; float gg;
        float gsd = shapeField(p, 1.0, U.cornerN, gn, gg, gdg);
        bg = mix(bg, lift, U.ghost * 0.12 * (1.0 - smoothstep(-0.16, 0.14, gsd)));
        bg *= 1.0 - U.ghost * 0.03 * U.lightScene * exp(-max(gsd, 0.0) / 0.12) * step(0.0, gsd);
    }
    float outside = max(sd, 0.0);
    if (U.ripA > 0.001) {
        float d0 = (U.ripR - 1.0) * U.plateScale;
        float rx = (sd - d0) / 0.022;
        float ring = exp(-rx * rx);
        bg += U.ripA * ring * (0.04 * (0.55 + 0.45 * dot(nOut, normalize(float2(-0.5, 0.8))))) * mix(0.5, 1.0, U.lightScene);
        bg -= U.ripA * 0.016 * U.lightScene * exp(-(rx - 1.6) * (rx - 1.6));
    }
    float shadowFall = max(sd, 0.0) / (0.9 * U.plateScale);
    bg *= 1.0 - U.shadow * 0.03 * exp(-shadowFall * shadowFall) * step(0.0, sd);
    float3 haloCol = mix(float3(0.62, 0.69, 0.80), float3(1.0), U.lightScene);
    bg = mix(bg, haloCol,
             clamp(U.halo * (0.30 * exp(-outside / (0.025 * U.plateScale))
                             + 0.07 * exp(-outside / (0.12 * U.plateScale))), 0.0, 1.0) * step(0.0, sd));

    float3 col = bg;
    float soft = px + U.blur * 0.8 + 0.06 * U.dissolve * (1.0 - U.keep) * U.plateScale;
    if (sd < soft) {
        float y1 = 1.0 - x;
        const float K = 2.6;
        float base1 = max(1.0 - pow(y1, K), 1e-4);
        float db = min(pow(y1, K - 1.0) * pow(base1, 1.0 / K - 1.0), 25.0);
        float s1 = bw * 0.62;
        float w2 = bw * 0.22;
        float t2 = clamp((s - s1) / w2, -1.0, 1.0);
        float dh2 = U.doubleBevel * bw * 0.16;
        float dd = dh2 * 0.5 * cos(t2 * 1.5707963) * 1.5707963 / w2 * step(fabs(t2), 0.999);
        float2 gDome = -U.dome * 2.0 * g * dg * step(g, 1.0);
        float2 grad = -(db + dd) * nOut + gDome;

        float3 back = mix(U.bg.rgb, U.plateCol.rgb, U.iconPlate);
        float3 liftG = mix(back + float3(0.06), mix(back, float3(1.0), 0.55), U.lightGlass);
        float rblur = U.blur + 0.05 * length(qc - p) + min(U.glow * U.optics * (1.0 - xf) * foot / px, 0.04);

        float cornerW = smoothstep(0.1, 0.9, 4.0 * nOut.x * nOut.x * nOut.y * nOut.y);
        float streak = 0.35 * U.streak * bw * mix(0.15, 1.0, cornerW) * pow(1.0 - xf, 1.5) * U.optics;
        float2 tangent = float2(-nOut.y, nOut.x);
        float3 acc = float3(0.0), wsum = float3(0.0);
        for (int i = 0; i < 20; i++) {
            float lam = (float(i) + 0.5) / 20.0;
            float c = U.disp * (1.0 - 2.0 * lam);
            float2 along = tangent * (streak * 2.0 * (fract(float(i) * 0.618034 + 0.31) - 0.5));
            float cf = U.disp * (1.0 - 2.0 * lam) * (lam > 0.5 ? 1.0 : 0.5);
            float2 sp = refractSample(xf, bwF, 1.5 + U.etaSpread * c, R, dirOut, p + along,
                                      dome + pinchPart * 0.3 * c, offMul, U.optics, U.slab);
            float2 focusL = focus - sign(p) * (0.70710678 * U.focusSplit * c * U.plateScale);
            float wFocus = pow(1.0 - xf, U.focusK) * smoothstep(0.0, U.rimLine * (1.0 + 0.6 * c), xf);
            sp = mix(sp, mix(p + along, focusL, wFocus), focusW);
            float faceOnly = smoothstep(0.7, 1.0, xf) * U.optics;
            sp *= 1.0 + U.faceDisp * cf * faceOnly;
            LogoSample l = logoAt(sp, rblur + 0.12 * streak + U.faceDisp * 0.5 * max(c, 0.0) * faceOnly,
                                  foot, U, sdfTex, colTex, smp);
            float3 w = spectrum(lam);
            acc += mix(back, l.color, l.alpha) * w;
            wsum += w;
        }
        float3 trans = acc / wsum;
        float tl = dot(trans, float3(0.2126, 0.7152, 0.0722));
        trans = clamp(tl + (trans - tl) * (1.0 + U.vivid * U.optics), 0.0, 1.0);
        float hazeLum = dot(trans, float3(0.2126, 0.7152, 0.0722));
        float hazeGate = mix(1.0 - smoothstep(0.25, 0.75, hazeLum), smoothstep(0.25, 0.75, hazeLum), U.lightGlass);
        trans = mix(trans, liftG, U.frost * 0.45 * hazeGate);

        float glassAmt = pow(1.0 - U.dissolve, 1.5);
        float lit = U.spec * glassAmt;
        float3 rimCol = mix(float3(0.80, 0.87, 0.97), float3(1.0), U.lightGlass);

        float sc = U.plateScale;
        float tLum = dot(trans, float3(0.2126, 0.7152, 0.0722));
        float lightOnly = smoothstep(0.35, 0.85, tLum);
        float hw = smoothstep(-0.85, 0.5, dot(nOut, rot(float2(0.5, 0.866), U.lightAng)));
        float tileBand = band(s, 0.016 * sc, 0.075 * sc, 0.022 * sc);
        float dropBand = (1.0 - smoothstep(0.06 * sc, 0.13 * sc, s)) * smoothstep(0.0, 0.004 * sc, s);
        float glow = mix(0.32 * tileBand, 0.75 * dropBand, U.drop) * lightOnly;
        float edgeLine = gauss(s, 0.005 * sc, 0.0045 * sc);
        float lip = gauss(s, 0.15 * sc, 0.007 * sc) * U.doubleBevel * (1.0 - U.drop);
        float3 lightGlass = mix(trans, float3(1.0), glow * glassAmt);
        lightGlass += (0.075 * hw * edgeLine + 0.06 * (0.4 + 0.6 * hw) * lip) * lit;
        lightGlass *= 1.0 - 0.05 * (1.0 - hw) * edgeLine * glassAmt * (1.0 - U.drop);
        lightGlass = mix(lightGlass, float3(1.0), 0.55 * U.drop * glassAmt * edgeLine);

        float3 Nl = normalize(float3(-grad, 1.0));
        float edge = 1.0 - Nl.z;
        float2 ldir = rot(normalize(float2(-0.62, 0.78)), U.lightAng);
        float side = dot(nOut, ldir);
        float fres = pow(edge, 1.5);
        float3 rim = rimCol * fres * (0.35 + 0.65 * max(side, -side * 0.8)) * U.rim * 0.65;
        float3 Hv = normalize(normalize(float3(-0.45, 0.6, 0.66)) + float3(0.0, 0.0, 1.0));
        float spc = pow(max(dot(Nl, Hv), 0.0), 140.0) * 0.8 * smoothstep(0.0, 0.25, y1);
        float3 darkGlass = trans * (1.0 - 0.25 * fres) + (rim + float3(spc)) * lit;
        darkGlass = mix(darkGlass, rimCol, U.drop * 0.4 * U.spec * (1.0 - smoothstep(0.0, 0.1 * U.plateScale, s)));
        float3 glass = mix(darkGlass, lightGlass, U.lightGlass);

        float sweepD = dot(p / U.plateScale, normalize(float2(0.8, 0.6))) - U.sweep;
        float sheen = U.sheen * glassAmt * exp(-sweepD * sweepD / 0.03) * (0.55 + 0.45 * (1.0 - x));
        glass = mix(glass, float3(1.0), sheen * mix(0.22, 0.42, U.lightGlass));

        float cov = clamp(0.5 - sd / soft, 0.0, 1.0);
        col = mix(bg, glass, cov);
    }

    float3 outc = mix(plain, col, U.plateAlpha);
    outc += (hashNoise(in.position.xy) - 0.5) / 255.0;
    return float4(outc, 1.0);
}
