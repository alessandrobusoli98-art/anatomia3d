#!/bin/bash
# Sessione d'uso automatica della sezione Biomeccanica su un simulatore.
#
#   Scripts/ios-session.sh "<nome del simulatore>" [cartella per le immagini]
#
# Compila l'app, la installa nel simulatore, vi copia l'atlante installato sul
# Mac, esegue la sessione (29 movimenti, comandi, viste isolate, tempi per
# fotogramma), stampa il rapporto e salva due schermate della sezione.
# I tempi di un simulatore usano la GPU del Mac: non dicono quanto è veloce un
# iPhone vero. Per un dispositivo collegato: Scripts/ios-device-session.sh.
set -euo pipefail

SIM="${1:?uso: Scripts/ios-session.sh \"iPhone 17\" [cartella immagini]}"
OUT="${2:-$(pwd)}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE="app.anatomia3d"
DATASETS="$HOME/Library/Application Support/Anatomy3DPro/datasets"
[ -d "$DATASETS" ] || { echo "Nessun atlante installato sul Mac: $DATASETS"; exit 1; }

UDID="$(xcrun simctl list devices available | grep -F "$SIM (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')"
[ -n "$UDID" ] || { echo "Simulatore non trovato: $SIM"; exit 1; }

APP="$ROOT/iOS/build/sim/Build/Products/Release-iphonesimulator/Anatomy3DPro.app"
if [ ! -d "$APP" ] || [ -n "${REBUILD:-}" ]; then
  echo "→ Compilazione per il simulatore"
  (cd "$ROOT/iOS" && xcodebuild -project Anatomy3DProiOS.xcodeproj -scheme Anatomy3DProiOS -configuration Release \
      -destination 'generic/platform=iOS Simulator' -derivedDataPath build/sim build >/dev/null)
fi

echo "→ Avvio di $SIM"
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
xcrun simctl install "$UDID" "$APP"

DATA="$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)"
DEST="$DATA/Library/Application Support/Anatomy3DPro"
if [ ! -f "$DEST/datasets/bodyparts3d-4.0/geometry.a3dpack" ]; then
  echo "→ Copia dell'atlante nel simulatore"
  mkdir -p "$DEST/datasets"
  rsync -a --exclude '*-wal' --exclude '*-shm' --exclude 'backup-*' --exclude '.*' "$DATASETS/bodyparts3d-4.0" "$DEST/datasets/"
fi
if [ -z "${SCREENSHOTS_ONLY:-}" ]; then
  rm -f "$DEST/session-report.txt"
  echo "→ Sessione"
  SIMCTL_CHILD_ANATOMY_SESSION=1 xcrun simctl launch "$UDID" "$BUNDLE" >/dev/null
  for _ in $(seq 1 240); do
    [ -f "$DEST/session-report.txt" ] && break
    sleep 2
  done
  [ -f "$DEST/session-report.txt" ] || { echo "La sessione non ha prodotto il rapporto entro 8 minuti."; exit 1; }
  cat "$DEST/session-report.txt"
fi

# Schermate: la sezione a metà di un gesto e una vista isolata con contesto.
NAME="$(echo "$SIM" | tr ' ()' '---' | tr -s '-')"
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
SIMCTL_CHILD_ANATOMY_MOVEMENT=knee-flexion SIMCTL_CHILD_ANATOMY_PHASE=0.30 xcrun simctl launch "$UDID" "$BUNDLE" >/dev/null
sleep 12
xcrun simctl io "$UDID" screenshot "$OUT/sessione-$NAME-biomeccanica.png" >/dev/null 2>&1
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
SIMCTL_CHILD_ANATOMY_SELECT=FMA22558 SIMCTL_CHILD_ANATOMY_ISOLATE=1 xcrun simctl launch "$UDID" "$BUNDLE" >/dev/null
sleep 12
xcrun simctl io "$UDID" screenshot "$OUT/sessione-$NAME-isolata.png" >/dev/null 2>&1
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
echo "Schermate in $OUT"
grep -q "ESITO: tutti i controlli superati" "$DEST/session-report.txt"
