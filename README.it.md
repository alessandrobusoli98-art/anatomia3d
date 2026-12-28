# Anatomy 3D Pro

[English](README.md) · Italiano

![I muscoli svaniscono e lo scheletro si apre nelle sue ossa](Docs/images/atlas.gif)

**[Apri l'atlante nel browser](https://anatomia3d.app)** · **[Scarica per Mac](https://github.com/alessandrobusoli98-art/anatomia3d/releases/latest)** (macOS 15 o successivo, Apple Silicon, autenticata da Apple)

Atlante anatomico tridimensionale nativo per macOS. Swift, SwiftUI e un renderer
Metal scritto su misura. Esplora l'intero corpo umano passando da ossa a muscoli,
tendini, legamenti, nervi e vasi, isolando e sezionando ogni struttura.

![Scheletro, muscoli e vasi, con i muscoli al 35% di opacità](Docs/images/hero.png)

*Vista anteriore: scheletro, muscoli resi semitrasparenti, arterie e vene.
Immagine prodotta dal renderer dell'app con `a3dtool render`.*

## Cosa fa, oggi

- **2.655 strutture anatomiche separate e selezionabili** nell'atlante
  pubblicato: 1.658 importate da BodyParts3D 4.0 (CC BY 4.0), le altre derivate
  da Z-Anatomy (CC BY-SA 4.0) o ricostruite.
- **7,79 milioni di triangoli** in 3 livelli di dettaglio generati
  automaticamente, in un pack binario mappato in memoria.
- **Rendering a 2,6–8,0 ms per frame** a risoluzione retina 3024×1890 con MSAA 4×
  e occlusione ambientale (95° percentile; i 60 FPS ne richiedono 16,67). Nella
  finestra reale la vista gira a **119 FPS**, il limite del display, e scende a
  12 FPS a scena ferma per non consumare batteria.
- **Resa in HDR** con occlusione ambientale in spazio schermo, materiali
  distinti per sistema (osso liscio, muscolo con lucentezza fibrosa, vasi
  lucidi, nervi opachi) e compressione delle alte luci che conserva la
  saturazione dei tessuti. Tre livelli di qualità: Prestazioni, Standard,
  Alta definizione (MSAA 8×).
- **Interfaccia Liquid Glass**: su macOS 26 e successivi i comandi sospesi sul
  visualizzatore, le pastiglie di stato e i pulsanti usano il materiale vetro
  del sistema; sulle versioni precedenti ricadono sui materiali tradizionali.
- **Selezione esatta al pixel**: 207 strutture su 208 verificate con prova di
  andata e ritorno (proiezione di un punto della superficie → clic → stessa
  struttura); l'unico caso fuori è una lamina muscolare vista di taglio. Costo
  0,2–0,9 ms per clic, con un secondo tentativo più ampio per i vasi sottili.
- **Classificazione anatomica verificata**: 944 strutture controllate con regole
  indipendenti sulla nomenclatura, 0 discordanze, 0 strutture non classificate.
- **Sezione Biomeccanica**: 29 movimenti animati di spalla, gomito, polso,
  anca, ginocchio, caviglia, tronco e collo, con agonisti, antagonisti e
  stabilizzatori evidenziati, asse e piano di movimento, comandi di
  riproduzione e scheda con ampiezze e fonti. Stato, verifiche e limiti in
  [`Docs/BIOMECCANICA.md`](Docs/BIOMECCANICA.md).
- **Viste isolate con riferimenti di contesto**: attorno alla struttura
  isolata le ossa vicine restano come un velo che si dissolve con la
  distanza; un muscolo si isola con tendini e impronte di inserzione.
- **213 schede redazionali** in italiano con nome latino, descrizione, funzione,
  origine, inserzione, innervazione, vascolarizzazione e note cliniche;
  404 concetti di navigazione tradotti.

## Piattaforme

| | |
|---|---|
| **macOS** | 15 o successivo, Mac Apple Silicon. Tre pannelli affiancati, mouse, trackpad e tastiera. |
| **iPadOS** | 18 o successivo. Stessi tre pannelli, gesti multi-tocco. |
| **iOS** | 18 o successivo. Visualizzatore a tutto schermo, navigazione e scheda a scomparsa dal basso. |

Il motore di rendering, il database anatomico e la pipeline di importazione sono
gli stessi su tutte e tre: cambia solo il contenitore e il modo di ricevere
l'input. Su macOS 26 e iOS 26 l'interfaccia usa il materiale Liquid Glass del
sistema.

### Costruire per iPhone e iPad

```bash
cd iOS
xcodebuild -project Anatomy3DProiOS.xcodeproj -scheme Anatomy3DProiOS \
           -destination 'platform=iOS Simulator,name=iPhone 17' build
```

Il dataset va copiato nel contenitore dell'app, in
`Library/Application Support/Anatomy3DPro/datasets/`. Sul simulatore:

```bash
CONTAINER=$(xcrun simctl get_app_container booted com.raiseyouraudience.Anatomy3DPro data)
cp -R ~/Library/Application\ Support/Anatomy3DPro/datasets "$CONTAINER/Library/Application Support/Anatomy3DPro/"
```

Su dispositivo, la cartella si trasferisce dall'app File (la condivisione file è
attiva nel bundle).

## Requisiti di compilazione

macOS 15 o successivo, Mac Apple Silicon. Xcode 16+ (o i Command Line Tools) per
compilare. Nessun servizio di rete: dopo l'importazione del dataset l'app lavora
completamente offline.

## Installazione rapida

```bash
git clone https://github.com/alessandrobusoli98-art/anatomia3d.git
cd anatomia3d
Scripts/make-app.sh release          # produce build/Anatomy3DPro.app
open build/Anatomy3DPro.app
```

Al primo avvio l'app propone di scaricare l'atlante pubblicato da
<https://anatomia3d.app>. In alternativa si importa un dataset.

### Importare BodyParts3D

```bash
# 1. scarica i file dal Database Center for Life Science
mkdir -p ~/Downloads/bp3d && cd ~/Downloads/bp3d
BASE=https://dbarchive.biosciencedbc.jp/data/bodyparts3d/LATEST
for f in isa_parts_list_e.txt isa_inclusion_relation_list.txt isa_element_parts.txt \
         partof_parts_list_e.txt partof_inclusion_relation_list.txt partof_element_parts.txt; do
  curl -O "$BASE/$f"
done
curl -O "$BASE/isa_BP3D_4.0_obj_99.zip" && unzip -q isa_BP3D_4.0_obj_99.zip

# 2. importa (circa 8 secondi su M-series)
.build/release/a3dtool import-bodyparts3d --metadata ~/Downloads/bp3d --obj ~/Downloads/bp3d
```

Lo stesso si fa dall'interfaccia dell'app, scegliendo la cartella scaricata.

I dati importati finiscono in
`~/Library/Application Support/Anatomy3DPro/datasets/<id>/`
(`geometry.a3dpack`, `anatomy.sqlite`, `manifest.json`).

### Importare un altro dataset

```bash
a3dtool import --input ~/modelli/atlante.glb --id atlante --name "Atlante X" \
               --license "CC BY 4.0" --attribution "© Autore, CC BY 4.0" \
               --source "https://esempio.org"
```

Formati letti: glTF, GLB, USD, USDA, USDC, USDZ, STL, PLY, OBJ. Licenza e
attribuzione sono obbligatorie: ogni geometria distribuita resta tracciabile.

## Uso

| Gesto | Azione |
|---|---|
| Trascinamento | Rotazione a 360° |
| ⌥ o ⌃ + trascinamento, tasto destro, due dita | Spostamento |
| Scroll, pizzicamento | Zoom continuo |
| Clic | Seleziona la struttura |
| ⇧ + clic | Aggiunge alla selezione |
| ⌘ + clic | Toglie dalla selezione |
| Doppio clic | Centra la struttura |

Nella barra laterale, sette viste pronte — Superficie, Muscoli, Scheletro, Vasi,
Nervi, Visceri, Tutto — accendono in un clic la combinazione di sistemi giusta.
Sul bordo sinistro del visualizzatore, i sei gradini di profondità tolgono via
via cute, muscoli superficiali, tendini e vasi fino al solo scheletro.

| Tasto | Azione | | Tasto | Azione |
|---|---|---|---|---|
| `A` `P` `S` `L` `D` | Viste anteriore, posteriore, superiore, sinistra, destra | | `I` | Isola la selezione |
| `F` | Centra la selezione | | `H` | Nascondi la selezione |
| `R` | Ripristina la vista | | `G` | Sfuma le altre strutture |
| `M` | Misurazione | | `esc` | Deseleziona |

Dai menu: ⌘1…⌘6 viste, ⌘0 inquadra tutto, ⌘I isola, ⇧⌘I esci dall'isolamento,
⇧⌘S esporta immagine, ⇧⌘M misurazione.

## Sul web

L'atlante è pubblicato anche come sito: <https://anatomia3d.app>.

- una pagina per ogni struttura (`/s/FMA22558`) con scheda, modello 3D e dati
  strutturati per i motori di ricerca;
- pannello incorporabile (`/embed/FMA22558`) da mostrare dentro una
  conversazione o un'altra pagina;
- endpoint MCP (`/api/mcp`) che permette agli assistenti AI di cercare una
  struttura e aprirne il modello tridimensionale in linea.

Il codice del sito è in [web/](web/).

## Strumento a riga di comando

`a3dtool` usa lo stesso codice dell'app ed è incluso nel bundle
(`Anatomy3DPro.app/Contents/Resources/a3dtool`).

```
a3dtool import-bodyparts3d --metadata <dir> --obj <dir>   importa il dataset
a3dtool import --input <file|dir> …                       importa glTF/USD/STL/PLY/OBJ
a3dtool list | info | search <testo> | structure <FMAxxx> consultazione
a3dtool verify      coerenza fra pack geometrico e database
a3dtool audit       verifica incrociata nomenclatura ↔ sistema anatomico
a3dtool bench       prestazioni di rendering e selezione
a3dtool pick-test   precisione della selezione (prova di andata e ritorno)
a3dtool render      rendering fuori schermo in PNG
```

## Stato delle funzioni

**Complete:** navigazione 3D, occlusione ambientale e materiali per sistema,
interfaccia Liquid Glass, viste anatomiche pronte, selezione singola e multipla, isolamento,
trasparenza per sistema e per struttura, strati progressivi, piano di taglio
sagittale/trasversale/frontale, vista esplosa, modalità focus, ricerca full‑text,
albero gerarchico doppio (anatomico e per tipo), scheda anatomica, annotazioni,
segnalibri, viste salvate, misurazione 3D calibrata in millimetri, esportazione
PNG ad alta risoluzione, preferenze persistenti, LOD, frustum culling,
importazione glTF/USD/STL/PLY/OBJ.

**Non implementate:** quiz interattivi,
confronto affiancato destra/sinistra, etichette 3D ancorate alle strutture,
tagli con superficie di sezione chiusa (il piano taglia, non "riempie").

## Licenze

Il codice è distribuito con licenza [Apache 2.0](LICENSE); i testi delle schede
con CC BY 4.0. L'elenco completo delle fonti è in [NOTICE](NOTICE). La geometria anatomica distribuita con i dataset
importati resta soggetta alla propria licenza: per BodyParts3D, CC BY 4.0 con
attribuzione obbligatoria

> BodyParts3D, © The Database Center for Life Science licensed under CC Attribution 4.0 International

I modelli derivati da Z-Anatomy, comprese modifiche e ricostruzioni, seguono
CC BY-SA 4.0 (testo in [Docs/licenze](Docs/licenze/CC-BY-SA-4.0.txt)); il
pacchetto si produce con `a3dtool export-open-models`

> Z-Anatomy (Okubo K., Kervyn G.), doi:10.5281/zenodo.4953712, da BodyParts3D, © The Database Center for Life Science; modificati per Anatomia 3D, CC BY-SA 4.0

Dettagli e limiti di copertura in [Docs/DATASETS.md](Docs/DATASETS.md).
Architettura in [Docs/ARCHITECTURE.md](Docs/ARCHITECTURE.md).
