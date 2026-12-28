#!/bin/bash
# Pubblica una revisione dell'atlante: archivio per le app, catalogo firmato,
# dati del sito, release GitHub e deploy, sempre dalla stessa revisione.
#
#   Scripts/release-atlas.sh <revisione> [--publish]
#
# Senza --publish prepara e verifica tutto in locale e si ferma prima di
# qualsiasi azione pubblica. Con --publish crea la release dataset-r<N> su
# GitHub, pubblica il sito e lo prova.
#
# Richiede la chiave di firma in ~/.config/anatomy3d/catalog-signing.key
# (creata una volta con `a3dtool catalog-keygen`).
set -euo pipefail

REV="${1:?uso: Scripts/release-atlas.sh <revisione> [--publish]}"
PUBLISH="${2:-}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

KEY="$HOME/.config/anatomy3d/catalog-signing.key"
[ -f "$KEY" ] || { echo "Chiave di firma assente: $KEY"; exit 1; }

echo "→ Compilazione di a3dtool"
swift build -c release --product a3dtool >/dev/null
A3D="$(swift build -c release --show-bin-path)/a3dtool"

echo "→ Archivio e catalogo firmato (r$REV)"
"$A3D" pack-dataset --revision "$REV" --signing-key "$KEY"

echo "→ Dati del sito dalla stessa revisione"
"$A3D" export-web --out web/public --lod 1

echo "→ Verifiche"
(cd web && node scripts/model-versions.mjs && node scripts/check-data.mjs && npm test --silent)
swift test --filter DatasetArchiveTests >/dev/null && echo "✓ test dell'archivio e firma del catalogo"

ARCHIVE="$(ls web/public/dl/*-r"$REV".a3dz)"
echo "✓ pronto: $ARCHIVE"

if [ "$PUBLISH" != "--publish" ]; then
  echo
  echo "Nessuna azione pubblica eseguita. Per pubblicare:"
  echo "  Scripts/release-atlas.sh $REV --publish"
  exit 0
fi

echo "→ Release GitHub dataset-r$REV"
gh release create "dataset-r$REV" "$ARCHIVE" web/public/dl/catalog.json web/public/dl/catalog.json.sig \
  --title "Atlante r$REV" --notes "Archivio dell'atlante r$REV e catalogo firmato."

echo "→ Commit di catalogo e firma"
git add web/public/dl/catalog.json web/public/dl/catalog.json.sig
git commit -m "Atlante r$REV: catalogo firmato" >/dev/null || true
git push -q

echo "→ Deploy del sito"
(cd web && vercel deploy --prod --archive=tgz >/dev/null)

echo "→ Prova del sito pubblicato"
node web/scripts/smoke.mjs https://anatomia3d.app
