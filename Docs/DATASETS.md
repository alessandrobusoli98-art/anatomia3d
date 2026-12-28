# Dati anatomici: provenienza, licenze, copertura reale

Anatomy 3D Pro non contiene mesh anatomiche nel repository: ci sono solo immagini
di anteprima rese dall'atlante (`web/public/preview`). La geometria
arriva da dataset esterni importati dall'utente, e ogni dataset importato
conserva nel proprio `manifest.json` provenienza, licenza, testo di attribuzione
e copertura misurata.

## BodyParts3D 4.0 — dataset di riferimento

| | |
|---|---|
| Autore | Database Center for Life Science (DBCLS), Giappone |
| Licenza | Creative Commons Attribution 4.0 International (CC BY 4.0) |
| Attribuzione | `BodyParts3D, © The Database Center for Life Science licensed under CC Attribution 4.0 International` |
| Origine | <https://dbarchive.biosciencedbc.jp/en/bodyparts3d/download.html> |
| Formato | 2.234 mesh Wavefront OBJ, una per *element file*, con albero di concetti FMA |

**Nota sulla licenza.** I commenti all'interno dei file OBJ citano ancora la
vecchia licenza CC BY-SA 2.1 Japan. La pagina ufficiale della licenza, aggiornata
al 25/02/2025, indica CC BY 4.0 e prevale. L'app registra nel manifest la licenza
dichiarata dalla pagina ufficiale.

### Cosa contiene davvero

Dopo l'importazione: **1.658 strutture selezionabili**, 3.390.665 vertici,
6.772.467 triangoli al livello di dettaglio pieno.

| Sistema | Strutture | | Sistema | Strutture |
|---|---:|---|---|---:|
| Arterie | 423 | | Organi di senso | 26 |
| Muscoli | 404 | | Cuore | 23 |
| Vene | 217 | | Apparato urogenitale | 18 |
| Scheletro | 215 | | Tendini | 6 |
| Sistema nervoso | 128 | | Sistema endocrino | 4 |
| Apparato digerente | 82 | | Cute e tessuti superficiali | 3 |
| Cartilagini | 49 | | Sistema linfatico | 1 |
| Legamenti | 32 | | Articolazioni | 1 |
| Apparato respiratorio | 26 | | | |

### Limiti di copertura da conoscere

Questi limiti appartengono al dataset, non all'app, e sono dichiarati
nell'interfaccia:

- **Sistema nervoso periferico quasi assente.** Sono presenti nervi orbitari e
  alcuni nervi cranici (ottico, trocleare, oftalmico, nasociliare, frontale,
  lacrimale, sopraorbitale, sopratrocleare, ciliari, rami dell'oculomotore).
  Nervi come ischiatico, mediano, ulnare, radiale e femorale non ci sono.
- **Muscolatura parziale.** 404 strutture muscolari, suddivise per capi e parti
  (capo lungo del bicipite, parte clavicolare del grande pettorale…). Mancano
  alcuni muscoli superficiali comuni, fra cui grande dorsale, retto
  dell'addome e massetere.
- **Legamenti e tendini scarsi.** 32 legamenti e 6 tendini: una frazione di
  quelli descritti in un atlante.
- **Sistema linfatico** rappresentato dalla sola milza; **articolazioni** come
  capsule e superfici articolari praticamente assenti.
- **Organi presenti** come concetti di raggruppamento: cuore, fegato, polmoni,
  reni, stomaco, milza, encefalo e midollo spinale si selezionano dall'albero
  anatomico, che li compone dalle strutture elementari.

### Accuratezza della nomenclatura e della classificazione

- I nomi inglesi e gli identificativi provengono dalla *Foundation Model of
  Anatomy* (FMA), lo standard su cui si basa la terminologia dei manuali
  moderni. Non vengono modificati.
- L'assegnazione di ogni struttura a sistema, regione e lato è calcolata dalla
  grammatica del termine anatomico (sostantivo principale, non modificatori) e
  verificata con regole indipendenti: `a3dtool audit` riporta **0 discordanze su
  944 strutture controllate e 0 strutture non classificate**.
- Nomi italiani e latini, descrizioni, origini, inserzioni, innervazioni,
  vascolarizzazioni e note cliniche sono contenuto redazionale del progetto
  (`Sources/AnatomyImport/Resources/curated_it_la.tsv`), scritto secondo la
  terminologia anatomica standard. Nell'interfaccia ogni campo porta l'etichetta
  `scheda` (redazionale) o `dataset` (dato importato). Le strutture senza scheda
  lo dichiarano invece di mostrare campi vuoti o inventati.
- **Nessuna geometria viene generata o corretta dall'app.** Le mesh sono quelle
  del dataset, con sole operazioni conservative: saldatura dei vertici
  coincidenti (tolleranza 0,02 mm), ricalcolo delle normali, generazione dei
  livelli di dettaglio, riorientamento rigido e conversione a millimetri.

### Orientamento e scala, ricavati dai dati

L'importatore non assume un sistema di coordinate: lo deduce confrontando i
baricentri di strutture note (omero destro contro sinistro per l'asse
latero-laterale, mandibola contro astragalo per quello cranio-caudale, mandibola
contro osso occipitale per quello antero-posteriore) e scrive il risultato nel
manifest. Con BodyParts3D 4.0 ne risulta un modello alto **1.730 mm**, con unità
originali in millimetri, riportato nello spazio canonico dell'app
(+X sinistra del soggetto, +Y superiore, +Z anteriore).

Le misurazioni dell'app sono quindi in millimetri reali del modello: resta una
misura sul dataset, non su un paziente.

## Licenza dei modelli derivati da Z-Anatomy

**tutti i modelli derivati da Z-Anatomy, modifiche e
ricostruzioni comprese, sono distribuiti sotto CC BY-SA 4.0**. Il pacchetto dei modelli si produce con
`a3dtool export-open-models`. Il codice è sotto Apache-2.0; le strutture
BodyParts3D restano CC BY 4.0.

**Le tre dichiarazioni della fonte** («Open source atlas of human anatomy»,
Okubo K. e Kervyn G., versione 1.0, 15 giugno 2021, doi:10.5281/zenodo.4953712):

- pagina Zenodo: CC BY 4.0;
- `Licence.txt` dentro lo zip: CC BY-SA 2.1 Japan, ripresa da BodyParts3D;
- repository GitHub `Z-Anatomy/Models-of-human-anatomy`: CC BY-SA 4.0.

**Perché la 4.0 le rispetta tutte.** L'articolo 5 della
[2.1 Japan](https://creativecommons.org/licenses/by-sa/2.1/jp/legalcode) permette
di usare le opere derivate sotto la stessa licenza o sotto un'altra licenza
Creative Commons con gli stessi elementi, e cita come esempio la versione più
recente. La sezione 3(b)(1) della
[4.0](https://creativecommons.org/licenses/by-sa/4.0/legalcode) chiede la stessa
versione o una successiva: tornare alla 2.1 non sarebbe quindi ammesso per ciò che
arriva come 4.0. La CC BY 4.0 lascia scegliere la licenza degli adattamenti. La
2.1 Japan vale ancora per le copie non modificate: i nostri modelli sono tutti
modificati. Il file `Z-Anatomy.blend` originale non viene ridistribuito.

**Quali strutture** (`GeometryLicense` e `AnatomyDB.shareAlikeConceptIDs()`):

- fonte `z-anatomy` e identificativi `ZA…`: impronte, muscoli, nervi, vasi,
  legamenti, lobi polmonari, aponeurosi;
- `TD…`, tendini separati lungo le impronte di Z-Anatomy, e `TB…`, raccordi che
  finiscono sul loro contorno. La forma dei `TD…` è di BodyParts3D: la scelta è
  prudenziale;
- ricostruzioni la cui descrizione cita Z-Anatomy, come il legamento rotuleo;
- ogni porzione ricavata da una di queste (relazione `carvedFrom`).

Nell'atlante pubblicato (r22.1) sono 865 su 2.655. **Regola per le ricostruzioni
nuove:** se usano una forma o un'impronta di Z-Anatomy come guida, la descrizione
deve citarlo, altrimenti la struttura non viene riconosciuta.

**A ogni nuova revisione dell'atlante** il pacchetto va rigenerato con
`a3dtool export-open-models --out <cartella>`, aggiungendo il testo della licenza,
e vanno aggiornati lo ZIP e `web/public/dl/open-models.json`. La build del sito si
ferma se il numero di modelli non coincide con le schede.

**App distribuite con DRM:** la licenza vieta misure tecnologiche che limitino i
diritti di chi riceve i modelli. L'app non li incorpora: li scarica da
anatomia3d.app, senza blocchi, dopo l'installazione.

## Altri dataset utilizzabili

- **Z-Anatomy** (<https://github.com/Z-Anatomy>) — atlante completo derivato da
  BodyParts3D, con copertura più ampia e nomenclatura latina. Già usato negli
  atlanti: vedi «Licenza dei modelli derivati da Z-Anatomy».
- Qualsiasi dataset in glTF, GLB, USD, USDZ, STL, PLY o OBJ con oggetti nominati
  separatamente.

## Come l'app tratta i dati importati

1. Lettura delle mesh e unione degli *element file* di uno stesso concetto.
2. Saldatura dei vertici, normali pesate sull'area, bounding box.
3. Generazione di 3 livelli di dettaglio per decimazione a cluster che conserva
   i vertici originali (il buffer dei vertici resta condiviso).
4. Riordino per sistema e regione, così che le strutture visibili insieme
   finiscano contigue e si disegnino in pochi draw call.
5. Scrittura di `geometry.a3dpack`: sezioni allineate alla pagina, mappate in
   memoria e usate dalla GPU senza copia.
6. Costruzione di `anatomy.sqlite`: strutture, concetti, due alberi gerarchici,
   copertura concetto→strutture, relazioni, indice full-text FTS5.
