#!/bin/bash
# Crea un'immagine disco distribuibile da build/Anatomy3DPro.app
#
# Con le due variabili d'ambiente firma e autentica presso Apple, così il DMG
# si apre con un doppio clic invece di passare da Terminale:
#
#   export ANATOMY_SIGN_ID="Developer ID Application: Nome Cognome (TEAMID1234)"
#   export ANATOMY_NOTARY_PROFILE=anatomia3d
#
# Il profilo si crea una volta sola con una password specifica per l'app
# (appleid.apple.com → Accesso e sicurezza → Password per le app):
#
#   xcrun notarytool store-credentials anatomia3d \
#       --apple-id tua@email --team-id TEAMID1234 --password xxxx-xxxx-xxxx-xxxx
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/Anatomy3DPro.app"
DMG="$ROOT/build/Anatomy3DPro.dmg"
[ -d "$APP" ] || { echo "Prima esegui Scripts/make-app.sh"; exit 1; }

STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "Anatomy 3D Pro" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

if [ -n "${ANATOMY_SIGN_ID:-}" ]; then
    # L'app dentro l'immagine deve essere già firmata: qui si firma il
    # contenitore, che è ciò che l'utente scarica.
    if ! codesign --verify --strict "$APP" 2>/dev/null; then
        echo "L'app non è firmata con Developer ID. Riesegui make-app.sh con ANATOMY_SIGN_ID."
        exit 1
    fi
    echo "→ Firma dell'immagine"
    codesign --force --timestamp --sign "$ANATOMY_SIGN_ID" "$DMG"
fi

if [ -n "${ANATOMY_NOTARY_PROFILE:-}" ]; then
    echo "→ Autenticazione presso Apple (qualche minuto)"
    xcrun notarytool submit "$DMG" --keychain-profile "$ANATOMY_NOTARY_PROFILE" --wait
    # La graffetta incorpora l'esito nel file: così Gatekeeper lo accetta
    # anche su una macchina senza rete.
    xcrun stapler staple "$DMG"
    xcrun stapler validate "$DMG"
    echo "  autenticata: si apre con un doppio clic"
fi

echo "✓ $DMG"
du -sh "$DMG" | awk '{print "  dimensione: "$1}'
