# Biomeccanica e viste isolate

Stato al 25 novembre 2026, versione 1.0.6 dell'app. Riguarda l'app nativa (macOS, iPadOS, iOS); il sito
non è toccato.

## Che cosa c'è

**Sezione Biomeccanica.** In cima alla navigazione un selettore passa da
«Atlante» a «Biomeccanica». La sezione elenca i movimenti per distretto,
anima lo scheletro e i muscoli che lo muovono, e ne mostra la scheda: azione,
articolazioni, piano e asse, ampiezza fisiologica, muscoli per ruolo,
semplificazioni dichiarate e fonti.

Comandi: riproduzione e pausa (barra spaziatrice), velocità 1×, ½×, ¼×,
ripetizione continua, scorrimento manuale con il cursore, ripristino
dell'inquadratura (R o doppio clic). Rotazione e zoom restano quelli
dell'atlante. Opzioni: scheletro, tendini, antagonisti, stabilizzatori, colori
dei ruoli (rosso agonisti, blu antagonisti, ambra stabilizzatori), asse
articolare e piano di movimento.

**Viste isolate.** Isolando una struttura restano in scena, come un velo che
si dissolve con la distanza, le ossa vicine e quelle su cui la struttura si
attacca. Un muscolo si isola insieme ai suoi tendini e alle impronte di
origine e inserzione; un tendine porta il suo muscolo come riferimento.
Accanto alla pastiglia «Isolamento» il comando «Contesto» mostra, nasconde e
regola l'opacità dei riferimenti. Con un piano di taglio attivo l'interno
delle strutture è reso come superficie di sezione (opaca, tratteggiata).

## Come funziona

| Parte | File |
|---|---|
| Scheletro in 36 segmenti rigidi, centri e assi articolari stimati dalle ossa | `Sources/AnatomyCore/Biomechanics/SkeletonRig.swift` |
| Catalogo dei movimenti, ruoli muscolari, fonti | `Sources/AnatomyCore/Biomechanics/MovementCatalog.swift` |
| Cinematica diretta, collegamento dei muscoli alle ossa | `Sources/AnatomyCore/Biomechanics/MotionSolver.swift` |
| Stato di scena (colori, ingombro del gesto), condiviso con `a3dtool` | `Sources/AnatomyRender/MotionPlayer.swift` |
| Deformazione dei vertici, dissolvenza del contesto, sezioni | `Sources/AnatomyRender/Resources/Shaders.metal` |
| Riferimenti di contesto e compagni dell'isolamento | `Sources/AnatomyRender/ContextReferences.swift` |
| Stato e comandi nell'app | `Sources/AnatomyUI/AppModel+Biomechanics.swift`, `BiomechanicsViews.swift` |

Le ossa seguono rigidamente il proprio segmento. Ogni muscolo, con i suoi
tendini, è un'unità sola fra il segmento dell'origine e quello
dell'inserzione; gli attacchi vengono dalle impronte dell'atlante o, dove
mancano, dalla parte del muscolo più vicina all'osso. Tre modi di deformazione:

- **a corda**: il muscolo si tende in linea retta fra origine e inserzione, si
  accorcia e si ingrossa a metà del ventre (flessori, rotatori, muscoli
  biarticolari);
- **avvolgente**: il muscolo gira attorno all'asse dell'articolazione restando
  alla stessa distanza, e si assottiglia o si ingrossa secondo la lunghezza
  del percorso (estensori che scavalcano gomito, ginocchio e anca, tendini
  trattenuti dai retinacoli di polso e caviglia);
- **a foglio**: ogni vertice segue l'osso a cui è più vicino, con un peso
  calcolato una volta per muscolo e passato allo shader in un buffer a parte
  (gran dorsale, grande pettorale, dentato, trapezio, romboidi, obliqui,
  pronatori, supinatore).

Il tratto in cui un muscolo a corda o avvolgente passa da un segmento
all'altro si ricava dalla posizione dell'articolazione lungo il muscolo, e
resta sempre fra origine e inserzione. La rotula segue la tibia attorno ai
condili (il legamento rotuleo non si allunga). Nella flessione della spalla
l'omero è orientato rispetto al tronco, così il braccio sale nel piano
sagittale mentre la scapola ruota. La posa è una sovrapposizione
(`AnatomyScene.motion`): lo stato dell'atlante resta intatto e uscendo dalla
sezione si ritrova la vista di prima.

Asse articolare e piano del movimento sono disegnati dal renderer nella
scena, nello stesso fotogramma: compaiono anche nelle immagini di
`a3dtool render`. I movimenti si preparano in secondo piano appena l'atlante
è caricato; aprirne uno richiede poi 16–17 ms.

**Regolatore di qualità** (`QualityGovernor`): durante un'animazione, se il
tempo per fotogramma resta sopra 15 ms per un terzo di secondo, il renderer
rinuncia in ordine a occlusione ambientale, ombre e grana delle fibre; le
restituisce dopo tre secondi sotto 8,5 ms.

## Matrice di copertura

29 movimenti animati su 39 previsti.

| Distretto | Movimento | Stato | Muscoli animati | Corda / avvolgenti | Limiti del modello |
|---|---|---|---|---|---|
| Spalla | Flessione della spalla | animato | 10 su 10 | 8 / 2 | – |
| Spalla | Estensione della spalla | animato | 11 su 11 | 8 / 3 | – |
| Spalla | Abduzione della spalla | animato | 9 su 9 | 8 / 1 | – |
| Spalla | Adduzione della spalla | animato | 6 su 6 | 5 / 1 | – |
| Spalla | Rotazione esterna della spalla | animato | 8 su 8 | 8 / 0 | – |
| Spalla | Rotazione interna della spalla | animato | 8 su 8 | 8 / 0 | – |
| Gomito e avambraccio | Flessione del gomito | animato | 5 su 5 | 3 / 2 | – |
| Gomito e avambraccio | Estensione del gomito | animato | 6 su 6 | 4 / 2 | – |
| Gomito e avambraccio | Pronazione dell'avambraccio | animato | 5 su 5 | 3 / 2 | – |
| Gomito e avambraccio | Supinazione dell'avambraccio | animato | 5 su 5 | 3 / 2 | – |
| Polso e mano | Flessione del polso | animato | 5 su 5 | 0 / 5 | – |
| Polso e mano | Estensione del polso | animato | 5 su 5 | 0 / 5 | – |
| Anca | Flessione dell'anca | animato | 8 su 8 | 7 / 1 | – |
| Anca | Estensione dell'anca | animato | 7 su 7 | 3 / 4 | – |
| Anca | Abduzione dell'anca | animato | 7 su 7 | 3 / 4 | – |
| Anca | Adduzione dell'anca | animato | 6 su 6 | 6 / 0 | – |
| Anca | Rotazione esterna dell'anca | animato | 7 su 7 | 7 / 0 | – |
| Anca | Rotazione interna dell'anca | animato | 7 su 7 | 7 / 0 | – |
| Ginocchio | Flessione del ginocchio | animato | 10 su 10 | 8 / 2 | – |
| Ginocchio | Estensione del ginocchio | animato | 7 su 7 | 5 / 2 | – |
| Caviglia e piede | Dorsiflessione della caviglia | animato | 5 su 5 | 0 / 5 | – |
| Caviglia e piede | Flessione plantare della caviglia | animato | 6 su 6 | 0 / 6 | – |
| Tronco | Flessione del tronco | animato | 12 su 12 | 12 / 0 | – |
| Tronco | Estensione del tronco | animato | 12 su 12 | 12 / 0 | – |
| Tronco | Inclinazione laterale del tronco (a destra) | animato | 8 su 8 | 8 / 0 | – |
| Tronco | Rotazione del tronco (a sinistra) | animato | 6 su 5 | 6 / 0 | – |
| Collo e testa | Flessione del collo | animato | 9 su 10 | 9 / 0 | «Lungo del collo» (sinistro): non trovato nell'atlante |
| Collo e testa | Estensione del collo | animato | 11 su 12 | 11 / 0 | «Lungo del collo» (sinistro): non trovato nell'atlante |
| Collo e testa | Rotazione del collo (a sinistra) | animato | 6 su 5 | 6 / 0 | – |
| Spalla | Elevazione e depressione della scapola | da sviluppare | – | – | – |
| Spalla | Protrazione e retrazione della scapola | da sviluppare | – | – | – |
| Polso e mano | Inclinazione radiale e ulnare del polso | da sviluppare | – | – | – |
| Polso e mano | Flessione ed estensione delle dita; opposizione del pollice | da sviluppare | – | – | – |
| Caviglia e piede | Inversione ed eversione del piede (sottoastragalica) | da sviluppare | – | – | – |
| Caviglia e piede | Flessione ed estensione delle dita del piede | da sviluppare | – | – | – |
| Collo e testa | Inclinazione laterale del collo | da sviluppare | – | – | – |
| Altri distretti | Apertura e chiusura della bocca (temporo-mandibolare) | da sviluppare | – | – | – |
| Altri distretti | Inspirazione ed espirazione (diaframma e intercostali) | da sviluppare | – | – | – |
| Altri distretti | Antiversione e retroversione del bacino | da sviluppare | – | – | – |

Distretti senza alcun movimento animato: mano (dita, pollice), piede (dita,
inversione ed eversione), scapola da sola, mandibola, respirazione, bacino.

## Fonti e stato di verifica

Consultate direttamente il 25 novembre 2026:

- **CDC, Normal Joint Range of Motion Study** (Soucie et al., *Haemophilia*
  2010): medie negli adulti di flessione della spalla, flessione ed estensione
  del gomito, pronazione, supinazione, flessione ed estensione dell'anca,
  flessione del ginocchio, dorsiflessione e flessione plantare della caviglia.
  <https://archive.cdc.gov/www_cdc_gov/ncbddd/jointrom/index.html>
- **OpenStax, Anatomy and Physiology 2e**, §11.5 e §11.6: azioni dei muscoli
  degli arti. Nessun contenuto riprodotto (licenza indicata sulle pagine:
  CC BY-NC-SA 4.0).
- **BodyParts3D** (CC BY 4.0) e **Z-Anatomy** (modificata, CC BY-SA 4.0): geometria e
  impronte di origine e inserzione.

Citate come riferimenti standard e **non consultate direttamente**: AAOS
(ampiezze di riferimento, riprese da fonti secondarie), Norkin e White, Gray's
Anatomy, Kapandji, Neumann, Inman et al. 1944, White e Panjabi.

| Contenuto | Stato |
|---|---|
| Ampiezze di spalla (flessione), gomito, avambraccio, anca (flessione, estensione), ginocchio, caviglia | **verificate** sulla tabella CDC; accanto resta il valore di riferimento AAOS |
| Ampiezze di estensione, abduzione e rotazioni della spalla, polso, abduzione, adduzione e rotazioni dell'anca, tronco, collo | valori AAOS da fonte secondaria: **da confermare** sull'edizione originale o su Norkin e White |
| Azioni di sovraspinato, sottospinato, piccolo rotondo, sottoscapolare, grande rotondo, coracobrachiale, bicipite, brachiale, brachioradiale, tricipite, pronatori, supinatore, flessori ed estensori del carpo, dentato anteriore, trapezio | **verificate** su OpenStax |
| Azioni di ileopsoas, grande gluteo, medio gluteo, tensore della fascia lata, rotatori esterni dell'anca, adduttori, quadricipite, sartorio, ischiocrurali, muscoli della gamba | **verificate** su OpenStax |
| Parti del deltoide (anteriore flette, posteriore estende), rotazione interna del grande pettorale, adduzione e rotazione interna del gran dorsale, abduzione e rotazione interna del piccolo gluteo, popliteo che sblocca il ginocchio | OpenStax non le riporta o le descrive diversamente: seguono l'anatomia classica (Gray), **da revisione specialistica** |
| Muscoli di tronco e collo (addominali, erettori, quadrato dei lombi, sternocleidomastoideo, scaleni, spleni, semispinale) | non verificati su una fonte consultata: **da revisione specialistica** |
| Ritmo scapolo-omerale 2:1 | **semplificazione didattica**: il rapporto varia lungo l'arco e fra le persone |
| Ripartizione del movimento fra le vertebre | **semplificazione didattica**: quote fisse ispirate a White e Panjabi; il torace è un blocco unico |
| Centri e assi articolari | **stime geometriche** dalle ossa del modello (testa omerale e femorale per approssimazione sferica, asse epicondilare, malleoli); assi fissi |

Ogni scheda dichiara le proprie semplificazioni (bacino e clavicola fermi,
assi fissi, mano e piede come blocchi).

## Inventario delle viste isolate

`a3dtool audit-views` esamina tutte le 2.655 strutture e scrive
[`inventario/viste-isolate.csv`](inventario/viste-isolate.csv): una riga per
struttura con superficie, spigoli aperti, componenti, facce piane, ingombro,
livelli di dettaglio, riferimenti di contesto, tendini e impronte, esito e
intervento.

| Esito | Strutture | Chi lo risolve |
|---|---|---|
| Integra | 780 | – |
| Integra a dettaglio pieno (i livelli ridotti la lacerano) | 724 | motore: in isolamento si usa sempre il livello pieno |
| Foglio di superficie (impronte di inserzione) | 338 | nessuno: è una superficie per natura |
| Aperta alla giunzione muscolo-tendinea | 275 | motore: muscolo e tendini si isolano insieme |
| Frammenti minori (isole sotto il 2% dell'area) | 231 | modello: da rimuovere |
| Più parti separate | 103 | verifica a vista: parti multiple per natura (intercostali, rami vascolari) o residui |
| Faccia piana di taglio | 98 | motore per la resa; da verificare se il taglio è voluto |
| Piccole aperture | 82 | modello: chiudere i fori |
| Superficie aperta | 24 | modello: chiudere la superficie |

Per 12 strutture l'ingombro registrato nel pack è sbagliato da 2 a 55 mm
(cornea e sclera destre, coroide destra, legamenti gleno-omerali medi, capsule
del ginocchio, legamento pubico superiore, quattro piccoli muscoli):
l'inquadratura ora lo ricalcola dai vertici. Tutte le 2.655 strutture trovano
almeno un riferimento di contesto.

Dei 480 muscoli, 128 hanno tendini separati, 125 un'impronta di origine, 119
di inserzione, 77 entrambe: per gli altri la continuità fino all'osso dipende
dalla sola geometria del ventre.

L'inventario è una verifica **automatica della geometria**: non sostituisce il
controllo a vista di ogni struttura, fatto finora solo a campione.

## Asset da correggere

- **Classificazione**: nello scheletro figurano strutture che non lo sono
  (lobo occipitale destro, lobulo parietale superiore destro, canalicoli e
  lago lacrimale, tarsi palpebrali). Il sistema è scritto anche nel pack:
  serve una nuova revisione dell'atlante.
- **Ingombri errati** delle 12 strutture elencate sopra: da ricalcolare nel pack.
- **«Arco dell'aorta» (FMA3768)**: la mesh è un tronco di cilindro con le
  estremità piane, non un arco. Da sostituire.
- **Lungo del collo**: manca il lato sinistro.
- **Fori, frammenti e superfici aperte**: 337 strutture nell'inventario.
- **Muscoli senza impronte**: 403 su 480 non hanno entrambe le impronte.
- **Per un realismo maggiore servono**: uno scheletro con mano e piede
  articolati dito per dito; percorsi muscolari con punti di passaggio (il
  gran dorsale attorno all'omero, il tibiale posteriore dietro il malleolo);
  texture dipinte al posto della grana procedurale; la cute deformabile.

## Prestazioni

`a3dtool render --benchmark`, MacBook Pro con Apple M5 Pro, 3024×1890, MSAA 4×,
occlusione ambientale, ombre; mediana su 119 fotogrammi con la telecamera in
rotazione.

| Scena | Mediana | Peggiore |
|---|---|---|
| Atlante, vista d'apertura (607 strutture) | 7,98 ms (125 FPS) | 15,12 ms |
| Biomeccanica, flessione del ginocchio (309 strutture) | 7,62 ms (131 FPS) | 11,28 ms |
| Biomeccanica, abduzione della spalla | 7,28 ms (137 FPS) | 9,48 ms |
| Biomeccanica, flessione del tronco | 7,88 ms (127 FPS) | 10,24 ms |
| Vista isolata con contesto | 6,80 ms (147 FPS) | 9,79 ms |

Sessione d'uso automatica (29 movimenti, alla risoluzione della vista):

| Piattaforma | Vista | Mediana | Movimento più lento | Peggior fotogramma |
|---|---|---|---|---|
| Mac, app 1.0.6 | 992×1504 | 2,90 ms | 3,99 ms | 6,04 ms |
| Simulatore iPhone 17 | 804×1748 | 2,21 ms | 3,41 ms | 4,30 ms |
| **iPhone 16 Pro (A18 Pro), dispositivo fisico** | 804×1748 | **6,98 ms** | 9,04 ms | 12,35 ms |
| Simulatore iPhone 17 | 804×1748 | 2,21 ms | 3,41 ms | 4,30 ms |
| Simulatore iPad Pro 11" | 1668×2420 | 2,21 ms | 3,09 ms | 7,14 ms |

Sull'iPhone 16 Pro la sessione supera tutti i 112 controlli e ogni movimento
resta sotto i 16,67 ms dei 60 fotogrammi al secondo, con la qualità piena (il
regolatore non è mai intervenuto). I simulatori usano la GPU del Mac: dicono
che l'app funziona su quei formati di schermo, non quanto è veloce il
dispositivo. Restano da misurare un iPad fisico e un iPhone più vecchio; se
un dispositivo non reggesse i 60 fotogrammi al secondo, il regolatore di
qualità abbassa la resa da solo. `Scripts/ios-device-session.sh` ripete la
misura su qualunque dispositivo collegato.

## Verifica

```bash
swift test                                                   # 64 test; con l'atlante installato anche geometria e movimenti
swift test -c release -Xswiftc -enable-testing --filter BiomechanicsTests   # gli stessi, in 4 secondi
a3dtool biomech-check [--joints] [--matrix] [--movement <id>]
a3dtool render --movement knee-flexion --excursion 0.5 --out prova.png
a3dtool render --structure FMA22558 --isolate --context --out soleo.png
a3dtool audit-views
ANATOMY_SESSION=1 build/Anatomy3DPro.app/Contents/MacOS/Anatomy3DPro   # sessione d'uso sul Mac
Scripts/ios-session.sh "iPhone 17"                           # sessione d'uso e schermate nel simulatore
Scripts/ios-device-session.sh                                # sessione d'uso su un dispositivo collegato
```

I test controllano che ognuno dei 29 movimenti vada nel verso giusto, che fra
i muscoli a corda gli agonisti si accorcino e gli antagonisti si allunghino,
che i punti del muscolo a contatto con le ossa di origine e inserzione vi
restino accanto lungo tutto il gesto (misurato sui vertici, con la formula
dello shader), che gli shader si compilino con le dimensioni condivise con
Swift e che il regolatore di qualità scenda e risalga senza oscillare. In CI,
dove l'atlante non è installato, girano i test su catalogo, shader e
regolatore.

La **sessione d'uso** (`AppModel+Session.swift`) gira dentro l'app vera:
entra in Biomeccanica, apre ognuno dei 29 movimenti, lo porta a fine corsa
con il cursore e ne misura il tempo per fotogramma, prova riproduzione,
rallentatore, ripetizione, opzioni, asse e piano, tasto spazio e ripristino
dell'inquadratura, torna all'atlante verificando che selezione, sistemi,
strutture nascoste e telecamera siano quelli di prima, poi isola un muscolo e
prova i riferimenti di contesto. 112 controlli, superati su Mac (app 1.0.6
impacchettata), iPhone 16 Pro fisico, simulatore iPhone 17 e simulatore
iPad Pro 11".

L'atlante normale è stato confrontato prima e dopo le modifiche agli shader:
vista predefinita e selezione identiche al pixel; con il piano di taglio
cambiano solo le superfici di sezione. Tutti i 29 movimenti sono stati
guardati a metà e a fine corsa nelle immagini di `a3dtool render`; le
schermate dei simulatori mostrano la sezione su iPhone e iPad.

## Problemi aperti

- **Prestazioni**: misurate su iPhone 16 Pro; mancano un iPad fisico e un
  iPhone meno recente (`Scripts/ios-device-session.sh`).
- **Vasti**: la parte distale, girando attorno ai condili, se ne scosta fino
  a 23 mm (il modello non conosce la forma dell'osso). È l'unica eccezione
  ammessa dal test sugli attacchi; tutti gli altri muscoli restano entro 14 mm.
- **Rotazioni**: i rotatori sono ora a corda e la loro lunghezza è verificata;
  il medio gluteo nella rotazione interna è escluso dal giudizio perché
  lavorano solo le sue fibre anteriori e la mesh è un pezzo unico.
- **Fogli a fibre oblique** (obliqui dell'addome): seguono il tronco senza
  mostrare l'accorciamento lungo le fibre, che la geometria non descrive.
- **Flessione profonda** di gomito e ginocchio: i muscoli a corda possono
  compenetrare l'osso vicino all'articolazione.
- **Prova a mano**: la sessione automatica esercita comandi e stato; gesti
  con le dita, VoiceOver e leggibilità su schermo vanno provati da una persona.
- In Biomeccanica selezione, misura, isolamento, vista esplosa e piano di
  taglio sono sospesi; lo stato dell'atlante resta intatto e torna uscendo.
- La pubblicazione della 1.0.6 (firma Developer ID, notarizzazione, DMG sul
  sito, catalogo firmato) non è stata eseguita: `build/Anatomy3DPro.app` è
  firmata ad-hoc.
