# Strutture ricostruite da zero (r20)

Nessun atlante aperto contiene queste strutture: le ricostruisco qui, con le stesse regole delle aponeurosi (r14).
- **Inserzioni:** sono punti delle ossa dell'atlante, scelti secondo Gray's Anatomy (1918, pubblico dominio) e le voci di Wikipedia sulle singole articolazioni. Tutti i punti si ricavano dalla geometria: estremi lungo una direzione, pareti della fossa intercondiloidea, contatto fra due ossa, sezione mediana delle vertebre. Nessuna coordinata è scritta a mano.
- **Forma:**
  - le bande seguono un percorso che viene spinto fuori dalle ossa e lisciato; la faccia interna aderisce gradualmente alla superficie ossea;
  - le capsule sono manicotti fra due anelli presi sulla superficie delle ossa, a una distanza fissata dall'osso opposto;
  - i menischi sono cunei sul piatto tibiale, alti quanto lo spazio fra tibia e femore del modello;
  - le cartilagini sono strati sulle superfici rivolte all'osso opposto, spessi una frazione dello spazio articolare, con un massimo per articolazione.
- **Provenienza:** ogni struttura è registrata con `contentSource = reconstructed` e una descrizione che lo dichiara.

## File

| file | strutture |
|---|---|
| `knee.py` | collaterali, crociati, legamento rotuleo (fra le due impronte di Z-Anatomy), menischi |
| `hip.py` | ileofemorale, pubofemorale, ischiofemorale, capsula, labbro acetabolare, legamento trasverso, legamento della testa del femore |
| `ankle.py` | talofibulari, calcaneofibulare, quattro parti del deltoideo, tibiofibulari, legamento a molla, biforcato, plantare corto |
| `spine.py` | longitudinali anteriore e posteriore, sopraspinoso, nucale, interspinosi, gialli |
| `pelvis_tmj.py` | sacroiliaci anteriore e posteriore, ileolombare; legamento laterale, capsula, sfenomandibolare e stilomandibolare dell'ATM |
| `retinacula.py` | retinacoli estensori superiore e inferiore, dei flessori e dei peronieri alla caviglia; degli estensori al polso |
| `cartilage.py` | cartilagini articolari di spalla, gomito, polso, anca, ginocchio e caviglia |
| `thorax.py` (r21) | legamenti raggiati delle teste delle coste, costotrasversari, sternocostali raggiati |
| `capsules.py` (r21) | capsula del ginocchio (aperta davanti) e della caviglia |

## Procedura

```sh
export LIGWORK=/percorso/di/lavoro; mkdir -p $LIGWORK/mesh
for c in <ossa, cartilagini, muscoli e tendini>; do a3dtool dump-mesh $c > $LIGWORK/mesh/$c.json; done
for f in knee hip ankle spine pelvis_tmj retinacula cartilage thorax capsules; do python3 $f.py; done   # scrive $LIGWORK/<f>.json
# si uniscono i JSON e:
a3dtool import-structures --input tutto.json
```

Poi si eseguono i passi comuni del README principale.

## Cosa manca ancora

Due gruppi restano fuori:
- i legamenti delle singole articolazioni del tarso e del metatarso, oltre a quelli già costruiti;
- la fascia lata come guaina completa della coscia: il tratto ileotibiale c'è già.
