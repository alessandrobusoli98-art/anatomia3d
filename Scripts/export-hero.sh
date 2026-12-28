#!/bin/bash
# Strati della sequenza iniziale del sito (web/components/BodyStage.tsx):
# muscoli e tendini+impronte nelle coordinate del corpo intero, come gli
# altri file che si sovrappongono (context/scheletro.glb, FMA38928.glb).
#
# I muscoli restano a dettaglio pieno dove i livelli ridotti li bucano
# (la lista è fulldetail.json, la stessa delle app); si tolgono diaframma,
# intercostali e trasverso del torace, che coprirebbero la gabbia toracica
# dall'interno senza aggiungere niente alla figura vista da fuori. Per la
# stessa ragione restano fuori i muscoli da Z-Anatomy coperti da altri
# (retto, obliquo interno, trasverso, piramidale, quadrato dei lombi,
# multifido, lungo del collo, pterigoidei).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="$ROOT/.build/release/a3dtool"
OUT="$ROOT/web/public/models/hero"
mkdir -p "$OUT"
FULL=$(python3 - "$ROOT" <<'PY'
import json, sqlite3, sys, os
root = sys.argv[1]
ids = json.load(open(f"{root}/Sources/AnatomyCore/Resources/fulldetail.json"))["ids"]
db = sqlite3.connect(os.path.expanduser("~/Library/Application Support/Anatomy3DPro/datasets/bodyparts3d-4.0/anatomy.sqlite"))
print(",".join(i for i in ids if db.execute("select system from structures where concept_id=?", (i,)).fetchone()[0] == 2))
PY
)
"$TOOL" export-gltf --out "$OUT/muscoli.glb" --system muscoli --world --lod 1 \
    --full-for "$FULL" --exclude FMA13295,FMA9756,FMA9757,FMA9758,FMA9761,FMA9762,ZA2F3EF4,ZA9B938E,ZAFFA153,ZA80E069,ZAE9DC79,ZA80151F,ZA6C2FC8,ZAF83568,ZA61441A,ZA2F5EC0,ZA423879,ZAADF4B4,ZAFCF8C4,ZAC43EB4,ZA8AD5B6,ZA1054F1,ZAA4D58F,ZA22E42B,ZAF20905,ZAC758CF,ZA8AB167,ZA47EC8E,ZAEB1F52
"$TOOL" export-gltf --out "$OUT/tendini.glb" --system tendini,inserzioni --world --lod 1 --full-under 4000
ls -l "$OUT" | awk '{print $5, $9}'
