import * as THREE from "three";

/**
 * Libera tutto ciò che una scena tiene sulla GPU.
 *
 * `renderer.dispose()` da solo lascia geometrie, materiali, texture e mappe
 * d'ombra allocati finché il contesto WebGL resta vivo; e i browser ne
 * tengono attivi una quindicina, oltre i quali chiudono i più vecchi.
 */
export function disposeScene(root: THREE.Object3D) {
  const materials = new Set<THREE.Material>();
  root.traverse((o) => {
    const mesh = o as THREE.Mesh;
    if (mesh.geometry) mesh.geometry.dispose();
    const m = mesh.material;
    if (Array.isArray(m)) m.forEach((x) => materials.add(x));
    else if (m) materials.add(m);
    const light = o as THREE.DirectionalLight;
    if (light.isLight && light.shadow) light.shadow.dispose();
  });
  for (const m of materials) {
    for (const value of Object.values(m)) {
      if (value instanceof THREE.Texture) value.dispose();
    }
    m.dispose();
  }
}

/** Chiude il renderer e restituisce subito il contesto WebGL al browser. */
export function releaseRenderer(renderer: THREE.WebGLRenderer) {
  renderer.dispose();
  renderer.forceContextLoss();
}
