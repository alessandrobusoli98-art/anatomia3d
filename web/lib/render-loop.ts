import type { OrbitControls } from "three/examples/jsm/controls/OrbitControls.js";

/**
 * Disegna solo quando qualcosa cambia.
 *
 * Un viewer fermo non ha niente di nuovo da mostrare, ma un ciclo continuo
 * rifà a ogni fotogramma ombra, sfondo e scena alla densità di pixel piena:
 * sul telefono è batteria e calore, e dentro una chat ogni pannello rimasto
 * aperto continuava a girare. Qui si disegna mentre l'utente muove la vista,
 * finché lo smorzamento si esaurisce, e quando chi chiama segnala un
 * cambiamento (modello caricato, strato acceso, finestra ridimensionata).
 */
export function renderOnDemand(controls: OrbitControls, draw: () => void) {
  let raf = 0;
  let pending = 0;
  let stopped = false;

  function tick() {
    raf = 0;
    if (stopped) return;
    // update() applica lo smorzamento e dice se la telecamera si è mossa;
    // se sì, emette «change», che può già aver programmato il prossimo giro.
    const moved = controls.update();
    if (!moved && pending === 0) return;
    if (!moved) pending -= 1;
    draw();
    if (!raf) raf = requestAnimationFrame(tick);
  }

  function invalidate() {
    if (stopped) return;
    // Due fotogrammi: il secondo raccoglie le mappe d'ombra e i materiali
    // compilati nel primo.
    pending = 2;
    if (!raf) raf = requestAnimationFrame(tick);
  }

  controls.addEventListener("change", invalidate);
  controls.addEventListener("start", invalidate);
  invalidate();

  return {
    invalidate,
    stop() {
      stopped = true;
      cancelAnimationFrame(raf);
      controls.removeEventListener("change", invalidate);
      controls.removeEventListener("start", invalidate);
    },
  };
}
