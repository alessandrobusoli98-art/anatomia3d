"use client";

import { useEffect, useRef, useState } from "react";
import * as THREE from "three";
import { disposeScene, releaseRenderer } from "@/lib/dispose";
import { renderOnDemand } from "@/lib/render-loop";
import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";
import { OrbitControls } from "three/examples/jsm/controls/OrbitControls.js";
import { t, type Lang } from "@/lib/i18n";
import type { DistrictLayer, LayerKey } from "@/lib/districts";
import { enableShadows, placeKeyLight, shadeMesh } from "@/lib/shading";

type Props = {
  layers: DistrictLayer[];
  layerNames: Record<LayerKey, string>;
  /** Strati accesi all'apertura: ossa e muscoli, come la tavola più comune. */
  initial: LayerKey[];
  lang?: Lang;
};

/**
 * Tavola di un distretto: gli strati si accendono e si spengono uno per uno,
 * si scaricano solo la prima volta che servono, e un clic su una struttura
 * ne mostra il nome. L'inquadratura è di fronte e per intero, come in un atlante.
 */
export default function DistrictViewer({ layers, layerNames, initial, lang = "it" }: Props) {
  const L = t(lang);
  const mountRef = useRef<HTMLDivElement>(null);
  const [on, setOn] = useState<Set<LayerKey>>(() => {
    const avail = new Set(layers.map((l) => l.key));
    const start = initial.filter((k) => avail.has(k));
    return new Set(start.length ? start : [layers[0]?.key].filter(Boolean) as LayerKey[]);
  });
  const [loading, setLoading] = useState(0);
  const [picked, setPicked] = useState<string | null>(null);
  const apiRef = useRef<{
    show: (k: LayerKey, visible: boolean) => void;
    reset: () => void;
    setView: (v: "anterior" | "posterior" | "left" | "right") => void;
  } | null>(null);

  useEffect(() => {
    const mount = mountRef.current;
    if (!mount) return;

    const scene = new THREE.Scene();
    const renderer = new THREE.WebGLRenderer({ antialias: true });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.setSize(mount.clientWidth, mount.clientHeight);
    renderer.toneMapping = THREE.NeutralToneMapping;
    renderer.toneMappingExposure = 1.05;
    renderer.setClearColor(0x0b0d10);
    mount.appendChild(renderer.domElement);

    const camera = new THREE.PerspectiveCamera(30, mount.clientWidth / mount.clientHeight, 0.001, 100);
    const controls = new OrbitControls(camera, renderer.domElement);
    controls.enableDamping = true;
    const loop = renderOnDemand(controls, draw);
    controls.dampingFactor = 0.08;
    controls.rotateSpeed = 0.8;
    controls.panSpeed = 0.8;
    controls.screenSpacePanning = true;

    const key = new THREE.DirectionalLight(0xffffff, 2.4);
    const fill = new THREE.DirectionalLight(0xffffff, 0.8);
    const hemi = new THREE.HemisphereLight(0x8a93a6, 0x2c2f36, 1.3);
    scene.add(key, fill, hemi, key.target, fill.target);
    enableShadows(renderer, key);

    const groups = new Map<LayerKey, THREE.Group>();
    const requested = new Set<LayerKey>();
    const loader = new GLTFLoader();
    let disposed = false;
    let framed = false;
    // Si inquadra quando sono arrivati tutti gli strati accesi all'apertura:
    // con le sole ossa la spalla di un braccio coi muscoli usciva dall'alto.
    let initialPending = 0;
    let center = new THREE.Vector3();
    let radius = 1;

    // Inquadratura di fronte su ciò che è acceso: la tavola intera, con un
    // margine stretto, perché un arto è alto e sottile e lo schermo no.
    function frame(dir = new THREE.Vector3(0, 0, 1)) {
      loop.invalidate();
      const box = new THREE.Box3();
      for (const g of groups.values()) if (g.visible) box.expandByObject(g);
      if (box.isEmpty()) return;
      const size = box.getSize(new THREE.Vector3());
      center = box.getCenter(new THREE.Vector3());
      radius = Math.max(size.length() * 0.5, 0.01);
      const tanV = Math.tan((camera.fov * Math.PI) / 360);
      const byH = size.y / 2 / tanV;
      const byW = Math.max(size.x, size.z) / 2 / (tanV * camera.aspect);
      const distance = Math.max(byH, byW) * 1.12 + Math.max(size.x, size.z) / 2;
      camera.position.copy(center).addScaledVector(dir.normalize(), distance);
      camera.near = Math.max(distance * 0.002, 0.0005);
      camera.far = distance * 10 + radius * 6;
      camera.updateProjectionMatrix();
      controls.target.copy(center);
      controls.update();
    }

    function load(k: LayerKey) {
      if (requested.has(k)) return;
      requested.add(k);
      const layer = layers.find((l) => l.key === k);
      if (!layer) return;
      const group = new THREE.Group();
      groups.set(k, group);
      scene.add(group);
      let pending = layer.urls.length;
      setLoading((n) => n + 1);
      for (const url of layer.urls) {
        loader.load(
          url,
          (gltf) => {
            if (disposed) return;
            gltf.scene.traverse((o) => {
              const mesh = o as THREE.Mesh;
              if (!mesh.isMesh) return;
              const base = mesh.material as THREE.MeshStandardMaterial;
              const m = shadeMesh(mesh, base);
              m.side = THREE.DoubleSide;
              m.metalness = 0;
              m.roughness = Math.min(m.roughness ?? 0.5, 0.62);
            });
            group.add(gltf.scene);
            loop.invalidate();
            if (--pending === 0) {
              setLoading((n) => n - 1);
              // Dopo l'apertura, accendere uno strato non sposta la vista.
              if (!framed && --initialPending <= 0) { frame(); framed = true; }
            }
          },
          undefined,
          () => {
            if (--pending === 0) {
              setLoading((n) => n - 1);
              if (!framed && --initialPending <= 0) { frame(); framed = true; }
            }
          }
        );
      }
    }

    apiRef.current = {
      show: (k, visible) => {
        if (visible) load(k);
        const g = groups.get(k);
        if (g) g.visible = visible;
        loop.invalidate();
      },
      reset: () => frame(),
      setView: (v) => {
        const dirs = { anterior: [0, 0, 1], posterior: [0, 0, -1], left: [1, 0, 0], right: [-1, 0, 0] } as const;
        frame(new THREE.Vector3(...dirs[v]));
      },
    };
    initialPending = [...on].filter((k) => layers.some((l) => l.key === k)).length;
    for (const k of on) apiRef.current.show(k, true);

    // Clic senza trascinare: nome della struttura sotto il puntatore.
    const ray = new THREE.Raycaster();
    let down = { x: 0, y: 0 };
    const onDown = (e: PointerEvent) => { down = { x: e.clientX, y: e.clientY }; };
    const onUp = (e: PointerEvent) => {
      if (Math.hypot(e.clientX - down.x, e.clientY - down.y) > 5) return;
      const r = renderer.domElement.getBoundingClientRect();
      ray.setFromCamera(new THREE.Vector2(((e.clientX - r.left) / r.width) * 2 - 1,
                                          -((e.clientY - r.top) / r.height) * 2 + 1), camera);
      const visible = [...groups.values()].filter((g) => g.visible);
      const hit = ray.intersectObjects(visible, true)[0];
      setPicked(hit ? (hit.object.name || hit.object.parent?.name || null) : null);
    };
    renderer.domElement.addEventListener("pointerdown", onDown);
    renderer.domElement.addEventListener("pointerup", onUp);

    const observer = new ResizeObserver(() => {
      camera.aspect = mount.clientWidth / mount.clientHeight;
      camera.updateProjectionMatrix();
      renderer.setSize(mount.clientWidth, mount.clientHeight);
      loop.invalidate();
    });
    observer.observe(mount);

    function draw() {
      const dir = new THREE.Vector3();
      camera.getWorldDirection(dir);
      const right = new THREE.Vector3().crossVectors(dir, camera.up).normalize();
      const up = new THREE.Vector3().crossVectors(right, dir).normalize();
      placeKeyLight(key, camera, center, radius);
      fill.position.copy(camera.position).addScaledVector(right, -radius * 1.6).addScaledVector(up, -radius * 0.4);
      fill.target.position.copy(center);
      renderer.render(scene, camera);
    }

    return () => {
      disposed = true;
      loop.stop();
      observer.disconnect();
      controls.dispose();
      renderer.domElement.removeEventListener("pointerdown", onDown);
      renderer.domElement.removeEventListener("pointerup", onUp);
      disposeScene(scene);
      releaseRenderer(renderer);
      if (renderer.domElement.parentNode === mount) mount.removeChild(renderer.domElement);
    };
    // Gli strati accesi si seguono con show(); ricreare la scena a ogni
    // interruttore scaricherebbe tutto di nuovo.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [layers]);

  function toggle(k: LayerKey) {
    setOn((prev) => {
      const next = new Set(prev);
      if (next.has(k)) next.delete(k); else next.add(k);
      apiRef.current?.show(k, next.has(k));
      return next;
    });
  }

  return (
    <div className="viewer district-viewer">
      <div ref={mountRef} className="viewer-canvas" />
      {loading > 0 && <div className="viewer-overlay">{L.loading}</div>}
      {picked && (
        <div className="district-picked" role="status">
          {picked}
          <button onClick={() => setPicked(null)} aria-label={lang === "en" ? "Close" : "Chiudi"}>×</button>
        </div>
      )}
      <div className="district-layers" role="group" aria-label={lang === "en" ? "Layers" : "Strati"}>
        {layers.map((l) => (
          <button key={l.key} className={on.has(l.key) ? "on" : ""} aria-pressed={on.has(l.key)}
                  onClick={() => toggle(l.key)}>
            {layerNames[l.key]}
          </button>
        ))}
      </div>
      <div className="viewer-controls">
        {(["anterior", "posterior", "left", "right"] as const).map((v, i) => (
          <button key={v} onClick={() => apiRef.current?.setView(v)} title={L.views[i]}>
            {["A", "P", "SX", "DX"][i]}
          </button>
        ))}
        <span className="viewer-sep" />
        <button onClick={() => apiRef.current?.reset()}>{L.reset}</button>
      </div>
    </div>
  );
}
