#include <metal_stdlib>
using namespace metal;

// Shader del visualizzatore anatomico.
//
// Pipeline: scena in HDR (rgba16Float, MSAA) con profondità risolta → occlusione
// ambientale in spazio schermo a mezza risoluzione → sfocatura bilaterale →
// composizione con tone mapping sul drawable.
//
// Un solo buffer di vertici per l'intero dataset: l'indice di struttura viaggia
// nel vertice e indicizza il buffer delle proprietà (colore, opacità, materiale,
// selezione, spostamento per la vista esplosa). Visibilità, trasparenza e
// isolamento si aggiornano senza ricostruire la geometria.

constant uint kMaxClipPlanes = 3;
// Segmenti rigidi dello scheletro (Segment.count in AnatomyCore).
constant uint kSegmentCount = 36;

struct Uniforms {
    float4x4 viewProjection;
    float4x4 view;
    float4x4 projection;
    float4x4 inverseProjection;
    float4 cameraPosition;       // xyz
    float4 bodyCenter;           // xyz
    float4 clipPlanes[kMaxClipPlanes];
    float4 keyLightDirection;    // xyz direzione, w intensità
    float4 fillLightDirection;
    float4 rimLightDirection;
    float4 params;               // x = explode, y = ghostAlpha, z = selectionTint, w = rimStrength
    float4 screen;               // x,y = dimensione, z,w = 1/dimensione
    float4 depthParams;          // x = near, y = far, z = aoRadius (mm), w = aoIntensity
    float4 ambientSky;           // ambiente dall'alto, w = intensità del bordo
    float4 ambientGround;        // ambiente dal basso
    float4x4 lightViewProjection; // proiezione dalla luce principale
    float4 shadowParams;         // x = mm/texel, y = scarto, z = intensità ombre, w = fibre
    float4 muscleColor;
    float4 tendonColor;
    float4 muscleMaterial;
    float4 tendonMaterial;
    uint clipCount;
    uint flags;
    float exposure;
    float time;
    float4 focusCenter;          // xyz centro della struttura isolata, w = 1 se il contesto sfuma
    float4 focusExtent;          // xyz semi-lati del suo ingombro
    float4 contextParams;        // x = distanza a piena opacità, y = distanza a zero, z = sezione curata
    float4x4 segments[kSegmentCount]; // posa: matrice di ogni segmento dello scheletro
};

struct StructProps {
    float4 colorAlpha;           // rgb colore, a opacità (0 = non disegnata)
    float4 explodeFlags;         // xyz direzione di esplosione (mm), w bitfield
    float4 material;             // x rugosità, y intensità speculare, z sheen, w traslucenza
    float4 fiberAxis;            // xyz asse delle fibre, w quanto marcarle
    float4 junction0;            // piani di giunzione: xyz normale verso il tendine, w distanza
    float4 junction1;
    float4 poseA;                // xyz origine a riposo, w indice del segmento d'origine
    float4 poseB;                // xyz inserzione a riposo, w indice del segmento d'inserzione
    float4 poseC;                // x,y tratto di passaggio lungo la corda, z rigonfiamento, w = 1 se in posa
    float4 poseD;                // avvolgente: xyz centro dell'articolazione, w angolo corrente (rad)
    float4 poseE;                // avvolgente: xyz asse, w modo (0 corda, 1 avvolgente, 2 avvolgente dall'inserzione)
};

// Devono coincidere con RenderTypes.swift: gli shader si compilano all'avvio e
// una differenza darebbe solo immagini sbagliate.
static_assert(sizeof(StructProps) == 176, "StructProps diverso da StructureProps");
static_assert(sizeof(Uniforms) == 672 + 64 * 36, "Uniforms diverso da RenderUniforms");

/// Rotazione di `v` attorno a un asse unitario (formula di Rodrigues).
static inline float3 rotateAbout(float3 v, float3 axis, float angle) {
    float s = sin(angle), c = cos(angle);
    return v * c + cross(axis, v) * s + axis * dot(axis, v) * (1.0 - c);
}

/// Porta un vertice dalla posizione a riposo alla posa del movimento.
///
/// Un osso segue rigidamente il proprio segmento. Un muscolo sta fra due
/// segmenti: il vertice si scompone in un punto sulla corda origine→inserzione
/// e in uno scarto radiale. Il punto sulla corda passa da un segmento all'altro
/// (la corda si tende in linea retta, come un muscolo che lavora), lo scarto
/// ruota senza accorciarsi e si allarga dove il muscolo si accorcia: il volume
/// resta plausibile e le estremità restano attaccate alle ossa.
static inline float3 posedPosition(float3 position, float vertexWeight, thread float3 &normal, thread float3 &axis,
                                   StructProps p, constant Uniforms &u)
{
    if (p.poseC.w < 0.5) { return position; }
    uint a = min(uint(p.poseA.w), kSegmentCount - 1u), b = min(uint(p.poseB.w), kSegmentCount - 1u);
    float4x4 ma = u.segments[a];
    if (a == b) {
        normal = (ma * float4(normal, 0.0)).xyz;
        axis = (ma * float4(axis, 0.0)).xyz;
        return (ma * float4(position, 1.0)).xyz;
    }
    float4x4 mb = u.segments[b];
    float3 origin = p.poseA.xyz, insertion = p.poseB.xyz;
    float3 d = insertion - origin;
    float l0sq = max(dot(d, d), 1e-6);
    float t = dot(position - origin, d) / l0sq;
    // Un foglio muscolare porta il peso su ogni vertice (dalla vicinanza alle
    // ossa); gli altri lo ricavano dalla posizione lungo la corda.
    float w = p.poseC.w > 1.5 ? saturate(vertexWeight) : smoothstep(p.poseC.x, p.poseC.y, t);
    float tb = saturate(t);
    if (p.poseE.w > 0.5) {
        // Avvolgente: il muscolo gira attorno all'asse dell'articolazione
        // restando alla stessa distanza, come il tricipite sull'olecrano o
        // il grande gluteo dietro l'anca. Ogni vertice ruota di una frazione
        // dell'angolo, da zero all'origine all'angolo intero all'inserzione.
        float angle = p.poseD.w * (p.poseE.w > 1.5 ? 1.0 - w : w);
        // Il ventre si ingrossa o si assottiglia attorno alla corda prima di
        // piegarsi (poseC.z: variazione calcolata dalla lunghezza del percorso).
        float3 c0 = origin + d * t;
        float3 fat = c0 + (position - c0) * (1.0 + p.poseC.z * 4.0 * tb * (1.0 - tb));
        float3 q = p.poseD.xyz + rotateAbout(fat - p.poseD.xyz, p.poseE.xyz, angle);
        normal = (ma * float4(rotateAbout(normal, p.poseE.xyz, angle), 0.0)).xyz;
        axis = (ma * float4(rotateAbout(axis, p.poseE.xyz, angle), 0.0)).xyz;
        return (ma * float4(q, 1.0)).xyz;
    }
    float3 c = origin + d * t;
    float3 radial = position - c;
    float3 c2 = mix((ma * float4(c, 1.0)).xyz, (mb * float4(c, 1.0)).xyz, w);
    float3 r2 = mix((ma * float4(radial, 0.0)).xyz, (mb * float4(radial, 0.0)).xyz, w);
    float rl = length(radial), r2l = length(r2);
    if (r2l > 1e-5) { r2 *= rl / r2l; }
    float3 o2 = (ma * float4(origin, 1.0)).xyz, i2 = (mb * float4(insertion, 1.0)).xyz;
    float k = clamp(sqrt(sqrt(l0sq) / max(distance(o2, i2), 1e-3)), 0.8, 1.4);
    normal = mix((ma * float4(normal, 0.0)).xyz, (mb * float4(normal, 0.0)).xyz, w);
    axis = mix((ma * float4(axis, 0.0)).xyz, (mb * float4(axis, 0.0)).xyz, w);
    return c2 + r2 * (1.0 + (k - 1.0) * p.poseC.z * 4.0 * tb * (1.0 - tb));
}

constant float kShadowMapSize = 2048.0;

struct VertexIn {
    float3 position  [[attribute(0)]];
    float3 normal    [[attribute(1)]];
    uint structureID [[attribute(2)]];
    float weight     [[attribute(3)]];   // peso di posa per vertice (fogli muscolari)
};

struct VertexOut {
    float4 clipPosition [[position]];
    float3 worldPosition;
    float3 normal;
    float4 color;
    float4 material;
    uint structureID;
    uint flags [[flat]];
    float3 fiber [[flat]];
    float fiberAmount [[flat]];
    float3 restPosition;         // prima di posa ed esplosione: la grana vi resta ancorata
    float3 restNormal;
    float3 worldFiber;           // asse delle fibre dopo la posa
    float junction;              // distanza firmata dalla giunzione, positiva nel tendine
};

vertex VertexOut anatomy_vertex(VertexIn in [[stage_in]],
                                constant Uniforms &u [[buffer(1)]],
                                const device StructProps *props [[buffer(2)]])
{
    StructProps p = props[in.structureID];
    float3 normal = in.normal, axis = p.fiberAxis.xyz;
    float3 world = posedPosition(in.position, in.weight, normal, axis, p, u) + p.explodeFlags.xyz * u.params.x;
    VertexOut out;
    out.clipPosition = u.viewProjection * float4(world, 1.0);
    out.worldPosition = world;
    out.normal = normal;
    out.restPosition = in.position;
    out.restNormal = in.normal;
    out.worldFiber = axis;
    out.color = p.colorAlpha;
    out.material = p.material;
    out.structureID = in.structureID;
    out.flags = uint(p.explodeFlags.w) | (p.poseC.w > 0.5 ? 32u : 0u);
    out.fiber = p.fiberAxis.xyz;
    out.fiberAmount = p.fiberAxis.w;
    // Nelle coordinate del dataset, prima dell'esplosione: i piani sono lì.
    float j = -1e5;
    if (dot(p.junction0.xyz, p.junction0.xyz) > 0.5) { j = max(j, dot(in.position, p.junction0.xyz) - p.junction0.w); }
    if (dot(p.junction1.xyz, p.junction1.xyz) > 0.5) { j = max(j, dot(in.position, p.junction1.xyz) - p.junction1.w); }
    out.junction = j;
    return out;
}

/// Passo della mappa d'ombra: sola posizione, vista dalla luce.
struct ShadowOut { float4 clipPosition [[position]]; };

vertex ShadowOut shadow_vertex(VertexIn in [[stage_in]],
                               constant Uniforms &u [[buffer(1)]],
                               const device StructProps *props [[buffer(2)]])
{
    StructProps p = props[in.structureID];
    float3 normal = in.normal, axis = p.fiberAxis.xyz;
    float3 world = posedPosition(in.position, in.weight, normal, axis, p, u) + p.explodeFlags.xyz * u.params.x;
    ShadowOut out;
    out.clipPosition = u.lightViewProjection * float4(world, 1.0);
    return out;
}

// --- Ombre portate -------------------------------------------------------------

/// Quanta luce principale arriva al punto: 1 in piena luce, 0 in ombra.
/// Nove campioni con confronto filtrato dall'hardware: un bordo morbido
/// largo due o tre texel, come l'ombra di una lampada da tavolo.
static inline float shadowFactor(float3 worldPosition, float3 normal, constant Uniforms &u,
                                 depth2d<float> shadowMap)
{
    if (u.shadowParams.z <= 0.0) { return 1.0; }
    constexpr sampler shadowSampler(coord::normalized, filter::linear, address::clamp_to_edge,
                                    compare_func::less_equal);
    float3 n = normalize(normal);
    float3 toLight = normalize(u.keyLightDirection.xyz);
    float ndl = dot(n, toLight);
    if (ndl < 0.0) { n = -n; ndl = -ndl; }
    // Spostamento lungo la normale, più ampio sulle superfici radenti: evita
    // che una superficie faccia ombra a sé stessa a strisce.
    float3 offset = worldPosition + n * (u.shadowParams.x * (1.6 + 2.5 * (1.0 - ndl)));
    float4 lp = u.lightViewProjection * float4(offset, 1.0);
    float3 ndc = lp.xyz / max(lp.w, 1e-6);
    float2 uv = float2(ndc.x * 0.5 + 0.5, 1.0 - (ndc.y * 0.5 + 0.5));
    if (any(uv < 0.0) || any(uv > 1.0) || ndc.z > 1.0) { return 1.0; }
    float reference = ndc.z - u.shadowParams.y;
    float texel = 1.0 / kShadowMapSize;
    float lit = 0.0;
    for (int dy = -1; dy <= 1; ++dy) {
        for (int dx = -1; dx <= 1; ++dx) {
            lit += shadowMap.sample_compare(shadowSampler, uv + float2(dx, dy) * texel * 1.3, reference);
        }
    }
    return mix(1.0, lit / 9.0, u.shadowParams.z);
}

// --- Grana delle fibre -----------------------------------------------------------

static inline float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static inline float valueNoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i), b = hash21(i + float2(1, 0));
    float c = hash21(i + float2(0, 1)), d = hash21(i + float2(1, 1));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

static inline float hash31(float3 p) {
    p = fract(p * float3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.x + p.y) * p.z);
}

static inline float valueNoise3(float3 p) {
    float3 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash31(i), n100 = hash31(i + float3(1, 0, 0));
    float n010 = hash31(i + float3(0, 1, 0)), n110 = hash31(i + float3(1, 1, 0));
    float n001 = hash31(i + float3(0, 0, 1)), n101 = hash31(i + float3(1, 0, 1));
    float n011 = hash31(i + float3(0, 1, 1)), n111 = hash31(i + float3(1, 1, 1));
    return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
               mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

/// Superficie di un organo: chiazze del parenchima, rete vascolare della
/// sierosa e riflessi bagnati rotti da un rumore fine. Tutto in coordinate
/// del corpo, così resta fermo ruotando. Ogni scala svanisce dove lo schermo
/// non la risolve.
static inline void organGrain(float3 q, float speckle, float vessels, thread float3 &normal,
                              thread float3 &albedo, thread float4 &material)
{
    if (speckle <= 0.001 && vessels <= 0.001) { return; }
    float pixel = (fwidth(q.x) + fwidth(q.y) + fwidth(q.z)) * 0.577;
    float fine = saturate(1.0 - pixel / 0.7);
    float mid = saturate(1.0 - pixel / 2.5);
    float coarse = saturate(1.0 - pixel / 7.0);
    // Chiazze: tre scale, dal grano del parenchima alle macchie larghe.
    float m1 = valueNoise3(q * 1.3);
    float m2 = valueNoise3(q * 0.3 + 7.0);
    float m3 = valueNoise3(q * 3.4 + 3.0);
    float mottle = ((m1 - 0.5) * 0.45 * fine + (m2 - 0.5) * 0.30 * coarse + (m3 - 0.5) * 0.45 * fine) * speckle;
    albedo *= 1.0 + mottle * 0.55;
    // Vasi: creste sottili di un rumore, rade e ramificate su due scale.
    float r1 = 1.0 - abs(2.0 * valueNoise3(q * 0.075 + 11.0) - 1.0);
    float r2 = 1.0 - abs(2.0 * valueNoise3(q * 0.19 + 23.0) - 1.0);
    float v = smoothstep(0.935, 0.995, r1) * 0.8 * coarse + smoothstep(0.95, 0.997, r2) * 0.5 * mid;
    v = saturate(v) * vessels;
    albedo = mix(albedo, albedo * float3(0.60, 0.36, 0.40), v * 0.5);
    // Rilievo leggero dalle chiazze fini e dai vasi.
    const float e = 0.35;
    float gx = valueNoise3((q + float3(e, 0, 0)) * 1.3) - m1;
    float gy = valueNoise3((q + float3(0, e, 0)) * 1.3) - m1;
    float gz = valueNoise3((q + float3(0, 0, e)) * 1.3) - m1;
    float3 g = float3(gx, gy, gz) / e;
    float3 n = normalize(normal);
    g -= n * dot(n, g);
    normal = normalize(n - g * (0.30 * fine * speckle));
    // Riflessi bagnati irregolari.
    material.x = clamp(material.x + (m3 - 0.5) * 0.16 * fine * speckle + v * 0.06, 0.08, 0.9);
}

/// Striature di un campo di rumore stirato lungo `x`: valore e pendenza di
/// traverso, su tre scale (fibre ~1 mm, fibrille, fasci ~4 mm). Ogni scala
/// svanisce dove lo schermo non la risolve più. Niente onde periodiche: su un
/// modello le fibre sono parallele, di larghezza e luminosità irregolari.
static inline float2 fiberStreaks(float uc, float wc, float vc, float pixel, float amount, float seed)
{
    float f1 = saturate(1.0 - pixel / 0.9) * amount;
    float f2 = saturate(1.0 - pixel / 0.45) * amount;
    float f3 = saturate(1.0 - pixel / 3.5) * amount;
    float2 c1 = float2(uc * 1.1 + seed, wc * 0.05 + vc * 0.02);
    float2 c2 = float2(uc * 2.6 + 11.0 + seed, wc * 0.09);
    float2 c3 = float2(uc * 0.27 + 3.0 + seed, wc * 0.025);
    const float eps = 0.3;
    float s0 = (valueNoise(c1) - 0.5) * f1 + (valueNoise(c2) - 0.5) * 0.5 * f2 + (valueNoise(c3) - 0.5) * 0.9 * f3;
    float s1 = (valueNoise(c1 + float2(1.1 * eps, 0)) - 0.5) * f1
             + (valueNoise(c2 + float2(2.6 * eps, 0)) - 0.5) * 0.5 * f2
             + (valueNoise(c3 + float2(0.27 * eps, 0)) - 0.5) * 0.9 * f3;
    return float2(s0, (s1 - s0) / eps);
}

/// Fibre muscolari come rilievo e sfumatura di colore, parallele all'asse
/// lungo della struttura. Le coordinate sono due piani fissi contenenti
/// l'asse, mescolati secondo l'orientamento della superficie: un piano solo
/// disegnava anelli concentrici dove la superficie gli era tangente, e una
/// trasversa ricavata dalla normale interpolata produceva spighe sui
/// triangoli. Dove la superficie guarda lungo l'asse non c'è direzione e la
/// grana svanisce.
static inline void fiberGrain(float3 worldPosition, float3 axis, float amount, constant Uniforms &u,
                              thread float3 &normal, thread float3 &albedo)
{
    if (amount <= 0.001 || u.shadowParams.w < 0.5) { return; }
    float3 a = normalize(axis);
    float3 n = normalize(normal);
    float along = length(a - n * dot(n, a));
    amount *= smoothstep(0.2, 0.5, along);
    if (amount <= 0.001) { return; }
    float3 helper = abs(a.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0);
    float3 t1 = normalize(cross(a, helper));
    float3 t2 = cross(a, t1);
    float wc = dot(worldPosition, a);
    float u1 = dot(worldPosition, t1), u2 = dot(worldPosition, t2);
    float w1 = pow(1.0 - abs(dot(n, t1)), 2.0), w2 = pow(1.0 - abs(dot(n, t2)), 2.0);
    float ws = max(w1 + w2, 1e-4);
    w1 /= ws; w2 /= ws;
    float2 r1 = fiberStreaks(u1, wc, u2, fwidth(u1), amount, 0.0);
    float2 r2 = fiberStreaks(u2, wc, u1, fwidth(u2), amount, 37.0);
    float3 g1 = t1 - n * dot(n, t1);
    float3 g2 = t2 - n * dot(n, t2);
    normal = normalize(n - (g1 * r1.y * w1 + g2 * r2.y * w2) * 0.38);
    albedo *= 1.0 + (r1.x * w1 + r2.x * w2) * 0.26;
}

static inline bool clippedOut(float3 worldPosition, constant Uniforms &u) {
    for (uint i = 0; i < u.clipCount && i < kMaxClipPlanes; ++i) {
        float4 pl = u.clipPlanes[i];
        if (dot(pl.xyz, worldPosition) + pl.w < 0.0) { return true; }
    }
    return false;
}

// Illuminazione a tre luci con termine emisferico. I parametri di materiale
// distinguono le superfici: l'osso è liscio e luminoso, il muscolo ha una
// lucentezza larga che ne segue le fibre, i vasi sono lucidi, i nervi opachi.
static inline float3 shade(float3 base, float3 normal, float3 worldPosition,
                           float4 material, constant Uniforms &u, bool selected, float shadow)
{
    float3 viewDir = normalize(u.cameraPosition.xyz - worldPosition);
    float3 n = normalize(normal);
    // Le mesh anatomiche hanno superfici aperte: si illumina la faccia vista.
    float facing = dot(n, viewDir);
    if (facing < 0.0) { n = -n; facing = -facing; }

    float roughness = clamp(material.x, 0.04, 1.0);
    float specularIntensity = material.y;
    float sheen = material.z;
    float translucency = material.w;

    float3 keyDir = normalize(u.keyLightDirection.xyz);
    float3 fillDir = normalize(u.fillLightDirection.xyz);
    float3 rimDir = normalize(u.rimLightDirection.xyz);

    float ndotKey = max(dot(n, keyDir), 0.0);
    float ndotFill = max(dot(n, fillDir), 0.0);
    float ndotRim = max(dot(n, rimDir), 0.0);

    // Diffusione sotto la superficie: wrap lighting, i tessuti non si spengono
    // di colpo sul terminatore.
    float wrap = translucency * 0.5;
    // In ombra resta la luce avvolgente dei tessuti, non quella diretta.
    float key = (ndotKey + wrap) / (1.0 + wrap) * u.keyLightDirection.w * mix(0.12, 1.0, shadow);
    float fill = ndotFill * u.fillLightDirection.w * mix(0.6, 1.0, shadow);
    float rimLight = ndotRim * u.rimLightDirection.w;

    // L'ambiente segue lo sfondo: su fondo chiaro il modello riceve più luce
    // diffusa e non appare cupo, su fondo scuro resta contrastato.
    float hemi = 0.5 + 0.5 * n.y;
    float3 ambient = mix(u.ambientGround.rgb, u.ambientSky.rgb, hemi);

    // Speculare GGX semplificato.
    float3 h = normalize(keyDir + viewDir);
    float ndoth = max(dot(n, h), 0.0);
    float a = roughness * roughness;
    float a2 = a * a;
    float denom = ndoth * ndoth * (a2 - 1.0) + 1.0;
    float distribution = a2 / max(3.14159265 * denom * denom, 1e-4);
    float fresnel = 0.04 + 0.96 * pow(1.0 - saturate(dot(h, viewDir)), 5.0);
    float specular = distribution * fresnel * specularIntensity * ndotKey * shadow;

    // Sheen: riflesso largo ai bordi, dà corpo alle superfici fibrose.
    float sheenTerm = pow(1.0 - saturate(facing), 2.5) * sheen;

    float rim = pow(1.0 - saturate(facing), 3.0) * u.ambientSky.w;

    float3 color = base * (ambient + key + fill * 0.8 + rimLight * 0.35)
                 + specular
                 + base * sheenTerm
                 + base * rim;

    // Azzurro dell'interfaccia: un tono caldo sopra l'avorio di ossa e denti
    // dava un giallo sporco, che sembrava un difetto del modello e non la
    // selezione.
    if (selected) {
        float3 tint = float3(0.22, 0.56, 1.0);
        color = mix(color, color * 0.45 + tint * 0.75, u.params.z * 0.55);
        color += tint * rim * 1.6;
    }
    return color;
}

struct SceneOut {
    float4 color [[color(0)]];
    float4 normal [[color(1)]];   // normale morbida in spazio vista, w = 1 dove c'è superficie
};

fragment SceneOut anatomy_fragment(VertexOut in [[stage_in]],
                                   constant Uniforms &u [[buffer(1)]],
                                   depth2d<float> shadowMap [[texture(2)]])
{
    if (in.color.a <= 0.002) { discard_fragment(); }
    if (clippedOut(in.worldPosition, u)) { discard_fragment(); }
    uint f = in.flags;
    bool selected = (f & 1u) != 0u;
    bool isTendon = (f & 2u) != 0u;
    bool hasJunction = (f & 4u) != 0u;
    bool isOrgan = (f & 8u) != 0u;
    bool isContext = (f & 16u) != 0u;
    bool isPosed = (f & 32u) != 0u;
    float alpha = in.color.a;
    if (isContext && u.focusCenter.w > 0.5) {
        // Riferimento di contesto: pieno accanto alla struttura isolata, poi
        // si dissolve con la distanza dal suo ingombro (una scatola, non una
        // sfera: un osso lungo non deve perdere le estremità dei vicini).
        // In coordinate a riposo, come l'ingombro: con la vista esplosa i
        // riferimenti si spostano ma la dissolvenza resta legata all'anatomia.
        float3 q = max(abs(in.restPosition - u.focusCenter.xyz) - u.focusExtent.xyz, 0.0);
        float fade = 1.0 - smoothstep(u.contextParams.x, u.contextParams.y, length(q));
        // Di taglio una superficie trasparente si addensa: si alleggerisce
        // perché il profilo dell'osso resti un velo e non un bordo duro.
        float3 toEye = normalize(u.cameraPosition.xyz - in.worldPosition);
        float grazing = 1.0 - abs(dot(normalize(in.normal), toEye));
        alpha *= fade * fade * mix(1.0, 0.72, grazing * grazing);
        // Ciò che sta fra l'occhio e la struttura isolata la coprirebbe: si
        // alleggerisce ancora, perché la struttura resti il soggetto.
        float3 toFocus = u.focusCenter.xyz - u.cameraPosition.xyz;
        float3 forward = normalize(toFocus);
        float ahead = dot(toFocus, forward) - dot(in.worldPosition - u.cameraPosition.xyz, forward);
        float reach = max(length(u.focusExtent.xyz), 1.0);
        alpha *= mix(1.0, 0.34, smoothstep(-0.15 * reach, 0.6 * reach, ahead));
        if (alpha <= 0.004) { discard_fragment(); }
    }
    float shadow = shadowFactor(in.worldPosition, in.normal, u, shadowMap);
    float3 shadedNormal = isPosed ? normalize(in.restNormal) : in.normal;
    float3 grainPosition = isPosed ? in.restPosition : in.worldPosition;
    float3 albedo = in.color.rgb;
    float4 material = in.material;
    float fiberAmount = in.fiberAmount;
    if (hasJunction) {
        // Giunzione muscolo-tendinea: il taglio è un piano, la natura no. Per
        // qualche millimetro ai due lati colore e materiale sfumano, e le
        // fibre tendinee si addentrano nel ventre a lingue, costanti lungo
        // l'asse delle fibre e irregolari di traverso.
        float3 a = normalize(in.fiber);
        float3 helper = abs(a.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0);
        float3 t1 = normalize(cross(a, helper));
        float3 t2 = cross(a, t1);
        float u1 = dot(grainPosition, t1), u2 = dot(grainPosition, t2);
        float fingers = (valueNoise(float2(u1, u2) * 0.3) - 0.5) * 9.0
                      + (valueNoise(float2(u1, u2) * 0.9 + 5.0) - 0.5) * 4.0;
        float tendonness = smoothstep(-6.0, 6.0, in.junction + fingers);
        float3 muscleColor = isTendon ? u.muscleColor.rgb : albedo;
        float3 tendonColor = isTendon ? albedo : u.tendonColor.rgb;
        albedo = mix(muscleColor, tendonColor, tendonness);
        material = mix(isTendon ? u.muscleMaterial : material, isTendon ? material : u.tendonMaterial, tendonness);
        if (fiberAmount > 0.001) { fiberAmount = mix(1.0, 0.3, tendonness); }
    }
    if (isOrgan) {
        if (u.shadowParams.w > 0.5) { organGrain(grainPosition, in.fiberAmount, in.fiber.x, shadedNormal, albedo, material); }
    } else {
        fiberGrain(grainPosition, in.fiber, fiberAmount, u, shadedNormal, albedo);
    }
    if (isPosed) {
        // La grana è stata calcolata a riposo, dove resta ferma sul muscolo:
        // la normale che ne esce si riporta nella posa esprimendola rispetto
        // a normale e asse delle fibre, che si sono mossi con il vertice.
        float3 nr = normalize(in.restNormal), nw = normalize(in.normal);
        float3 ar = in.fiber - nr * dot(nr, in.fiber);
        float3 aw = in.worldFiber - nw * dot(nw, in.worldFiber);
        if (dot(ar, ar) > 1e-4 && dot(aw, aw) > 1e-4) {
            float3 tr = normalize(ar), tw = normalize(aw);
            float3 br = cross(nr, tr), bw = cross(nw, tw);
            shadedNormal = normalize(nw * dot(shadedNormal, nr) + tw * dot(shadedNormal, tr) + bw * dot(shadedNormal, br));
        } else {
            shadedNormal = nw;
        }
    }
    float3 viewDirection = normalize(u.cameraPosition.xyz - in.worldPosition);
    bool crossesSection = (f & 64u) != 0u;
    if (u.clipCount > 0u && u.contextParams.z > 0.5 && crossesSection && !isContext && in.color.a >= 0.999
        && dot(normalize(in.normal), viewDirection) < 0.0) {
        // Superficie di sezione: dove il piano di taglio apre una struttura
        // se ne vede l'interno. Lo si rende come una faccia tagliata — piana,
        // opaca, rivolta al piano, con un tratteggio fine — invece che come
        // il rovescio illuminato della superficie esterna.
        float3 planeNormal = normalize(u.clipPlanes[0].xyz);
        if (dot(planeNormal, viewDirection) > 0.0) { planeNormal = -planeNormal; }
        float3 h1 = normalize(cross(planeNormal, abs(planeNormal.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0)));
        float3 h2 = cross(planeNormal, h1);
        float stripe = dot(grainPosition, h1) + dot(grainPosition, h2);
        float hatch = smoothstep(0.35, 0.5, abs(fract(stripe / 3.2) - 0.5));
        albedo = mix(albedo * 0.62, albedo * 0.80, hatch);
        material = float4(0.9, 0.04, 0.0, 0.0);
        shadedNormal = -planeNormal;
    }
    float3 color = shade(albedo, shadedNormal, in.worldPosition, material, u, selected, shadow);
    SceneOut out;
    out.color = float4(color, alpha);
    float3 vn = normalize((u.view * float4(normalize(in.normal), 0.0)).xyz);
    if (vn.z < 0.0) { vn = -vn; }   // la faccia vista guarda la telecamera (+Z in spazio vista)
    out.normal = float4(vn, 1.0);
    return out;
}

// Passo di picking: identificativo della struttura in un render target R32Uint.
fragment uint anatomy_pick_fragment(VertexOut in [[stage_in]],
                                    constant Uniforms &u [[buffer(1)]])
{
    if (in.color.a <= 0.02) { discard_fragment(); }
    if (clippedOut(in.worldPosition, u)) { discard_fragment(); }
    return in.structureID + 1u;
}

// --- Asse e piano del movimento ---------------------------------------------

// Linee e disco disegnati nella scena stessa, dopo le strutture: stanno
// esattamente dove sta l'articolazione nel fotogramma, su ogni piattaforma.
struct OverlayIn {
    float3 position [[attribute(0)]];
    float4 color    [[attribute(1)]];
};

struct OverlayOut {
    float4 clipPosition [[position]];
    float4 color;
};

vertex OverlayOut overlay_vertex(OverlayIn in [[stage_in]], constant Uniforms &u [[buffer(1)]])
{
    OverlayOut out;
    out.clipPosition = u.viewProjection * float4(in.position, 1.0);
    out.color = in.color;
    return out;
}

fragment SceneOut overlay_fragment(OverlayOut in [[stage_in]])
{
    SceneOut out;
    out.color = in.color;
    out.normal = float4(0.0);
    return out;
}

// --- Sfondo -----------------------------------------------------------------

struct FullscreenOut {
    float4 position [[position]];
    float2 uv;
};

vertex FullscreenOut fullscreen_vertex(uint vid [[vertex_id]])
{
    float2 corners[4] = { float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0) };
    FullscreenOut out;
    float2 c = corners[vid];
    out.position = float4(c, 1.0, 1.0);
    out.uv = float2(c.x * 0.5 + 0.5, 0.5 - c.y * 0.5);
    return out;
}

fragment float4 background_fragment(FullscreenOut in [[stage_in]],
                                    constant float4 *colors [[buffer(0)]])
{
    float t = saturate(1.0 - in.uv.y);
    float3 top = colors[0].rgb;
    float3 bottom = colors[1].rgb;
    float3 c = mix(bottom, top, smoothstep(0.0, 1.0, t));
    float2 d = in.uv - 0.5;
    c *= 1.0 - 0.3 * dot(d, d);
    return float4(c, 1.0);
}

// --- Occlusione ambientale in spazio schermo --------------------------------

static inline float linearizeDepth(float d, float near, float far) {
    // Proiezione destrorsa con profondità in [0,1] (convenzione Metal).
    return (near * far) / max(far - d * (far - near), 1e-6);
}

static inline float3 viewPositionFromDepth(float2 uv, float depth, constant Uniforms &u) {
    float4 ndc = float4(uv.x * 2.0 - 1.0, (1.0 - uv.y) * 2.0 - 1.0, depth, 1.0);
    float4 viewPos = u.inverseProjection * ndc;
    return viewPos.xyz / max(viewPos.w, 1e-6);
}

constant float2 kAOKernel[16] = {
    float2( 0.5381,  0.1856), float2( 0.1379,  0.2486), float2( 0.3371,  0.5679),
    float2(-0.6999, -0.0451), float2( 0.0689, -0.1598), float2( 0.0560,  0.0069),
    float2(-0.0146,  0.1402), float2( 0.0100, -0.1924), float2(-0.3577, -0.5301),
    float2(-0.3169,  0.1063), float2( 0.0103, -0.5869), float2(-0.0897, -0.4940),
    float2( 0.7119, -0.0154), float2(-0.0533,  0.0596), float2( 0.0352, -0.0631),
    float2(-0.4776,  0.2847)
};

/// Occlusione orizzontale: per ogni pixel si confronta la profondità con quella
/// dei vicini, pesando l'occlusione con la distanza. Niente normali esplicite:
/// si ricostruiscono dalle derivate della profondità.
fragment float ssao_fragment(FullscreenOut in [[stage_in]],
                             constant Uniforms &u [[buffer(1)]],
                             texture2d<float> depthTexture [[texture(0)]],
                             texture2d<float> normalTexture [[texture(1)]])
{
    constexpr sampler s(filter::nearest, address::clamp_to_edge);
    float depth = depthTexture.sample(s, in.uv).r;
    if (depth >= 0.9999) { return 1.0; }            // sfondo

    float near = u.depthParams.x;
    float far = u.depthParams.y;
    float radiusWorld = u.depthParams.z;
    float3 position = viewPositionFromDepth(in.uv, depth, u);
    float linearDepth = linearizeDepth(depth, near, far);

    // Normale dalle derivate: stabile e senza buffer aggiuntivo. In spazio
    // vista la telecamera guarda lungo -Z, quindi la normale visibile ha
    // componente z positiva: senza questo controllo il verso si inverte e
    // l'occlusione risulta nulla.
    // Si preferisce la normale morbida scritta dalla scena: quella dalle
    // derivate vede ogni triangolo piatto, e sulla cute (tassellata a strisce)
    // ogni striscia prendeva un'ombra diversa. Resta come riserva dove la
    // scena non ha scritto niente.
    float4 stored = normalTexture.sample(s, in.uv);
    float3 normal;
    if (stored.w > 0.5) {
        normal = normalize(stored.xyz);
    } else {
        float3 dx = dfdx(position);
        float3 dy = dfdy(position);
        normal = normalize(cross(dx, dy));
        if (normal.z < 0.0) { normal = -normal; }
    }

    // Raggio in pixel: l'occlusione resta della stessa dimensione nel mondo.
    float2 radiusPixels = radiusWorld / max(linearDepth, 1e-3)
        * float2(u.projection[0][0], u.projection[1][1]) * 0.5 * u.screen.xy;
    radiusPixels = clamp(radiusPixels, float2(2.0), float2(96.0));

    // Rotazione pseudo-casuale per pixel: il rumore sparisce con la sfocatura.
    float angle = fract(sin(dot(in.uv * u.screen.xy, float2(12.9898, 78.233))) * 43758.5453) * 6.2831853;
    float cs = cos(angle), sn = sin(angle);

    float occlusion = 0.0;
    for (uint i = 0; i < 16; ++i) {
        float2 k = kAOKernel[i];
        float2 rotated = float2(k.x * cs - k.y * sn, k.x * sn + k.y * cs);
        float2 offsetUV = in.uv + rotated * radiusPixels * u.screen.zw;
        if (any(offsetUV < 0.0) || any(offsetUV > 1.0)) { continue; }
        float sampleDepth = depthTexture.sample(s, offsetUV).r;
        if (sampleDepth >= 0.9999) { continue; }
        float3 samplePosition = viewPositionFromDepth(offsetUV, sampleDepth, u);
        float3 delta = samplePosition - position;
        float distance = length(delta);
        if (distance < 1e-4) { continue; }
        // Piccola soglia: evita che la curvatura della superficie stessa
        // venga letta come occlusione.
        float cosine = max(dot(normal, delta / distance) - 0.06, 0.0);
        // Attenuazione: i campioni lontani contano meno, oltre il raggio nulla.
        float attenuation = saturate(1.0 - distance / radiusWorld);
        occlusion += cosine * attenuation;
    }
    occlusion = occlusion / 16.0 * 2.4 * u.depthParams.w;
    return saturate(1.0 - occlusion);
}

/// Sfocatura bilaterale separabile: toglie il rumore senza sbavare sui bordi.
fragment float ssao_blur_fragment(FullscreenOut in [[stage_in]],
                                  constant Uniforms &u [[buffer(1)]],
                                  constant float2 &direction [[buffer(2)]],
                                  texture2d<float> aoTexture [[texture(0)]],
                                  texture2d<float> depthTexture [[texture(1)]])
{
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 texel = direction * u.screen.zw * 2.0;
    float centerDepth = linearizeDepth(depthTexture.sample(s, in.uv).r, u.depthParams.x, u.depthParams.y);
    float total = 0.0;
    float weightSum = 0.0;
    for (int i = -4; i <= 4; ++i) {
        float2 uv = in.uv + texel * float(i);
        float sampleDepth = linearizeDepth(depthTexture.sample(s, uv).r, u.depthParams.x, u.depthParams.y);
        float depthWeight = exp(-abs(sampleDepth - centerDepth) * 0.08);
        float spatialWeight = exp(-float(i * i) / 8.0);
        float w = depthWeight * spatialWeight;
        total += aoTexture.sample(s, uv).r * w;
        weightSum += w;
    }
    return weightSum > 0.0 ? total / weightSum : 1.0;
}

// --- Composizione finale -----------------------------------------------------

/// Compressione delle alte luci sulla sola luminanza: i rossi dei muscoli e
/// l'avorio delle ossa mantengono saturazione e tinta, mentre i riflessi non
/// bruciano. Una curva filmica classica qui sbiancherebbe i tessuti.
static inline float3 tonemapHighlights(float3 x) {
    float luminance = dot(x, float3(0.2126, 0.7152, 0.0722));
    if (luminance < 1e-5) { return x; }
    const float white = 2.6;
    float compressed = luminance * (1.0 + luminance / (white * white)) / (1.0 + luminance);
    return x * (compressed / luminance);
}

fragment float4 composite_fragment(FullscreenOut in [[stage_in]],
                                   constant Uniforms &u [[buffer(1)]],
                                   texture2d<float> sceneTexture [[texture(0)]],
                                   texture2d<float> aoTexture [[texture(1)]])
{
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float3 color = sceneTexture.sample(s, in.uv).rgb;
    float ao = u.depthParams.w > 0.0 ? aoTexture.sample(s, in.uv).r : 1.0;

    // Vista di controllo: 1 = sola occlusione ambientale.
    if (u.flags == 1u) { return float4(float3(ao), 1.0); }

    // L'occlusione scurisce avvallamenti e contatti fra strutture: piena nelle
    // zone in ombra, attenuata sulle alte luci dove spegnerebbe i riflessi.
    float luminance = dot(color, float3(0.2126, 0.7152, 0.0722));
    float highlight = smoothstep(0.85, 1.6, luminance);
    float shadowed = mix(ao, 1.0, highlight * 0.7);
    color *= shadowed;

    color = tonemapHighlights(color * u.exposure);
    return float4(color, 1.0);
}
