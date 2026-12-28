"use client";

import { useEffect, useState } from "react";
import dynamic from "next/dynamic";

// Si scarica solo quando l'introduzione parte davvero: una volta per sessione,
// e mai per chi preferisce meno movimento.
const GlassLogoReveal = dynamic(() => import("@/components/GlassLogoReveal"), { ssr: false });

/**
 * Il marchio che si rivela attraverso il vetro all'apertura del sito.
 *
 * Copre la pagina una volta per sessione: tornando indietro da una scheda
 * anatomica nessuno vuole rivedere l'introduzione. Si può saltare con un
 * tocco, un tasto o uno scorrimento, e chi preferisce meno movimento non la
 * vede affatto — il componente avvisa subito di aver finito.
 */
const SEEN = "a3d-intro";

export default function LogoIntro() {
  const [state, setState] = useState<"hidden" | "playing" | "leaving">("hidden");

  useEffect(() => {
    let seen = false;
    try {
      seen = sessionStorage.getItem(SEEN) === "1";
    } catch {
      // Navigazione privata o archiviazione bloccata: si mostra comunque.
    }
    if (seen) return;
    try {
      sessionStorage.setItem(SEEN, "1");
    } catch {
      /* non essenziale */
    }
    setState("playing");
  }, []);

  useEffect(() => {
    if (state === "hidden") return;
    // La pagina sotto non deve scorrere mentre l'introduzione è a schermo.
    const previous = document.body.style.overflow;
    document.body.style.overflow = state === "playing" ? "hidden" : previous;
    return () => {
      document.body.style.overflow = previous;
    };
  }, [state]);

  useEffect(() => {
    if (state !== "playing") return;
    const skip = () => setState("leaving");
    window.addEventListener("keydown", skip);
    window.addEventListener("wheel", skip, { passive: true });
    window.addEventListener("touchstart", skip, { passive: true });
    // Rete di sicurezza: se il rivelo non arrivasse mai in fondo — contesto
    // WebGL perso, scheda in secondo piano — la pagina non resta sepolta.
    const bail = window.setTimeout(skip, 7000);
    return () => {
      window.removeEventListener("keydown", skip);
      window.removeEventListener("wheel", skip);
      window.removeEventListener("touchstart", skip);
      window.clearTimeout(bail);
    };
  }, [state]);

  if (state === "hidden") return null;

  return (
    <div
      className={`logo-intro${state === "leaving" ? " leaving" : ""}`}
      onTransitionEnd={() => state === "leaving" && setState("hidden")}
      onClick={() => setState("leaving")}
    >
      <GlassLogoReveal
        className="logo-intro-stage"
        onFinished={() => window.setTimeout(() => setState("leaving"), 520)}
      />
      <span className="logo-intro-skip">Anatomia 3D</span>
    </div>
  );
}
