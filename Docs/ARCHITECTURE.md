# Architettura

Cinque moduli separati, come richiesto dalla specifica: rendering, database
anatomico, geometrie, interfaccia e logica di selezione non si conoscono fra
loro più dello stretto necessario.

```
AnatomyCore     modello dati, formato .a3dpack, database SQLite, preferenze
AnatomyImport   lettori OBJ / glTF-GLB / USD-STL-PLY, classificatore, pipeline
AnatomyRender   renderer Metal, telecamera, scena, selezione, esportazione
AnatomyUI       SwiftUI: tre pannelli, modello dell'app, verifica interfaccia
Anatomy3DProApp eseguibile dell'app
a3dtool         strumento a riga di comando (stesso codice dell'app)
```

`AnatomyCore` non importa Metal. `AnatomyRender` non importa SwiftUI tranne che
per il ponte `NSViewRepresentable`. `AnatomyImport` non conosce il renderer.

## Formato geometrico `.a3dpack`

Un solo file mappato in memoria, con sezioni allineate a 16 KB:

```
header 256 B · tabella strutture (104 B ciascuna) · vertici (32 B) · indici (4 B) · stringhe
```

- Il vertice porta posizione, normale e **indice della struttura**: tutta la
  scena sta in un unico buffer e l'identità di ogni triangolo viaggia con la
  geometria.
- Gli indici sono raggruppati **per livello di dettaglio**, e le strutture sono
  ordinate per sistema e regione: strutture adiacenti con lo stesso LOD hanno
  intervalli contigui e il renderer le accorpa in un solo draw call. Con lo
  scheletro e i muscoli visibili servono circa 113 draw call per 2,5 milioni di
  triangoli.
- `MTLDevice.makeBuffer(bytesNoCopy:)` costruisce i buffer GPU direttamente
  sulle pagine mappate: nessuna copia, nessuna duplicazione in memoria.

## Resa

La scena si disegna in HDR (`rgba16Float`) con antialiasing a campionamento
multiplo, la profondità viene risolta in una texture leggibile, l'occlusione
ambientale in spazio schermo si calcola a mezza risoluzione con sedici campioni
ruotati per pixel e una sfocatura bilaterale separabile, infine la composizione
applica l'occlusione alla componente diffusa e comprime le alte luci sulla sola
luminanza, per non spegnere la saturazione dei tessuti.

Ogni sistema anatomico porta i propri parametri di superficie — rugosità,
intensità speculare, sheen, traslucenza — così osso, muscolo, vaso e nervo si
distinguono anche a colori spenti. Il modello di illuminazione usa tre luci
agganciate alla telecamera, un termine emisferico e una diffusione *wrap* che
evita il terminatore netto tipico delle superfici plastiche.

## Ciclo di disegno

Ogni frame scrive solo il buffer delle proprietà per struttura (colore,
opacità, selezione, spostamento della vista esplosa): 32 byte per struttura,
53 KB in totale. La geometria non si tocca mai.

1. `AnatomyScene.buildFrame` calcola visibilità, opacità, LOD per dimensione
   proiettata, frustum culling e accorpamento degli intervalli (0,08–0,13 ms).
2. Sfondo a gradiente, poi passata opaca con scrittura di profondità, poi
   passata trasparente ordinata dal più lontano al più vicino senza scrittura
   di profondità.
3. Lo shader applica piani di taglio, esplosione, illuminazione a due luci con
   termine emisferico e evidenziazione della selezione.

Gli shader sono compilati all'avvio dal sorgente `Shaders.metal` incluso nel
bundle: il progetto si compila anche senza Metal Toolchain installato e il
sorgente resta leggibile accanto all'app.

## Selezione

Passo separato che disegna gli identificativi delle strutture in una texture
`r32Uint`, limitato a una finestra di 15×15 pixel attorno al cursore. Prima di
disegnare, la scena scarta sulla CPU ogni struttura la cui sfera proiettata non
tocca il cursore: restano poche decine di strutture invece di 1.658. Il livello
di dettaglio è lo stesso del disegno a schermo, così il risultato corrisponde
esattamente alla silhouette visibile. Costo misurato: 0,2–0,9 ms.

Il punto 3D esatto (per le misurazioni) non si legge dal depth buffer: si
calcola sulla CPU con un ray cast sui triangoli della sola struttura colpita.

## Database anatomico

SQLite con FTS5. Oltre alle strutture, due alberi gerarchici (PART-OF anatomico
e IS-A per tipo) e una tabella `concept_meshes` che mappa ogni concetto alle
strutture che lo compongono, ricavata dagli *element file* e non dalla
gerarchia: per questo selezionare "fegato" o "cuore" dall'albero funziona anche
quando il concetto non è antenato diretto delle strutture.

## Verifiche incluse

```bash
swift test                 # 13 test: formato, LOD, saldatura, normali, classificatore,
                           # contenuti redazionali, database, OBJ, telecamera, piani di taglio
a3dtool verify             # coerenza pack ↔ database, indici dentro i range
a3dtool audit              # nomenclatura ↔ sistema anatomico, con regole indipendenti
a3dtool bench              # prestazioni di rendering e selezione
a3dtool pick-test          # precisione della selezione, andata e ritorno
Anatomy3DPro --ui-snapshot out.png --size 1280x800
                           # impagina la finestra reale, salva l'immagine e segnala
                           # i contenuti che escono dai bordi
```
