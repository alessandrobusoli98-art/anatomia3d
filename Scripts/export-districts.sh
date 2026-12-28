#!/bin/bash
# Modelli delle tavole per distretto del sito: per ogni parte del corpo un file
# per strato (ossa, muscoli, vasi, nervi, organi), nelle coordinate del corpo
# intero così che si sovrappongano. Gli strati vuoti non si scrivono. Il
# tronco non ha file propri: la sua pagina carica torace, addome e pelvi.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="$ROOT/.build/release/a3dtool"
OUT="$ROOT/web/public/models/districts"
DISTRICTS="head neck thorax abdomen pelvis upperLimb.R upperLimb.L lowerLimb.R lowerLimb.L"
LAYERS=(
    "ossa:scheletro,cartilagini,articolazioni,legamenti"
    "muscoli:muscoli,tendini"
    "vasi:arterie,vene"
    "nervi:nervoso,senso"
    "organi:cuore,respiratorio,digerente,urogenitale,endocrino,linfatico"
)
rm -rf "$OUT"
for d in $DISTRICTS; do
    mkdir -p "$OUT/$d"
    for layer in "${LAYERS[@]}"; do
        name="${layer%%:*}"
        # I muscoli al dettaglio pieno: la riduzione buca i fogli sottili
        # (gran pettorale, obliqui, intercostali), e nelle tavole si vedono.
        # Il resto al livello 1, pieno sotto i 4.000 triangoli.
        lod=1; [ "$name" = muscoli ] && lod=0
        "$TOOL" export-gltf --out "$OUT/$d/$name.glb" --system "${layer#*:}" --district "$d" \
            --world --lod $lod --full-under 4000 --triangle-budget 30000 >/dev/null 2>&1 || true
    done
    echo "$d: $(ls "$OUT/$d" | tr '\n' ' ')"
done
du -sh "$OUT"
