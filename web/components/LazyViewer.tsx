"use client";

import { useEffect, useState, type ComponentProps } from "react";
import type ViewerComponent from "@/components/Viewer";

type Props = ComponentProps<typeof ViewerComponent> & {
  /** Immagine resa dal motore nativo, mostrata finché three.js non è pronto. */
  preview?: string;
  alt?: string;
};

/**
 * Il viewer 3D caricato dopo la pagina.
 *
 * three.js pesa 150 KB compressi: importato insieme alla pagina, la ricerca
 * e i collegamenti restavano inerti finché non era stato scaricato e
 * analizzato. Qui la pagina risponde subito, con l'anteprima resa dal motore
 * nativo al posto del modello, e il viewer la sostituisce appena è pronto.
 */
export default function LazyViewer({ preview, alt = "", ...props }: Props) {
  const [Viewer, setViewer] = useState<typeof ViewerComponent | null>(null);

  useEffect(() => {
    let live = true;
    import("@/components/Viewer").then((m) => {
      if (live) setViewer(() => m.default);
    });
    return () => {
      live = false;
    };
  }, []);

  if (Viewer) return <Viewer {...props} />;
  return (
    <div className="viewer">
      <div className="viewer-canvas">
        {preview && <img className="viewer-preview" src={preview} alt={alt} />}
      </div>
    </div>
  );
}
