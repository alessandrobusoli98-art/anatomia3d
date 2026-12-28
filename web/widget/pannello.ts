/**
 * Pannello 3D mostrato dentro la conversazione dagli assistenti AI.
 *
 * Gira nell'iframe isolato che l'assistente apre per lo strumento
 * mostra_pannello_3d. Claude non consente iframe annidati, quindi il modello
 * si disegna qui, con la stessa resa del sito, invece di incorniciare
 * /embed. Parla due dialetti: MCP Apps (Claude, e i client che seguono lo
 * standard), con messaggi JSON-RPC verso la finestra che lo ospita, e
 * l'Apps SDK di ChatGPT, che espone gli stessi dati in window.openai.
 *
 * Si compila con scripts/build-widget.mjs in public/mcp/pannello.js.
 */
import * as THREE from "three";
import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";
import { OrbitControls } from "three/examples/jsm/controls/OrbitControls.js";
import { enableShadows, placeKeyLight, shadeMesh } from "../lib/shading";
import { disposeScene, releaseRenderer } from "../lib/dispose";
import { renderOnDemand } from "../lib/render-loop";

type Structure = {
  fma: string;
  name: string;
  latin?: string | null;
  system?: string | null;
  color?: number[] | null;
  model: string;
  page: string;
  preview?: string;
};

type PanelData = Structure & {
  context?: string;
  alternatives?: Structure[];
};

type HostContext = {
  theme?: "light" | "dark";
  displayMode?: "inline" | "fullscreen" | "pip";
  availableDisplayModes?: string[];
  safeAreaInsets?: { top: number; right: number; bottom: number; left: number };
};

type OpenAIGlobals = {
  toolOutput?: unknown;
  displayMode?: string;
  openExternal?: (o: { href: string }) => void;
  requestDisplayMode?: (o: { mode: string }) => Promise<unknown>;
};

declare global {
  interface Window { openai?: OpenAIGlobals }
}

const PROTOCOL_VERSION = "2026-01-26";
const INLINE_HEIGHT = 420;

// ---------------------------------------------------------------- interfaccia

const style = document.createElement("style");
style.textContent = `
  :root { --bg:#0b0d10; --border:rgba(255,255,255,.10); --text:#f2f4f7; --muted:#9aa3ae; --faint:#6b7480; --accent:#3b82f6; }
  * { box-sizing: border-box; }
  html, body { margin:0; padding:0; background:transparent; color:var(--text);
    font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","Segoe UI",Roboto,sans-serif; -webkit-font-smoothing:antialiased; }
  .card { position:relative; display:flex; flex-direction:column; background:var(--bg);
    border:1px solid var(--border); border-radius:14px; overflow:hidden; }
  .fs .card { border-radius:0; border:0; height:100vh; }
  .stage { position:relative; height:${INLINE_HEIGHT}px; touch-action:none; }
  .fs .stage { flex:1; height:auto; }
  .stage canvas { display:block; width:100% !important; height:100% !important; }
  .overlay { position:absolute; inset:0; display:grid; place-items:center; color:var(--muted);
    font-size:13px; pointer-events:none; text-align:center; padding:0 24px; }
  .overlay img { position:absolute; inset:0; width:100%; height:100%; object-fit:contain; }
  .controls { position:absolute; left:10px; bottom:10px; display:flex; gap:4px; align-items:center;
    padding:4px; border-radius:999px; background:rgba(20,23,28,.72); border:1px solid var(--border);
    backdrop-filter:blur(18px) saturate(170%); -webkit-backdrop-filter:blur(18px) saturate(170%); }
  .controls button, .top button { border:0; background:transparent; color:var(--text); font:inherit;
    font-size:11.5px; font-weight:600; padding:6px 9px; border-radius:999px; cursor:pointer; }
  .controls button:hover, .top button:hover { background:rgba(255,255,255,.10); }
  .controls button.on { background:var(--accent); color:#fff; }
  .sep { width:1px; height:16px; background:var(--border); margin:0 2px; }
  .top { position:absolute; right:10px; top:10px; display:flex; gap:4px; }
  .top button { background:rgba(20,23,28,.72); border:1px solid var(--border); }
  .bar { display:flex; align-items:center; gap:12px; padding:10px 14px; border-top:1px solid var(--border);
    background:rgba(16,18,22,.92); }
  .nm { font-size:14px; font-weight:600; }
  .mt { font-size:11.5px; color:var(--faint); margin-top:1px; }
  .open { margin-left:auto; font:inherit; font-size:12px; padding:7px 13px; border-radius:999px; border:0;
    background:var(--accent); color:#fff; font-weight:600; white-space:nowrap; cursor:pointer; }
  .alts { display:flex; gap:6px; padding:0 14px 10px; background:rgba(16,18,22,.92); overflow-x:auto; scrollbar-width:none; }
  .alts:empty { display:none; }
  .alts button { flex:none; font:inherit; font-size:11.5px; color:var(--muted); background:rgba(255,255,255,.055);
    border:1px solid var(--border); border-radius:999px; padding:5px 11px; cursor:pointer; white-space:nowrap; }
  .alts button.on { color:var(--text); border-color:var(--accent); }
  @media (max-width:460px) {
    .controls { left:8px; right:8px; bottom:8px; justify-content:center; }
    .controls button { padding:6px 7px; font-size:11px; }
    .bar { flex-wrap:wrap; }
  }
`;
document.head.appendChild(style);

document.body.innerHTML = `
  <div class="card">
    <div class="stage">
      <div class="overlay" id="overlay">Preparo il modello 3D…</div>
      <div class="controls" id="controls" hidden>
        <button data-view="anterior" title="Anteriore">A</button>
        <button data-view="posterior" title="Posteriore">P</button>
        <button data-view="left" title="Sinistra">SX</button>
        <button data-view="right" title="Destra">DX</button>
        <button data-view="superior" title="Superiore">S</button>
        <span class="sep"></span>
        <button id="context" title="Mostra lo scheletro intorno alla struttura">Contesto</button>
        <button id="reset">Reimposta</button>
      </div>
      <div class="top"><button id="fullscreen" hidden>Schermo intero</button></div>
    </div>
    <div class="bar">
      <div><div class="nm" id="name"></div><div class="mt" id="meta"></div></div>
      <button class="open" id="open" hidden>Scheda completa</button>
    </div>
    <div class="alts" id="alts"></div>
  </div>`;

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
const stage = document.querySelector(".stage") as HTMLDivElement;
const overlay = $("overlay");

function setOverlay(text: string | null, image?: string) {
  overlay.hidden = text === null && !image;
  overlay.textContent = text ?? "";
  if (image) {
    const img = document.createElement("img");
    img.src = image;
    img.alt = "";
    overlay.prepend(img);
  }
}

// ------------------------------------------------------------ comunicazione

let nextId = 1;
const pending = new Map<number, (result: unknown) => void>();
const embedded = window.parent !== window;

function post(message: Record<string, unknown>) {
  if (embedded) window.parent.postMessage({ jsonrpc: "2.0", ...message }, "*");
}
function request(method: string, params: unknown): Promise<unknown> {
  const id = nextId++;
  post({ id, method, params });
  return new Promise((resolve) => pending.set(id, resolve));
}
function notify(method: string, params: unknown) {
  post({ method, params });
}

let host: HostContext = {};

function applyHostContext(ctx: HostContext) {
  host = { ...host, ...ctx };
  document.documentElement.classList.toggle("fs", host.displayMode === "fullscreen");
  const canFullscreen = window.openai?.requestDisplayMode
    || (host.availableDisplayModes ?? []).includes("fullscreen");
  const fsButton = $("fullscreen");
  fsButton.hidden = !canFullscreen;
  fsButton.textContent = host.displayMode === "fullscreen" ? "Riduci" : "Schermo intero";
  const inset = host.safeAreaInsets;
  document.body.style.padding = inset && host.displayMode === "fullscreen"
    ? `${inset.top}px ${inset.right}px ${inset.bottom}px ${inset.left}px` : "";
  reportSize();
}

window.addEventListener("message", (event) => {
  if (event.source !== window.parent) return;
  const msg = event.data as { id?: number; method?: string; params?: any; result?: unknown; error?: unknown };
  if (!msg || typeof msg !== "object" || (msg as { jsonrpc?: string }).jsonrpc !== "2.0") return;

  if (msg.method === undefined && typeof msg.id === "number") {
    const resolve = pending.get(msg.id);
    pending.delete(msg.id);
    resolve?.(msg.error ? null : msg.result);
    return;
  }
  switch (msg.method) {
    case "ui/notifications/tool-result":
      receive(msg.params?.structuredContent);
      break;
    case "ui/notifications/tool-cancelled":
      setOverlay("Richiesta annullata.");
      break;
    case "ui/notifications/host-context-changed":
      applyHostContext(msg.params ?? {});
      break;
    case "ui/resource-teardown":
      viewer?.dispose();
      viewer = null;
      post({ id: msg.id, result: {} });
      break;
    default:
      // Richieste che il pannello non gestisce: rispondere evita che l'host
      // resti in attesa. Le notifiche non hanno id e non vogliono risposta.
      if (msg.id !== undefined && msg.method) {
        post({ id: msg.id, error: { code: -32601, message: `Metodo non supportato: ${msg.method}` } });
      }
  }
});

let lastHeight = 0;
function reportSize() {
  const height = Math.ceil(document.documentElement.getBoundingClientRect().height);
  if (height === lastHeight || host.displayMode === "fullscreen") return;
  lastHeight = height;
  notify("ui/notifications/size-changed", { width: Math.ceil(document.documentElement.scrollWidth), height });
}
new ResizeObserver(reportSize).observe(document.body);

// Origine da cui è stato caricato questo script: è anche quella dei modelli e
// delle schede. Collegamenti e modelli di altra provenienza si ignorano, così
// un risultato alterato non può aprire un indirizzo «javascript:» o esterno.
const SITE_ORIGIN = new URL((document.currentScript as HTMLScriptElement | null)?.src || location.href).origin;
function fromSite(url: string | undefined): url is string {
  if (!url) return false;
  try { return new URL(url, location.href).origin === SITE_ORIGIN; } catch { return false; }
}

function openLink(url: string) {
  if (!fromSite(url)) return;
  if (window.openai?.openExternal) window.openai.openExternal({ href: url });
  else if (embedded) void request("ui/open-link", { url });
  else window.open(url, "_blank", "noopener");
}

async function toggleFullscreen() {
  const mode = host.displayMode === "fullscreen" ? "inline" : "fullscreen";
  if (window.openai?.requestDisplayMode) {
    await window.openai.requestDisplayMode({ mode });
    applyHostContext({ displayMode: mode });
    return;
  }
  const result = await request("ui/request-display-mode", { mode }) as { mode?: HostContext["displayMode"] } | null;
  if (result?.mode) applyHostContext({ displayMode: result.mode });
}

// ----------------------------------------------------------------- dati

let data: PanelData | null = null;
let current: Structure | null = null;

function receive(raw: unknown) {
  const d = raw as PanelData | undefined;
  if (!d || typeof d.model !== "string") {
    setOverlay("Nessuna struttura da mostrare.");
    return;
  }
  data = d;
  const options = [d, ...(d.alternatives ?? [])];
  const alts = $("alts");
  alts.innerHTML = "";
  if (options.length > 1) {
    for (const s of options) {
      const b = document.createElement("button");
      b.textContent = s.name;
      b.dataset.fma = s.fma;
      b.onclick = () => show(s);
      alts.appendChild(b);
    }
  }
  show(d);
}

function show(s: Structure) {
  current = s;
  $("name").textContent = s.name;
  $("meta").textContent = [s.latin, s.system, s.fma].filter(Boolean).join(" · ");
  $("open").hidden = !s.page;
  for (const b of $("alts").querySelectorAll("button")) {
    b.classList.toggle("on", (b as HTMLButtonElement).dataset.fma === s.fma);
  }
  if (!viewer) {
    try {
      viewer = createViewer();
    } catch {
      // Niente WebGL: resta almeno l'immagine resa dal motore nativo.
      setOverlay(null, s.preview);
      return;
    }
  }
  viewer.load(s);
}

// --------------------------------------------------------------- resa 3D

type ViewerAPI = {
  load: (s: Structure) => void;
  setContext: (on: boolean) => void;
  reset: () => void;
  setView: (v: string) => void;
  dispose: () => void;
};
let viewer: ViewerAPI | null = null;

function createViewer(): ViewerAPI {
  const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: false });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  renderer.setSize(stage.clientWidth, stage.clientHeight);
  renderer.toneMapping = THREE.NeutralToneMapping;
  renderer.toneMappingExposure = 1.05;
  stage.prepend(renderer.domElement);

  const bgScene = new THREE.Scene();
  const bgCamera = new THREE.Camera();
  const bg = new THREE.Mesh(
    new THREE.PlaneGeometry(2, 2),
    new THREE.ShaderMaterial({
      depthWrite: false,
      depthTest: false,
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
  bgScene.add(bg);

  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(38, stage.clientWidth / stage.clientHeight, 0.001, 100);
  const controls = new OrbitControls(camera, renderer.domElement);
  controls.enableDamping = true;
  const loop = renderOnDemand(controls, draw);
  controls.dampingFactor = 0.08;
  controls.rotateSpeed = 0.8;
  controls.panSpeed = 0.8;

  const key = new THREE.DirectionalLight(0xffffff, 2.4);
  const fill = new THREE.DirectionalLight(0xffffff, 0.8);
  const rim = new THREE.DirectionalLight(0xffffff, 1.0);
  const hemi = new THREE.HemisphereLight(0x8a93a6, 0x2c2f36, 1.25);
  scene.add(key, fill, rim, hemi, key.target, fill.target, rim.target);
  enableShadows(renderer, key);

  const group = new THREE.Group();
  const contextGroup = new THREE.Group();
  contextGroup.visible = false;
  scene.add(group, contextGroup);

  const loader = new GLTFLoader();
  let frameRadius = 1;
  let frameCenter = new THREE.Vector3();
  let generation = 0;
  let contextRequested = false;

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

  function clear(g: THREE.Group) {
    for (const child of [...g.children]) {
      g.remove(child);
      child.traverse((o) => {
        const mesh = o as THREE.Mesh;
        if (!mesh.isMesh) return;
        mesh.geometry.dispose();
        (mesh.material as THREE.Material).dispose();
      });
    }
  }

  function loadContext() {
    if (contextRequested || !fromSite(data?.context)) return;
    contextRequested = true;
    loader.load(data.context, (gltf) => {
      gltf.scene.traverse((o) => {
        const mesh = o as THREE.Mesh;
        if (!mesh.isMesh) return;
        const ghost = (mesh.material as THREE.MeshStandardMaterial).clone();
        ghost.transparent = true;
        ghost.opacity = 0.16;
        ghost.depthWrite = false;
        ghost.side = THREE.DoubleSide;
        mesh.material = ghost;
      });
      contextGroup.add(gltf.scene);
      loop.invalidate();
      if (contextGroup.visible) frame(scene);
    });
  }

  function onResize() {
    camera.aspect = stage.clientWidth / Math.max(stage.clientHeight, 1);
    camera.updateProjectionMatrix();
    renderer.setSize(stage.clientWidth, stage.clientHeight);
    loop.invalidate();
  }
  const observer = new ResizeObserver(onResize);
  observer.observe(stage);

  const dir = new THREE.Vector3();
  const right = new THREE.Vector3();
  const up = new THREE.Vector3();
  function draw() {
    camera.getWorldDirection(dir);
    right.crossVectors(dir, camera.up).normalize();
    up.crossVectors(right, dir).normalize();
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

  return {
    load(s) {
      const mine = ++generation;
      if (!fromSite(s.model)) {
        if (fromSite(s.preview)) setOverlay(null, s.preview);
        else setOverlay("Modello non disponibile.");
        return;
      }
      setOverlay("Carico il modello…");
      loader.load(
        s.model,
        (gltf) => {
          if (mine !== generation) return;
          clear(group);
          gltf.scene.traverse((o) => {
            const mesh = o as THREE.Mesh;
            if (!mesh.isMesh) return;
            const material = shadeMesh(mesh, mesh.material as THREE.MeshStandardMaterial);
            material.side = THREE.DoubleSide;
            material.roughness = Math.min(material.roughness ?? 0.5, 0.62);
            material.metalness = 0;
            if (s.color) material.color.setRGB(s.color[0], s.color[1], s.color[2]);
          });
          group.add(gltf.scene);
          frame(contextGroup.visible ? scene : group);
          setOverlay(null);
          $("controls").hidden = false;
        },
        undefined,
        () => {
          if (mine !== generation) return;
          setOverlay("Il modello non è raggiungibile in questo momento.", s.preview);
        }
      );
    },
    setContext(on) {
      contextGroup.visible = on;
      if (on) loadContext();
      frame(on ? scene : group);
    },
    reset() {
      frame(contextGroup.visible ? scene : group);
    },
    setView(v) {
      const d = camera.position.distanceTo(controls.target);
      const p: Record<string, [number, number, number]> = {
        anterior: [0, 0, 1], posterior: [0, 0, -1],
        left: [1, 0, 0], right: [-1, 0, 0], superior: [0, 1, 0.001],
      };
      const offset = new THREE.Vector3(...(p[v] ?? p.anterior)).normalize().multiplyScalar(d);
      camera.position.copy(frameCenter).add(offset);
      controls.target.copy(frameCenter);
      controls.update();
    },
    dispose() {
      loop.stop();
      observer.disconnect();
      controls.dispose();
      clear(group);
      clear(contextGroup);
      disposeScene(bgScene);
      releaseRenderer(renderer);
      renderer.domElement.remove();
    },
  };
}

// ----------------------------------------------------------------- comandi

for (const b of document.querySelectorAll<HTMLButtonElement>("[data-view]")) {
  b.onclick = () => viewer?.setView(b.dataset.view!);
}
$("context").onclick = () => {
  const b = $("context");
  const on = !b.classList.contains("on");
  b.classList.toggle("on", on);
  viewer?.setContext(on);
};
$("reset").onclick = () => viewer?.reset();
$("open").onclick = () => current && openLink(current.page);
$("fullscreen").onclick = () => void toggleFullscreen();

// ----------------------------------------------------------------- avvio

if (window.openai) {
  // ChatGPT: i dati sono già nella finestra, o arrivano con set_globals.
  applyHostContext({ displayMode: window.openai.displayMode as HostContext["displayMode"] });
  if (window.openai.toolOutput) receive(window.openai.toolOutput);
  window.addEventListener("openai:set_globals", (e) => {
    const globals = (e as CustomEvent<{ globals?: OpenAIGlobals }>).detail?.globals;
    if (globals?.toolOutput) receive(globals.toolOutput);
    if (globals?.displayMode) applyHostContext({ displayMode: globals.displayMode as HostContext["displayMode"] });
  });
} else if (embedded) {
  void request("ui/initialize", {
    protocolVersion: PROTOCOL_VERSION,
    appInfo: { name: "anatomia-3d-pannello", version: "1.0.0" },
    appCapabilities: { availableDisplayModes: ["inline", "fullscreen"] },
  }).then((result) => {
    const r = result as { hostContext?: HostContext } | null;
    applyHostContext(r?.hostContext ?? {});
    notify("ui/notifications/initialized", {});
  });
} else {
  // Aperto da solo, per provarlo: /mcp/pannello.html?fma=FMA22558.
  const fma = new URLSearchParams(location.search).get("fma");
  if (fma) {
    fetch(`/api/mcp`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "mostra_pannello_3d", arguments: { fma } } }),
    })
      .then((r) => r.json())
      .then((r) => receive(r.result?.structuredContent))
      .catch(() => setOverlay("Il server non risponde."));
  }
}
