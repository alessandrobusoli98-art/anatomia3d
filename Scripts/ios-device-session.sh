#!/bin/bash
# Sessione d'uso e misura delle prestazioni su un iPhone o iPad collegato.
#
#   Scripts/ios-device-session.sh ["nome del dispositivo"]
#
# Compila l'app firmata (serve il Team ID in iOS/Signing.xcconfig), la
# installa sul dispositivo e avvia la sessione automatica della sezione
# Biomeccanica: 29 movimenti, comandi, viste isolate e tempo per fotogramma
# di ognuno, questa volta sulla GPU vera del dispositivo. Il rapporto esce in
# console. Il dispositivo deve essere sbloccato e avere già l'atlante
# (alla prima apertura l'app lo scarica: avviarla una volta a mano).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE="app.anatomia3d"
NAME="${1:-}"

LIST="$(xcrun devicectl list devices 2>/dev/null | grep -E "physical" | grep -Ev "unavailable" || true)"
[ -n "$NAME" ] && LIST="$(echo "$LIST" | grep -F "$NAME" || true)"
ID="$(echo "$LIST" | head -1 | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}|[0-9A-F-]{36}' | head -1)"
[ -n "$ID" ] || { echo "Nessun dispositivo collegato e disponibile. Collega e sblocca l'iPhone, poi riprova."; exit 1; }
echo "→ Dispositivo $ID"

# Il progetto compila senza firma (basta per il simulatore): per il
# dispositivo la si chiede qui, con il Team ID di Signing.xcconfig.
TEAM="$(grep -E '^ANATOMY_TEAM_ID' "$ROOT/iOS/Signing.xcconfig" | sed -E 's/.*= *//')"
[ -n "$TEAM" ] || { echo "Manca ANATOMY_TEAM_ID in iOS/Signing.xcconfig."; exit 1; }
echo "→ Compilazione firmata (team $TEAM)"
(cd "$ROOT/iOS" && xcodebuild -project Anatomy3DProiOS.xcodeproj -scheme Anatomy3DProiOS -configuration Release \
    -destination "generic/platform=iOS" -derivedDataPath build/device -allowProvisioningUpdates \
    CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Automatic \
    CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM="$TEAM" build 2>&1 | grep -E "error:|BUILD FAILED" || true)
APP="$ROOT/iOS/build/device/Build/Products/Release-iphoneos/Anatomy3DPro.app"

echo "→ Installazione"
xcrun devicectl device install app --device "$ID" "$APP" >/dev/null

echo "→ Sessione (il rapporto compare qui sotto; termina da sola)"
xcrun devicectl device process launch --device "$ID" --terminate-existing --console \
    --environment-variables '{"ANATOMY_SESSION":"1","ANATOMY_SESSION_EXIT":"1"}' "$BUNDLE" 2>&1 | grep --line-buffered "SESSION" | sed 's/.*SESSION //'
