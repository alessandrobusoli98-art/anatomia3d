#!/bin/bash
# Costruisce Anatomy3DPro.app a partire dal pacchetto SwiftPM.
#
#   Scripts/make-app.sh [debug|release]
#
# Il risultato è in build/Anatomy3DPro.app, firmato ad-hoc e avviabile.
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
APP="$ROOT/build/Anatomy3DPro.app"
VERSION="1.0.6"
BUILD_NUMBER="$(date +%Y%m%d%H%M)"

# L'icona si rigenera dall'artwork: resta allineata alla sorgente.
if [ -f "$ROOT/Resources/AppIcon-source.png" ]; then
    echo "→ Icona"
    swift "$ROOT/Scripts/make-icon.swift" "$ROOT" 2>/dev/null | tail -1
fi

echo "→ Compilazione ($CONFIG)"
swift build -c "$CONFIG" --product Anatomy3DPro
swift build -c "$CONFIG" --product a3dtool

echo "→ Costruzione del bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/Anatomy3DPro" "$APP/Contents/MacOS/Anatomy3DPro"
cp "$BIN_DIR/a3dtool" "$APP/Contents/Resources/a3dtool"

# I bundle di risorse di SwiftPM (shader, contenuti redazionali) vanno
# accanto all'eseguibile: Bundle.module li cerca nel bundle dell'app.
for b in "$BIN_DIR"/*.bundle; do
    [ -e "$b" ] || continue
    cp -R "$b" "$APP/Contents/Resources/"
done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Anatomy 3D Pro</string>
    <key>CFBundleDisplayName</key><string>Anatomy 3D Pro</string>
    <key>CFBundleIdentifier</key><string>com.raiseyouraudience.Anatomy3DPro</string>
    <key>CFBundleExecutable</key><string>Anatomy3DPro</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.education</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
    <key>NSHumanReadableCopyright</key>
    <string>Geometria anatomica: BodyParts3D, © The Database Center for Life Science, CC BY 4.0; parti derivate da Z-Anatomy (Okubo K., Kervyn G.), modificate, CC BY-SA 4.0, scaricabili da anatomia3d.app/open-models.</string>
</dict>
</plist>
PLIST

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

# Con ANATOMY_SIGN_ID si firma con il certificato Developer ID e il runtime
# irrobustito, i due requisiti della autenticazione Apple. Senza, resta la
# firma ad-hoc di prima: l'app si avvia in locale e Gatekeeper la blocca
# altrove.
#
#   export ANATOMY_SIGN_ID="Developer ID Application: Nome Cognome (TEAMID1234)"
#
# Gli eseguibili annidati vanno firmati prima del bundle che li contiene,
# altrimenti la firma esterna copre file che cambiano subito dopo. --deep non
# va usato: Apple lo sconsiglia da tempo e non applica il runtime irrobustito
# ai binari interni.
if [ -n "${ANATOMY_SIGN_ID:-}" ]; then
    echo "→ Firma Developer ID"
    codesign --force --options runtime --timestamp \
        --sign "$ANATOMY_SIGN_ID" "$APP/Contents/Resources/a3dtool"
    codesign --force --options runtime --timestamp \
        --sign "$ANATOMY_SIGN_ID" "$APP"
    codesign --verify --strict --verbose=1 "$APP"
else
    echo "→ Firma ad-hoc (senza ANATOMY_SIGN_ID)"
    codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "  (firma non riuscita: l'app resta avviabile in locale)"
fi

echo "✓ $APP"
du -sh "$APP" | awk '{print "  dimensione bundle: "$1}'
