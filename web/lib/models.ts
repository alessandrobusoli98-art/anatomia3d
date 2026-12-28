import versions from "./model-versions.json";

const table = versions as Record<string, string>;

/**
 * Indirizzo di un modello con l'impronta del suo contenuto. Si usa solo lato
 * server: la tabella copre più di duemila file e non deve finire nel codice
 * che il browser scarica. I componenti client ricevono l'indirizzo già pronto.
 */
export function modelUrl(rel: string): string {
  const v = table[rel];
  return v ? `/models/${rel}?v=${v}` : `/models/${rel}`;
}

/** Gli strati della sequenza iniziale, con l'impronta del contenuto. */
export function stageUrls() {
  return {
    scheletro: modelUrl("context/scheletro.glb"),
    muscoli: modelUrl("hero/muscoli.glb"),
    tendini: modelUrl("hero/tendini.glb"),
    struttura: modelUrl("FMA38928.glb"),
    tendineProssimale: modelUrl("TD578F07.glb"),
    tendineDistale: modelUrl("TDCBF39D.glb"),
  };
}
