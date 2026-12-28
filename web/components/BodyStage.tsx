"use client";

import { useEffect, useRef } from "react";
import { disposeScene, releaseRenderer } from "@/lib/dispose";
import * as THREE from "three";
import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";
import { applyAnatomyShading, principalAxis } from "@/lib/shading";

/**
 * Il corpo che accompagna la lettura della pagina iniziale.
 *
 * Strati anatomici veri — scheletro, muscoli, tendini e impronte di
 * inserzione — esportati dallo stesso dataset dell'atlante e nello stesso
 * sistema di coordinate, quindi sovrapponibili. Lo scorrimento li attraversa:
 * i muscoli si posano sullo scheletro, si ritirano lasciando i capi tendinei
 * sull'osso, poi la telecamera scende sulla coscia.
 *
 * Niente di generato: è il modello che l'utente troverà nell'atlante.
 */

type Layer = {
  name: string;
  url: string;
  group: THREE.Group;
  materials: THREE.MeshStandardMaterial[];
  color: THREE.Color;
  loaded: boolean;
};

export type StageHandle = { setProgress: (p: number) => void };

/**
 * Il valore che arriva dalla pagina è una posizione in "atti": vale 0 quando
 * la prima scheda è al centro dello schermo, 1 quando ci arriva la seconda,
 * 2 alla terza. Tutte le soglie qui sotto sono in quella unità, così la
 * coreografia resta agganciata al testo anche cambiando numero di sezioni.
 */

/** Dissolvenza morbida fra due soglie. */
function ramp(p: number, from: number, to: number): number {
  if (to === from) return p >= to ? 1 : 0;
  return Math.min(1, Math.max(0, (p - from) / (to - from)));
}

/** Curva di accelerazione dolce, per i movimenti di telecamera. */
// Colori dei tessuti. Il tendine è un bianco perlaceo più freddo dell'avorio
// dell'osso: la convenzione degli atlanti, e l'unico modo perché i due si
// distinguano anche quando la luce li porta entrambi verso il bianco.
const TENDON = new THREE.Color(0.93, 0.95, 0.98);
const BONE = new THREE.Color(0.84, 0.82, 0.78);
const BONE_BACKDROP = new THREE.Color(0.17, 0.18, 0.21);
const boneColor = new THREE.Color();
/** Angolo finale della telecamera intorno alla coscia destra: tre quarti
 *  anteriore, dal lato laterale. */
const FINAL_SPIN = -0.45;

function ease(t: number): number {
  return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
}

/** Indirizzi dei modelli con l'impronta del contenuto, calcolati lato server. */
export type StageUrls = {
  scheletro: string;
  muscoli: string;
  tendini: string;
  struttura: string;
  tendineProssimale: string;
  tendineDistale: string;
};

export default function BodyStage({
  progressRef,
  urls,
  onReady,
}: {
  progressRef: React.MutableRefObject<number>;
  urls: StageUrls;
  onReady?: () => void;
}) {
  const mountRef = useRef<HTMLDivElement>(null);
  // La callback del genitore cambia a ogni suo render: tenerla fra le
  // dipendenze dell'effetto ricostruiva la scena intera (contesto WebGL nuovo,
  // 13 MB di modelli rianalizzati) a ogni cambio di sezione durante lo scorrimento.
  const onReadyRef = useRef(onReady);
  onReadyRef.current = onReady;

  useEffect(() => {
    const mount: HTMLDivElement | null = mountRef.current;
    if (!mount) return;
    const el: HTMLDivElement = mount;
    let disposed = false;

    const reduced = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;

    const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, powerPreference: "high-performance" });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.setSize(el.clientWidth, el.clientHeight);
    renderer.toneMapping = THREE.NeutralToneMapping;
    renderer.toneMappingExposure = 1.15;
    el.appendChild(renderer.domElement);

    const scene = new THREE.Scene();
    const camera = new THREE.PerspectiveCamera(32, el.clientWidth / el.clientHeight, 0.05, 40);

    // Luci agganciate alla telecamera: il corpo resta leggibile da ogni angolo.
    const key = new THREE.DirectionalLight(0xffffff, 2.6);
    const fill = new THREE.DirectionalLight(0xbcd2ff, 0.85);
    const rim = new THREE.DirectionalLight(0x9fc4ff, 1.5);
    scene.add(key, fill, rim, key.target, fill.target, rim.target);
    scene.add(new THREE.HemisphereLight(0x8aa6cc, 0x14171c, 0.75));

    const root = new THREE.Group();
    scene.add(root);

    // Si apre sullo scheletro — la stessa figura dell'icona e della vista
    // iniziale dell'app — e i muscoli si posano sopra scorrendo. La cute
    // resta fuori: a dettaglio pieno pesa 5,3 MB, e semplificata perde il 96%
    // dei triangoli e si buca.
    const layers: Layer[] = [
      // Lo stesso file che usano le pagine delle strutture come contesto:
      // una sola copia in cache per tutto il sito.
      { name: "scheletro", url: urls.scheletro, group: new THREE.Group(), materials: [], color: new THREE.Color(0.84, 0.82, 0.78), loaded: false },
      { name: "muscoli", url: urls.muscoli, group: new THREE.Group(), materials: [], color: new THREE.Color(0.62, 0.21, 0.19), loaded: false },
      // Tendini e impronte di inserzione: 3,8 MB, lo strato che spiega come
      // il muscolo si attacca all'osso. Entra con i muscoli e resta un attimo
      // di più, quando il rosso si ritira e sotto restano i capi bianchi.
      { name: "tendini", url: urls.tendini, group: new THREE.Group(), materials: [], color: TENDON, loaded: false },
      // La struttura su cui si chiude la sequenza: il retto del femore
      // destro, lo stesso file che serve la sua pagina nell'atlante.
      { name: "struttura", url: urls.struttura, group: new THREE.Group(), materials: [], color: new THREE.Color(0.86, 0.33, 0.30), loaded: false },
      // I suoi due tendini, bianchi. Dopo la separazione dal ventre il file
      // del muscolo contiene solo la parte carnosa: senza questi due strati
      // la sequenza finiva su un muscolo mozzato all'anca e al ginocchio.
      { name: "tendine", url: urls.tendineDistale, group: new THREE.Group(), materials: [], color: TENDON, loaded: false },
      { name: "tendine", url: urls.tendineProssimale, group: new THREE.Group(), materials: [], color: TENDON, loaded: false },
    ];
    for (const l of layers) {
      l.group.visible = false;
      root.add(l.group);
    }

    const loader = new GLTFLoader();
    let readyAnnounced = false;

    function adopt(layer: Layer, gltf: { scene: THREE.Group }) {
      gltf.scene.traverse((o) => {
        const mesh = o as THREE.Mesh;
        if (!mesh.isMesh) return;
        const m = new THREE.MeshStandardMaterial({
          color: layer.color,
          roughness: layer.name === "scheletro" ? 0.56
            : layer.name === "tendini" || layer.name === "tendine" ? 0.42 : 0.72,
          metalness: 0,
          transparent: true,
          opacity: 0,
          depthWrite: false,
          // Entrambe le facce. Parte delle mesh del dataset ha l'avvolgimento
          // invertito: scartando le facce posteriori quei triangoli sparivano
          // e il torace si riempiva di buchi che nessun livello di dettaglio
          // poteva chiudere. Il costo è di disegnarne il doppio, trascurabile
          // su una scena di mezzo milione di triangoli.
          side: THREE.DoubleSide,
        });
        // Grana delle fibre sui muscoli, come nell'app: nella sequenza
        // niente ombre portate, perché gli strati si fondono in trasparenza
        // e un'ombra piena sotto un muscolo ancora trasparente stonerebbe.
        const fibre = layer.name === "muscoli" ? 1 : layer.name.startsWith("tendin") ? 0.3 : 0;
        applyAnatomyShading(m, fibre > 0 ? principalAxis(mesh.geometry) : null, fibre);
        mesh.material = m;
        layer.materials.push(m);
      });
      layer.group.add(gltf.scene);
      layer.loaded = true;
      if (!readyAnnounced && layer.name === "scheletro") {
        readyAnnounced = true;
        onReadyRef.current?.();
      }
    }

    // I muscoli pesano 9 MB: a dettaglio minore la semplificazione li lacera,
    // e un corpo a brandelli è peggio di un corpo assente. Si scaricano solo
    // dove la rete lo consente; altrove la sequenza resta sullo scheletro,
    // che da solo racconta comunque la storia.
    type Conn = { effectiveType?: string; saveData?: boolean };
    const conn = (navigator as Navigator & { connection?: Conn }).connection;
    const thinPipe = conn?.saveData === true
      || (conn?.effectiveType ? /^(slow-)?2g$|^3g$/.test(conn.effectiveType) : false);

    // Caricamento progressivo: lo scheletro apre la pagina, i muscoli
    // arrivano mentre si legge il primo blocco di testo.
    loader.load(layers[0].url, (g) => {
      if (disposed) return;
      adopt(layers[0], g);
      // La struttura e il suo tendine pesano poche decine di KB: arrivano
      // sempre, anche a banda stretta.
      const fetchLayer = (l: Layer) => loader.load(l.url, (g) => { if (!disposed) adopt(l, g); });
      layers.filter((l) => l.name === "struttura" || l.name === "tendine").forEach(fetchLayer);
      if (thinPipe || reduced) return;
      layers.filter((l) => l.name === "muscoli" || l.name === "tendini").forEach(fetchLayer);
    });

    // Inquadratura: il corpo è alto 1,73 m e centrato sull'origine. La
    // distanza si ricava dal campo visivo invece che a occhio, altrimenti su
    // uno schermo largo e basso la testa e i piedi finiscono fuori.
    const bodyHeight = 1.73;
    const full = { dist: 4, target: new THREE.Vector3(0, 0, 0) };
    // Il retto del femore destro: 0,55 m di lunghezza, centro a (-0,11; -0,19).
    const structureHeight = 0.56;
    const thigh = { dist: 1.4, target: new THREE.Vector3(-0.108, -0.192, 0.017) };

    /// Su schermo largo la figura si sposta a destra, perché il testo occupa
    /// la metà sinistra; su schermo stretto resta al centro.
    function layout() {
      const vFov = (camera.fov * Math.PI) / 180;
      const margin = 1.22;
      const byHeight = (bodyHeight * margin) / (2 * Math.tan(vFov / 2));
      const wide = el.clientWidth >= 900;
      // Con il testo a sinistra serve mezzo schermo in più di respiro.
      full.dist = wide ? byHeight * 1.06 : byHeight * 1.04;
      // Su schermo stretto il testo occupa la metà bassa: la figura sale,
      // lasciandogli il fondo libero invece di farsi leggere sopra le costole.
      full.target.set(wide ? -0.42 : 0, wide ? 0 : -0.22, 0);
      // Stessa regola per la discesa: la struttura deve starci per intero.
      thigh.dist = (structureHeight * margin) / (2 * Math.tan(vFov / 2)) * (wide ? 1.06 : 1);
      thigh.target.x = -0.108 + (wide ? -0.13 : 0);
    }

    const target = new THREE.Vector3();
    let raf = 0;

    function resize() {
      if (!el.clientWidth || !el.clientHeight) return;
      camera.aspect = el.clientWidth / el.clientHeight;
      camera.updateProjectionMatrix();
      renderer.setSize(el.clientWidth, el.clientHeight);
      layout();
    }
    layout();
    const observer = new ResizeObserver(resize);
    observer.observe(el);

    // Si disegna solo quando la scena è sullo schermo.
    let onScreen = true;
    const io = new IntersectionObserver(([e]) => { onScreen = e.isIntersecting; }, { threshold: 0 });
    io.observe(el);

    const clock = new THREE.Clock();

    function apply(p: number, time: number) {
      // Lo scheletro resta sempre in scena; i muscoli si posano sopra nel
      // secondo atto e si ritirano prima della discesa sulla coscia.
      const bone = 1;
      // Dissolvenze brevi: mentre uno strato è a metà opacità le sue facce si
      // ordinano come capita e il corpo sembra vetro rotto. Appena pieno
      // torna opaco e la profondità fa il suo lavoro.
      // I muscoli entrano fra la prima scheda e la seconda, se ne vanno fra
      // la seconda e la terza, e la discesa accompagna l'ultima.
      const muscle = ramp(p, 0.55, 0.9) * (1 - ramp(p, 1.45, 1.75));
      // I tendini entrano con i muscoli e si ritirano un po' dopo: per un
      // istante restano loro soli sull'osso, ed è lì che si vede dove il
      // muscolo finisce e il tendine comincia.
      const tendon = ramp(p, 0.7, 1.05) * (1 - ramp(p, 1.6, 1.85));
      const structure = ramp(p, 1.65, 1.95);
      const alphaOf: Record<string, number> = {
        scheletro: bone, muscoli: muscle, tendini: tendon, struttura: structure, tendine: structure,
      };

      // Nella discesa sulla coscia l'osso fa da sfondo: si scurisce, così il
      // bianco dei tendini non si confonde con l'avorio del femore. Prima la
      // differenza era di pochi punti di luminosità e sotto la luce piena
      // tendine e osso diventavano lo stesso bianco.
      const focus = reduced ? 0 : structure;
      boneColor.copy(BONE).lerp(BONE_BACKDROP, focus);
      for (const m of layers[0].materials) (m as THREE.MeshStandardMaterial).color.copy(boneColor);

      layers.forEach((l) => {
        const a = reduced ? (l.name === "scheletro" ? 1 : 0) : (alphaOf[l.name] ?? 0);
        l.group.visible = l.loaded && a > 0.004;
        // Uno strato pieno torna opaco e riscrive la profondità: la
        // trasparenza serve solo durante la dissolvenza, e tenerla accesa
        // sempre lascia il corpo a pezzi, ordinato come capita.
        const solid = a > 0.985;
        for (const m of l.materials) {
          m.opacity = a;
          if (m.transparent === solid) {
            m.transparent = !solid;
            m.depthWrite = solid;
            m.needsUpdate = true;
          }
        }
      });
      // Telecamera: dal corpo intero alla coscia, e ritorno.
      const dive = ease(ramp(p, 1.5, 2.05));
      const dist = THREE.MathUtils.lerp(full.dist, thigh.dist, dive);
      target.lerpVectors(full.target, thigh.target, dive);

      // Rotazione lenta e continua, più l'avanzamento dello scorrimento.
      // La rotazione accompagna la lettura: mezzo giro dall'apertura
      // all'ultima scheda, più una deriva lenta e continua.
      // Nella discesa sulla coscia la rotazione si ferma su una vista di tre
      // quarti anteriore: il retto del femore è il muscolo più anteriore
      // della coscia, e con la deriva libera la telecamera finiva dietro al
      // femore, che copriva il muscolo e i suoi tendini. Dove si fermasse
      // dipendeva da quanto si era rimasti sulla pagina.
      const free = -0.38 + time * 0.045 + p * 0.5;
      const toFinal = Math.atan2(Math.sin(FINAL_SPIN - free), Math.cos(FINAL_SPIN - free));
      const spin = reduced ? -0.38 : free + toFinal * dive;
      const pitch = THREE.MathUtils.lerp(0.06, -0.04, dive);
      camera.position.set(
        target.x + Math.sin(spin) * Math.cos(pitch) * dist,
        target.y + Math.sin(pitch) * dist,
        target.z + Math.cos(spin) * Math.cos(pitch) * dist
      );
      camera.lookAt(target);

      const right = new THREE.Vector3().crossVectors(camera.up, camera.position.clone().sub(target).normalize()).normalize();
      const up = new THREE.Vector3(0, 1, 0);
      const r = dist * 0.6;
      key.position.copy(camera.position).addScaledVector(right, r).addScaledVector(up, r * 0.8);
      fill.position.copy(camera.position).addScaledVector(right, -r * 1.3).addScaledVector(up, -r * 0.3);
      rim.position.copy(target).addScaledVector(target.clone().sub(camera.position).normalize(), -r * 2).addScaledVector(up, r);
      key.target.position.copy(target); key.target.updateMatrixWorld();
      fill.target.position.copy(target); fill.target.updateMatrixWorld();
      rim.target.position.copy(target); rim.target.updateMatrixWorld();
    }

    function loop() {
      raf = requestAnimationFrame(loop);
      if (!onScreen) return;
      apply(progressRef.current, clock.getElapsedTime());
      renderer.render(scene, camera);
    }
    loop();

    return () => {
      disposed = true;
      cancelAnimationFrame(raf);
      observer.disconnect();
      io.disconnect();
      disposeScene(scene);
      releaseRenderer(renderer);
      if (renderer.domElement.parentNode === el) el.removeChild(renderer.domElement);
    };
  }, [progressRef]);

  return <div ref={mountRef} className="stage-canvas" aria-hidden="true" />;
}
