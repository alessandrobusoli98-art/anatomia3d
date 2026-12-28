# Muscoli assenti in BodyParts3D, da Z-Anatomy (r17)

BodyParts3D 4.0 non contiene questi muscoli:
- i muscoli mimici della faccia;
- i masticatori;
- gran dorsale, retto dell'addome, obliquo interno, trasverso dell'addome, piramidale, quadrato dei lombi, multifido, legamento inguinale;
- quadrato della pianta, estensore breve delle dita e interossei dorsali del piede;
- il lungo del collo destro.

Si prendono da Z-Anatomy (Okubo K., Kervyn G., CC BY-SA 4.0, doi:10.5281/zenodo.4953712). Sono 78 strutture, registrate come ricostruzioni.

Lo scheletro di Z-Anatomy non coincide con il nostro: la testa è spostata di circa 1 cm, il bacino e le gambe di 1,5–2 cm. Per questo i muscoli non si riportano con la sola trasformazione globale. Si deformano con un campo di spostamento ancorato:
1. a 139 coppie di ossa corrispondenti, con un ICP rigido per osso; le ossa con scarto mediano oltre 4 mm restano fuori;
2. ai muscoli presenti in entrambi gli atlanti che dopo il passo 1 restano entro 5 mm dal nostro.

Verifica su muscoli comuni (`validate.py`): il platisma passa da 6,0 a 1,6 mm di scarto mediano, l'ileopsoas da 6,5 a 3,5 mm.

Correzioni dopo la deformazione:
- I mimici stanno sotto la superficie esterna della cute, con 1,2 mm di margine.
- Retto, obliquo interno, trasverso e piramidale stanno sotto la faccia profonda dell'obliquo esterno. In BodyParts3D l'obliquo esterno comprende la lamina anteriore della guaina del retto.
- Al gran dorsale si toglie la parte che ricade sopra la lamina posteriore della fascia toracolombare. Lì il muscolo è aponeurotico e coincide con quella lamina.
- Gli oggetti oltre i 12.000 triangoli si alleggeriscono in Blender con una decimazione a collasso di spigoli. Molti fogli sottili restano al dettaglio pieno, e senza decimazione la scena dei muscoli su iPhone avrebbe preso circa 680.000 triangoli in più.

Non si separano i tendini dei muscoli nuovi:
- Z-Anatomy non ha le impronte dell'inserzione omerale del gran dorsale né di quella del temporale sul processo coronoideo.
- I mimici, per anatomia, si inseriscono nella cute.

## Procedura

```sh
export ZWORK=/percorso/di/lavoro; mkdir -p $ZWORK/z/ours $ZWORK/z/bones
B="blender -b Z-Anatomy.blend --python"
$B export-muscles.py -- $ZWORK/z/muscles.json
$B export-named.py -- "$(python3 -c 'import json;print("|".join(sorted(json.load(open("bonepairs.json")))))')" $ZWORK/z/bones-z.json
# vertici del nostro atlante: muscoli, tendini e legamenti in z/ours, ossa in z/bones
#   (comprese left humerus, left scapula, left clavicle, usate con le ossa destre di Z-Anatomy specchiate)
a3dtool dump-points <concetto> > ...
a3dtool dump-points FMA7163 --normals > $ZWORK/z/skin.json
a3dtool dump-points FMA13336 --normals > $ZWORK/z/n-FMA13336.json   # e FMA13337
a3dtool dump-points ZA8A832A > $ZWORK/z/ZA8A832A.json               # e ZA79DD9C
python3 validate.py anatomy.sqlite          # scrive z/anchors.npz e stampa la verifica
$B export-decimated.py -- "<sorgenti, separate da |>" $ZWORK/z/muscles-dec.json
python3 prepare.py anatomy.sqlite           # scrive z/import.json
a3dtool import-structures --input $ZWORK/z/import.json
```

Poi si eseguono i passi comuni del README principale: `districts`, `tree-links.py`, `reindex-search`, `full-detail`, `junctions`, `refresh-manifest`, `pack-dataset`.

`specs.py` elenca le strutture con nomi inglese, italiano e latino. In Z-Anatomy l'oggetto «Depressor labii superioris» sta sotto il labbro inferiore: è il depressore del labbro inferiore e si importa con quel nome.

## Aponeurosi epicranica (r18)

La galea era stata importata nella r13 con la sola trasformazione globale. Restava 5 mm sopra il cranio e staccata di 7–8 mm dai ventri occipitali.

Nella r18 `galea.py` la deforma con lo stesso campo dei muscoli. Il campo esclude dalle ancore i 78 muscoli importati, per restare identico a quello usato per loro. La decimazione la porta da 80.000 a 24.000 triangoli. La geometria si sostituisce con `a3dtool replace-geometry --input galea-replace.json`, che ricostruisce il pack nello stesso ordine e lascia validi gli indici del database. `import-structures`, invece, sposta in coda una struttura già presente.

## Confronto completo e seconda importazione (r19)

`export-all.py` esporta ogni oggetto di Z-Anatomy, mesh e curve con spessore, escluse etichette, regioni ed effetti. `compare-strict.py` e `candidates.py` lo confrontano con l'atlante in tre passaggi:
1. per tipo: legamenti contro legamenti, vasi contro vasi, nervi contro nervi, senza le ossa che farebbero da falso positivo;
2. per nome, normalizzato per lato, plurali, ordinali e grafie di Z-Anatomy;
3. per geometria tollerante, entro 6 mm.

Risultato:
- mancavano i nervi periferici degli arti, i legamenti di spalla, gomito, polso, mano e bacino, una ventina di vasi, il colon sigmoideo e l'ugola;
- su vasi, cuore e cervello BodyParts3D è più dettagliato di Z-Anatomy;
- nessun atlante aperto ha i legamenti di anca, ginocchio e caviglia.

`specs2.py` elenca le 280 strutture con nomi inglese, italiano e latino e il genere per l'accordo del lato. `prepare2.py` le deforma con lo stesso campo dei muscoli, a cui si aggiungono come ancore le falangi di mano destra e piedi. Per il lato sinistro di nervi e legamenti dell'arto superiore e del bacino usa un campo speculare: il lato destro specchiato viene portato sul sinistro con 318 coppie di ossa e muscoli destro/sinistro dell'atlante.

Qui non si corregge la posizione rispetto alla cute. La cute a doppia superficie inganna il controllo dentro/fuori negli arti e nelle cavità.

Due nomi di Z-Anatomy vanno corretti:
- il secondo «Lumbal plexus» parte dal sacro ed è il plesso sacrale;
- l'«Anterior cord» del plesso brachiale conserva il nome della fonte, perché dalla geometria non si può stabilire a quale fascicolo corrisponda.
