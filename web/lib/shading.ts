import * as THREE from "three";

/**
 * Resa condivisa dai visualizzatori del sito, la stessa del motore nativo:
 * ombre portate dalla luce principale e grana delle fibre su muscoli e
 * tendini. La grana è generata nello shader lungo l'asse lungo di ogni
 * mesh: per un muscolo fusiforme coincide con la direzione delle fibre, per
 * un muscolo pennato o un foglio no. È un'approssimazione di resa, come la
 * vernice di un modello didattico, e non un dato anatomico.
 */

/** Componente principale dei vertici (iterazione di potenza, 300 campioni). */
export function principalAxis(geometry: THREE.BufferGeometry): THREE.Vector3 | null {
  const pos = geometry.getAttribute("position");
  if (!pos || pos.count < 12) return null;
  const step = Math.max(1, Math.floor(pos.count / 300));
  let n = 0, mx = 0, my = 0, mz = 0;
  for (let i = 0; i < pos.count; i += step) { mx += pos.getX(i); my += pos.getY(i); mz += pos.getZ(i); n++; }
  mx /= n; my /= n; mz /= n;
  let xx = 0, xy = 0, xz = 0, yy = 0, yz = 0, zz = 0;
  for (let i = 0; i < pos.count; i += step) {
    const x = pos.getX(i) - mx, y = pos.getY(i) - my, z = pos.getZ(i) - mz;
    xx += x * x; xy += x * y; xz += x * z; yy += y * y; yz += y * z; zz += z * z;
  }
  let ax = 0.3, ay = 1, az = 0.2;
  for (let k = 0; k < 24; k++) {
    const nx = xx * ax + xy * ay + xz * az;
    const ny = xy * ax + yy * ay + yz * az;
    const nz = xz * ax + yz * ay + zz * az;
    const l = Math.hypot(nx, ny, nz);
    if (l < 1e-12) return null;
    ax = nx / l; ay = ny / l; az = nz / l;
  }
  return new THREE.Vector3(ax, ay, az);
}

/** Quanto marcare le fibre, dal nome del materiale esportato dal dataset. */
export function fiberAmount(materialName: string): number {
  if (materialName.startsWith("Muscoli")) return 1;
  if (materialName.startsWith("Tendini") || materialName.startsWith("Legamenti")) return 0.3;
  return 0;
}

/**
 * Grana degli organi (chiazze del parenchima, vasi della sierosa), dal nome
 * del nodo e del materiale: gli stessi valori dell'app.
 */
export function organAmount(materialName: string, nodeName = ""): THREE.Vector2 {
  const n = nodeName.toLowerCase();
  const rules: [RegExp, number, number][] = [
    [/fegato|segmento epatovenoso|lobo caudato/, 1.0, 0.2],
    [/lobo .* polmone/, 1.0, 0.3], [/rene\b/, 0.8, 0.3], [/milza/, 0.7, 0.2],
    [/stomaco/, 0.4, 0.9], [/colon/, 0.45, 0.7], [/ileo|digiuno|duoden/, 0.45, 0.7],
    [/esofago/, 0.4, 0.5], [/trachea|bronc/, 0.3, 0.15], [/pancreas/, 0.6, 0.3], [/vescica/, 0.3, 0.8],
  ];
  for (const [re, s, v] of rules) if (re.test(n)) return new THREE.Vector2(s, v);
  if (materialName.startsWith("Cuore")) return new THREE.Vector2(0.6, 0.8);
  if (materialName.startsWith("Apparato respiratorio") || materialName.startsWith("Apparato digerente")) return new THREE.Vector2(0.5, 0.5);
  if (materialName.startsWith("Apparato urogenitale") || materialName.startsWith("Sistema endocrino")
      || materialName.startsWith("Sistema linfatico")) return new THREE.Vector2(0.45, 0.4);
  return new THREE.Vector2(0, 0);
}

const GLSL_FIBER = /* glsl */ `
uniform vec4 uFiber;
uniform vec4 uJunction0;
uniform vec4 uJunction1;
uniform float uJunctionMode;   // 0 nessuna, 1 lato muscolo, 2 lato tendine
uniform vec3 uMuscleColor;
uniform vec3 uTendonColor;
uniform vec2 uOrgan;           // x chiazze, y vasi
varying vec3 vFiberWorld;
varying float vJunction;
float a3dHash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float a3dNoise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
  float a = a3dHash(i), b = a3dHash(i + vec2(1.0, 0.0)), c = a3dHash(i + vec2(0.0, 1.0)), d = a3dHash(i + vec2(1.0, 1.0));
  return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
float a3dHash3(vec3 p) { p = fract(p * vec3(0.1031, 0.1030, 0.0973)); p += dot(p, p.yxz + 33.33); return fract((p.x + p.y) * p.z); }
float a3dNoise3(vec3 p) {
  vec3 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
  return mix(mix(mix(a3dHash3(i), a3dHash3(i + vec3(1,0,0)), f.x), mix(a3dHash3(i + vec3(0,1,0)), a3dHash3(i + vec3(1,1,0)), f.x), f.y),
             mix(mix(a3dHash3(i + vec3(0,0,1)), a3dHash3(i + vec3(1,0,1)), f.x), mix(a3dHash3(i + vec3(0,1,1)), a3dHash3(i + vec3(1,1,1)), f.x), f.y), f.z);
}
// Giunzione muscolo-tendinea: il taglio è un piano, la natura no. Colore
// sfumato per qualche millimetro, con le fibre tendinee che si addentrano
// nel ventre a lingue costanti lungo l'asse e irregolari di traverso.
float a3dJunction(vec3 pmm, inout vec3 albedo) {
  if (uJunctionMode < 0.5) return uJunctionMode;
  vec3 a = normalize(uFiber.xyz);
  vec3 helper = abs(a.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
  vec3 t1 = normalize(cross(a, helper));
  vec3 t2 = cross(a, t1);
  float u1 = dot(pmm, t1), u2 = dot(pmm, t2);
  float fingers = (a3dNoise(vec2(u1, u2) * 0.3) - 0.5) * 9.0 + (a3dNoise(vec2(u1, u2) * 0.9 + 5.0) - 0.5) * 4.0;
  float tendonness = smoothstep(-6.0, 6.0, vJunction + fingers);
  vec3 mc = uJunctionMode > 1.5 ? uMuscleColor : albedo;
  vec3 tc = uJunctionMode > 1.5 ? albedo : uTendonColor;
  albedo = mix(mc, tc, tendonness);
  return tendonness;
}
// Striature di un rumore stirato lungo l'asse (fibre ~1 mm, fibrille,
// fasci ~4 mm); due piani fissi contenenti l'asse, mescolati secondo
// l'orientamento della superficie, come nel motore nativo.
vec2 a3dStreaks(float uc, float wc, float vc, float pixel, float amount, float seed) {
  float f1 = clamp(1.0 - pixel / 0.9, 0.0, 1.0) * amount;
  float f2 = clamp(1.0 - pixel / 0.45, 0.0, 1.0) * amount;
  float f3 = clamp(1.0 - pixel / 3.5, 0.0, 1.0) * amount;
  vec2 c1 = vec2(uc * 1.1 + seed, wc * 0.05 + vc * 0.02);
  vec2 c2 = vec2(uc * 2.6 + 11.0 + seed, wc * 0.09);
  vec2 c3 = vec2(uc * 0.27 + 3.0 + seed, wc * 0.025);
  float eps = 0.3;
  float s0 = (a3dNoise(c1) - 0.5) * f1 + (a3dNoise(c2) - 0.5) * 0.5 * f2 + (a3dNoise(c3) - 0.5) * 0.9 * f3;
  float s1 = (a3dNoise(c1 + vec2(1.1 * eps, 0.0)) - 0.5) * f1
           + (a3dNoise(c2 + vec2(2.6 * eps, 0.0)) - 0.5) * 0.5 * f2
           + (a3dNoise(c3 + vec2(0.27 * eps, 0.0)) - 0.5) * 0.9 * f3;
  return vec2(s0, (s1 - s0) / eps);
}
// Posizione in millimetri, normale in spazio vista (come la lascia three).
void a3dFiber(vec3 pmm, float amount, inout vec3 n, inout vec3 albedo) {
  if (amount <= 0.001) return;
  vec3 a = normalize(uFiber.xyz);
  vec3 nn = normalize(n);
  vec3 nw = normalize(transpose(mat3(viewMatrix)) * nn);        // normale in spazio mondo
  float along = length(a - nw * dot(nw, a));
  amount *= smoothstep(0.2, 0.5, along);
  if (amount <= 0.001) return;
  vec3 helper = abs(a.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
  vec3 t1 = normalize(cross(a, helper));
  vec3 t2 = cross(a, t1);
  float wc = dot(pmm, a);
  float u1 = dot(pmm, t1), u2 = dot(pmm, t2);
  float w1 = pow(1.0 - abs(dot(nw, t1)), 2.0), w2 = pow(1.0 - abs(dot(nw, t2)), 2.0);
  float ws = max(w1 + w2, 1e-4);
  w1 /= ws; w2 /= ws;
  vec2 r1 = a3dStreaks(u1, wc, u2, fwidth(u1), amount, 0.0);
  vec2 r2 = a3dStreaks(u2, wc, u1, fwidth(u2), amount, 37.0);
  vec3 g1 = t1 - nw * dot(nw, t1);
  vec3 g2 = t2 - nw * dot(nw, t2);
  vec3 gw = (g1 * r1.y * w1 + g2 * r2.y * w2) * 0.38;
  n = normalize(nn - mat3(viewMatrix) * gw);
  albedo *= 1.0 + (r1.x * w1 + r2.x * w2) * 0.26;
}
// Organo: chiazze del parenchima, rete vascolare, riflessi bagnati rotti.
void a3dOrgan(vec3 q, inout vec3 n, inout vec3 albedo, inout float rough) {
  float speckle = uOrgan.x, vessels = uOrgan.y;
  if (speckle <= 0.001 && vessels <= 0.001) return;
  float pixel = (fwidth(q.x) + fwidth(q.y) + fwidth(q.z)) * 0.577;
  float fine = clamp(1.0 - pixel / 0.7, 0.0, 1.0);
  float mid = clamp(1.0 - pixel / 2.5, 0.0, 1.0);
  float coarse = clamp(1.0 - pixel / 7.0, 0.0, 1.0);
  float m1 = a3dNoise3(q * 1.3), m2 = a3dNoise3(q * 0.3 + 7.0), m3 = a3dNoise3(q * 3.4 + 3.0);
  float mottle = ((m1 - 0.5) * 0.45 * fine + (m2 - 0.5) * 0.30 * coarse + (m3 - 0.5) * 0.45 * fine) * speckle;
  albedo *= 1.0 + mottle * 0.55;
  float r1 = 1.0 - abs(2.0 * a3dNoise3(q * 0.075 + 11.0) - 1.0);
  float r2 = 1.0 - abs(2.0 * a3dNoise3(q * 0.19 + 23.0) - 1.0);
  float v = clamp(smoothstep(0.935, 0.995, r1) * 0.8 * coarse + smoothstep(0.95, 0.997, r2) * 0.5 * mid, 0.0, 1.0) * vessels;
  albedo = mix(albedo, albedo * vec3(0.60, 0.36, 0.40), v * 0.5);
  float e = 0.35;
  vec3 g = vec3(a3dNoise3((q + vec3(e,0,0)) * 1.3) - m1, a3dNoise3((q + vec3(0,e,0)) * 1.3) - m1, a3dNoise3((q + vec3(0,0,e)) * 1.3) - m1) / e;
  vec3 nn = normalize(n);
  vec3 gv = mat3(viewMatrix) * g;
  gv -= nn * dot(nn, gv);
  n = normalize(nn - gv * (0.30 * fine * speckle));
  rough = clamp(rough + (m3 - 0.5) * 0.16 * fine * speckle + v * 0.06, 0.08, 0.9);
}
`;

/**
 * Applica a un materiale la grana delle fibre lungo `axis`. Gira anche le
 * normali verso chi guarda: le mesh del dataset ne hanno a volte di rivolte
 * all'interno, e il browser le illuminava come il rovescio di una superficie.
 * Il materiale va dedicato alla mesh (clonato), perché l'asse è un suo uniform.
 */
export type JunctionInfo = { planes: number[][]; isTendon: boolean };

/** Colori di muscolo e tendine del dataset (lineari, come nei file glTF). */
const MUSCLE = new THREE.Vector3(0.600, 0.248, 0.205);
const TENDON = new THREE.Vector3(0.902, 0.886, 0.812);

export function applyAnatomyShading(m: THREE.MeshStandardMaterial, axis: THREE.Vector3 | null, amount: number,
                                    junction?: JunctionInfo, organ = new THREE.Vector2(0, 0)) {
  const fiber = new THREE.Vector4(axis?.x ?? 0, axis?.y ?? 1, axis?.z ?? 0, axis ? amount : 0);
  const plane = (i: number) => {
    const p = junction?.planes[i];
    return p && p.length === 4 ? new THREE.Vector4(p[0], p[1], p[2], p[3]) : new THREE.Vector4(0, 0, 0, 0);
  };
  const mode = junction && junction.planes.length ? (junction.isTendon ? 2 : 1) : 0;
  m.onBeforeCompile = (shader) => {
    shader.uniforms.uFiber = { value: fiber };
    shader.uniforms.uJunction0 = { value: plane(0) };
    shader.uniforms.uJunction1 = { value: plane(1) };
    shader.uniforms.uJunctionMode = { value: mode };
    shader.uniforms.uMuscleColor = { value: MUSCLE };
    shader.uniforms.uTendonColor = { value: TENDON };
    shader.uniforms.uOrgan = { value: organ };
    shader.vertexShader = shader.vertexShader
      .replace("#include <common>",
        "#include <common>\nuniform vec4 uJunction0;\nuniform vec4 uJunction1;\n"
        + "varying vec3 vFiberWorld;\nvarying float vJunction;")
      .replace("#include <project_vertex>",
        "#include <project_vertex>\nvFiberWorld = (modelMatrix * vec4(transformed, 1.0)).xyz * 1000.0;\n"
        // Piani nelle coordinate del file (metri): la distanza torna in millimetri.
        + "  float j = -1e5;\n"
        + "  if (dot(uJunction0.xyz, uJunction0.xyz) > 0.5) j = max(j, (dot(position, uJunction0.xyz) - uJunction0.w) * 1000.0);\n"
        + "  if (dot(uJunction1.xyz, uJunction1.xyz) > 0.5) j = max(j, (dot(position, uJunction1.xyz) - uJunction1.w) * 1000.0);\n"
        + "  vJunction = j;");
    shader.fragmentShader = shader.fragmentShader
      .replace("#include <common>", "#include <common>\n" + GLSL_FIBER)
      .replace("#include <normal_fragment_begin>",
        "#include <normal_fragment_begin>\n"
        + "  if (dot(normal, normalize(vViewPosition)) < 0.0) normal = -normal;\n"
        + "  float a3dT = a3dJunction(vFiberWorld, diffuseColor.rgb);\n"
        + "  float a3dAmount = uJunctionMode > 0.5 ? mix(1.0, 0.3, a3dT) * step(0.001, uFiber.w) : uFiber.w;\n"
        + "  a3dFiber(vFiberWorld, a3dAmount, normal, diffuseColor.rgb);\n"
        // roughnessFactor è già dichiarato (roughnessmap_fragment viene prima),
        // normal nasce qui: è l'unico punto dove entrambi esistono.
        + "  a3dOrgan(vFiberWorld, normal, diffuseColor.rgb, roughnessFactor);");
  };
  // Un solo programma per tutte le mesh: cambia solo l'uniform.
  m.customProgramCacheKey = () => "anatomy-fiber";
  m.needsUpdate = true;
}

/** Materiale dedicato alla mesh, con la grana se è muscolo o tendine. */
export function shadeMesh(mesh: THREE.Mesh, base: THREE.MeshStandardMaterial): THREE.MeshStandardMaterial {
  const m = base.clone();
  const amount = fiberAmount(base.name || "");
  const organ = organAmount(base.name || "", mesh.name || mesh.parent?.name || "");
  // Asse e piani di giunzione arrivano dagli extra del file, dove ci sono:
  // l'asse esportato di un tendine è quello del suo muscolo.
  const ud = mesh.userData as { fiber?: number[]; junction?: number[][] };
  const exported = ud.fiber && ud.fiber.length === 3 ? new THREE.Vector3(ud.fiber[0], ud.fiber[1], ud.fiber[2]) : null;
  const junction: JunctionInfo | undefined = ud.junction && ud.junction.length
    ? { planes: ud.junction, isTendon: (base.name || "").startsWith("Tendini") } : undefined;
  applyAnatomyShading(m, amount > 0 ? (exported ?? principalAxis(mesh.geometry)) : null, amount, junction, organ);
  mesh.material = m;
  mesh.castShadow = true;
  mesh.receiveShadow = true;
  return m;
}

/** Ombre morbide dalla luce principale, come su un modello sotto una lampada. */
export function enableShadows(renderer: THREE.WebGLRenderer, key: THREE.DirectionalLight) {
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = THREE.PCFSoftShadowMap;
  key.castShadow = true;
  key.shadow.mapSize.set(2048, 2048);
  key.shadow.bias = -0.00025;
  // Mezzo millimetro lungo la normale: evita le strisce di auto-ombra.
  key.shadow.normalBias = 0.0006;
}

/**
 * Luce principale agganciata alla telecamera ma dall'alto e da sinistra, così
 * le ombre cadono in vista; la proiezione dell'ombra copre la sfera della
 * scena, quindi la risoluzione segue l'inquadratura.
 */
export function placeKeyLight(key: THREE.DirectionalLight, camera: THREE.Camera,
                              center: THREE.Vector3, radius: number) {
  const dir = new THREE.Vector3();
  camera.getWorldDirection(dir);
  const right = new THREE.Vector3().crossVectors(dir, camera.up).normalize();
  const up = new THREE.Vector3().crossVectors(right, dir).normalize();
  const toLight = new THREE.Vector3().addScaledVector(dir, -0.62).addScaledVector(right, 0.55)
    .addScaledVector(up, 0.78).normalize();
  key.position.copy(center).addScaledVector(toLight, radius * 2.5);
  key.target.position.copy(center);
  key.target.updateMatrixWorld();
  const sc = key.shadow.camera as THREE.OrthographicCamera;
  const half = radius * 1.05;
  if (Math.abs(sc.right - half) > half * 0.01) {
    sc.left = -half; sc.right = half; sc.top = half; sc.bottom = -half;
    sc.near = radius * 0.5; sc.far = radius * 4.5;
    sc.updateProjectionMatrix();
  }
}
