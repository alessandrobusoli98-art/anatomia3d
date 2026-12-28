"use client";

import { useState } from "react";
import type { Lang } from "@/lib/i18n";

/** Il comando da incollare, con un pulsante che lo copia. */
export default function CopyCommand({ command, lang }: { command: string; lang: Lang }) {
  const [copied, setCopied] = useState(false);
  const label = lang === "it" ? "Copia" : "Copy";
  const done = lang === "it" ? "Copiato" : "Copied";

  return (
    <span className="cmd">
      <code>{command}</code>
      <button
        type="button"
        onClick={() => {
          navigator.clipboard?.writeText(command).then(
            () => {
              setCopied(true);
              setTimeout(() => setCopied(false), 1800);
            },
            () => setCopied(false),
          );
        }}
      >
        {copied ? done : label}
      </button>
    </span>
  );
}
