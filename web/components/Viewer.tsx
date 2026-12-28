"use client";

import { useEffect, useRef, useState } from "react";
import * as THREE from "three";
import { disposeScene, releaseRenderer } from "@/lib/dispose";
import { renderOnDemand } from "@/lib/render-loop";
import { t, type Lang } from "@/lib/i18n";
import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";
import { OrbitControls } from "three/examples/jsm/controls/OrbitControls.js";
import { enableShadows, placeKeyLight, shadeMesh } from "@/lib/shading";

type Props = {
  fma: string;
  /** Indirizzo del modello con l'impronta del contenuto, dal server. */
  src: string;
  /** Indirizzo dello scheletro di contesto, idem. */
  contextSrc: string;
  /** Mostra lo scheletro intorno alla struttura, per darle una collocazione. */
  context?: boolean;
  /** Colore della struttura in evidenza, dal sistema anatomico. */
  color?: [number, number, number];
  compact?: boolean;
  lang?: Lang;
};

/**
 * Visualizzatore 3D della singola struttura anatomica.
 * Carica il modello glTF esportato dall'app e lo mostra con l'illuminazione
 * e i materiali del renderer nativo: stessa geometria, stessa lettura.
 */
export default function Viewer({ fma, src, contextSrc, context = false, color, compact = false, lang = "it" }: Props) {
  const L = t(lang);
  const mountRef = useRef<HTMLDivElement>(null);
  const [status, setStatus] = useState<"loading" | "ready" | "error">("loading");
  const [showContext, setShowContext] = useState(context);
  const apiRef = useRef<{
    setContext: (on: boolean) => void;
    reset: () => void;
    setView: (v: "anterior" | "posterior" | "left" | "right" | "superior") => void;
  } | null>(null);

  useEffect(() => {
    const mount = mountRef.current;
    if (!mount) return;

    const scene = new THREE.Scene();
    const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: false });
    // Le scene qui sono minuscole — qualche migliaio di triangoli — quindi la
    // densità di pixel piena del telefono costa nulla e si vede: a 2x i bordi
    // delle ossa restavano scalettati su schermi da 3x.
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 3));
    renderer.setSize(mount.clientWidth, mount.clientHeight);
    // ACES comprime e desatura: su osso e muscolo, che vivono in una gamma
    // stretta di beige e rossi, appiattiva tutto. Neutral tocca solo le alte
    // luci e lascia stare il resto — la stessa scelta fatta nel motore nativo.
    renderer.toneMapping = THREE.NeutralToneMapping;
    renderer.toneMappingExposure = 1.05;
    mount.appendChild(renderer.domElement);

    // Sfondo a gradiente come nell'app.
    const bg = new THREE.Mesh(
      new THREE.PlaneGeometry(2, 2),
      new THREE.ShaderMaterial({
        depthWrite: false,
        depthTest: false,
        uniforms: {},
        vertexShader: `varying vec2 vUv; void main(){ vUv = uv; gl_Position = vec4(position.xy, 1.0, 1.0); }`,
        fragmentShader: `
          varying vec2 vUv;
          void main() {
            vec3 top = vec3(0.088, 0.096, 0.112);
            vec3 bottom = vec3(0.028, 0.032, 0.040);
            vec3 c = mix(bottom, top, smoothstep(0.0, 1.0, vUv.y));
            vec2 d = vUv - 0.5;
            c *= 1.0 - 0.30 * dot(d, d);
            gl_FragColor = vec4(c, 1.0);
          }`,
      })
    );
    bg.frustumCulled = false;
    const bgScene = new THREE.Scene();
    const bgCamera = new THREE.Camera();
    bgScene.add(bg);

    const camera = new THREE.PerspectiveCamera(38, mount.clientWidth / mount.clientHeight, 0.001, 100);
    const controls = new OrbitControls(camera, renderer.domElement);
    controls.enableDamping = true;
    const loop = renderOnDemand(controls, draw);
    controls.dampingFactor = 0.08;
    controls.rotateSpeed = 0.8;
    controls.panSpeed = 0.8;

    // Tre luci agganciate alla telecamera, come nel renderer nativo.
    const key = new THREE.DirectionalLight(0xffffff, 2.4);
    const fill = new THREE.DirectionalLight(0xffffff, 0.8);
    const rim = new THREE.DirectionalLight(0xffffff, 1.0);
    const hemi = new THREE.HemisphereLight(0x8a93a6, 0x2c2f36, 1.25);
    scene.add(key, fill, rim, hemi, key.target, fill.target, rim.target);
    enableShadows(renderer, key);

    const group = new THREE.Group();
    scene.add(group);
    const contextGroup = new THREE.Group();
    contextGroup.visible = showContext;
    scene.add(contextGroup);

    const loader = new GLTFLoader();
    let disposed = false;
    let frameRadius = 1;
    let frameCenter = new THREE.Vector3();

    function frame(target: THREE.Object3D, padding = 1.25) {
      loop.invalidate();
      const box = new THREE.Box3().setFromObject(target);
      if (box.isEmpty()) return;
      const size = box.getSize(new THREE.Vector3());
      const center = box.getCenter(new THREE.Vector3());
      const radius = Math.max(size.length() * 0.5, 0.01);
      frameRadius = radius;
      frameCenter = center;
      const distance = (radius / Math.tan((camera.fov * Math.PI) / 360)) * padding;
      camera.position.set(center.x - distance * 0.34, center.y + distance * 0.1, center.z + distance * 0.93);
      camera.near = Math.max(distance * 0.002, 0.0005);
      camera.far = distance * 12 + radius * 8;
      camera.updateProjectionMatrix();
      controls.target.copy(center);
      controls.update();
    }

    loader.load(
      src,
      (gltf) => {
        if (disposed) return;
        gltf.scene.traverse((o) => {
          const mesh = o as THREE.Mesh;
          if (!mesh.isMesh) return;
          const material = shadeMesh(mesh, mesh.material as THREE.MeshStandardMaterial);
          material.side = THREE.DoubleSide;
          material.roughness = Math.min(material.roughness ?? 0.5, 0.62);
          material.metalness = 0;
          if (color) material.color.setRGB(color[0], color[1], color[2]);
        });
        group.add(gltf.scene);
        frame(group);
        setStatus("ready");
      },
      undefined,
      () => setStatus("error")
    );

    loader.load(contextSrc, (gltf) => {
      if (disposed) return;
      gltf.scene.traverse((o) => {
        const mesh = o as THREE.Mesh;
        if (!mesh.isMesh) return;
        const material = mesh.material as THREE.MeshStandardMaterial;
        const ghost = material.clone();
        ghost.transparent = true;
        ghost.opacity = 0.16;
        ghost.depthWrite = false;
        ghost.side = THREE.DoubleSide;
        mesh.material = ghost;
      });
      contextGroup.add(gltf.scene);
      loop.invalidate();
    });

    apiRef.current = {
      setContext: (on: boolean) => {
        contextGroup.visible = on;
        // Accendere il contesto serve a vedere dove sta la struttura nel
        // corpo: senza reinquadrare si resta col naso sul muscolo e si vede
        // solo un pezzo di femore attorno.
        frame(on ? scene : group);
      },
      reset: () => frame(contextGroup.visible ? scene : group),
      setView: (v) => {
        const d = camera.position.distanceTo(controls.target);
        const p: Record<string, [number, number, number]> = {
          anterior: [0, 0, 1], posterior: [0, 0, -1],
          left: [1, 0, 0], right: [-1, 0, 0], superior: [0, 1, 0.001],
        };
        const dir = new THREE.Vector3(...p[v]).normalize().multiplyScalar(d);
        camera.position.copy(frameCenter).add(dir);
        controls.target.copy(frameCenter);
        controls.update();
      },
    };

    function onResize() {
      if (!mount) return;
      camera.aspect = mount.clientWidth / mount.clientHeight;
      camera.updateProjectionMatrix();
      renderer.setSize(mount.clientWidth, mount.clientHeight);
      loop.invalidate();
    }
    const observer = new ResizeObserver(onResize);
    observer.observe(mount);

    function draw() {
      const dir = new THREE.Vector3();
      camera.getWorldDirection(dir);
      const right = new THREE.Vector3().crossVectors(dir, camera.up).normalize();
      const up = new THREE.Vector3().crossVectors(right, dir).normalize();
      placeKeyLight(key, camera, frameCenter, frameRadius);
      fill.position.copy(camera.position).addScaledVector(right, -frameRadius * 1.6).addScaledVector(up, -frameRadius * 0.4);
      rim.position.copy(frameCenter).addScaledVector(dir, frameRadius * 2.4).addScaledVector(up, frameRadius * 0.8);
      fill.target.position.copy(frameCenter); fill.target.updateMatrixWorld();
      rim.target.position.copy(frameCenter); rim.target.updateMatrixWorld();
      renderer.autoClear = true;
      renderer.render(bgScene, bgCamera);
      renderer.autoClear = false;
      renderer.render(scene, camera);
    }

    return () => {
      disposed = true;
      loop.stop();
      observer.disconnect();
      controls.dispose();
      disposeScene(scene);
      disposeScene(bgScene);
      releaseRenderer(renderer);
      if (renderer.domElement.parentNode === mount) mount.removeChild(renderer.domElement);
    };
  }, [fma, src, contextSrc, color?.join(",")]);

  useEffect(() => { apiRef.current?.setContext(showContext); }, [showContext]);

  return (
    <div className="viewer">
      <div ref={mountRef} className="viewer-canvas" />
      {status === "loading" && <div className="viewer-overlay">{L.loading}</div>}
      {status === "error" && <div className="viewer-overlay">{L.unavailable}</div>}
      <div className="viewer-controls">
        {(["anterior", "posterior", "left", "right", "superior"] as const).map((v, i) => (
          <button key={v} onClick={() => apiRef.current?.setView(v)} title={L.views[i]}>
            {["A", "P", "SX", "DX", "S"][i]}
          </button>
        ))}
        <span className="viewer-sep" />
        <button
          className={showContext ? "on" : ""}
          onClick={() => setShowContext((v) => !v)}
        >
          {L.context}
        </button>
        <button onClick={() => apiRef.current?.reset()}>{L.reset}</button>
      </div>
      {!compact && <div className="viewer-hint">{L.hint}</div>}
    </div>
  );
}
