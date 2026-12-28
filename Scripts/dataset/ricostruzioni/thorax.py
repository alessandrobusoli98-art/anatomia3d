import sys, os, json, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ligkit import *
SRC = ("Ricostruzione, non dato di un atlante: nessuna fonte aperta pubblica un modello tridimensionale di questa struttura. "
       "Le inserzioni sono punti delle coste, delle vertebre e dello sterno dell'atlante scelti secondo Gray's Anatomy (1918) e la voce "
       "di Wikipedia sulle articolazioni costovertebrali e sternocostali; la forma segue le superfici delle ossa senza attraversarle.")
ORD = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth"]
up = np.array([0, 1.0, 0]); ant = np.array([0, 0, 1.0])
T = [Bone.get(f"{o} thoracic vertebra") for o in ORD]
stern = [Bone.get(n) for n in ("manubrium", "body of sternum")]
out = []
for side, lat, sIT in (("right", 2, "destro"), ("left", 1, "sinistro")):
    lat_ = np.array([-1.0, 0, 0]) if side == "right" else np.array([1.0, 0, 0])
    rad, ctr, scs = [], [], []
    for i, o in enumerate(ORD):
        R = Bone.get(f"{side} {o} rib")
        Tn = T[i]; Tu = T[i - 1] if i > 0 else None
        # testa della costa: il punto più vicino al corpo vertebrale
        d, _ = Tn.tree.query(R.S); head = R.S[d.argmin()]
        targets = [Tn.nearest(head + up * -6 + ant * 4)[0]]
        if Tu is not None and 1 <= i <= 9: targets.append(Tu.nearest(head + up * 6 + ant * 4)[0])
        targets.append((targets[0] + targets[-1]) / 2 + ant * 3)
        sup = [R, Tn] + ([Tu] if Tu is not None else [])
        for t in targets:
            if np.linalg.norm(t - head) > 4: rad.append(band([head, t], sup, 6, 1.2, clearance=0.4, flare=1.0))
        if i < 10:
            tp = Tn.extreme(lat_ - ant * 0.3, frac=0.04)       # apice del processo trasverso
            # faccia posteriore: dall'apice del processo trasverso alla parte non
            # articolare del tubercolo, più laterale
            tp_post = Tn.nearest(tp - ant * 3)[0]
            tub = R.nearest(tp + lat_ * 7 - ant * 3)[0]
            if np.linalg.norm(tub - tp_post) > 3: ctr.append(band([tp_post, tub], [R, Tn], 8, 2, clearance=0.4, flare=1.0, up=-ant))
        if i < 7:
            C = Bone.get(f"{side} {o} costal cartilage")
            st = min(stern, key=lambda b: b.tree.query(C.S)[0].min())
            d2, _ = st.tree.query(C.S); end = C.S[d2.argmin()]
            for dy in (7, -7):
                tgt = st.nearest(end + up * dy - lat_ * 8 + ant * 3)[0]
                scs.append(band([end + ant * 1.5, tgt], [C, st], 7, 1.0, clearance=0.4, flare=1.0, up=ant))
    out.append(entry(f"set of {side} radiate ligaments of heads of ribs", f"legamenti raggiati delle teste delle coste {sIT[:-1]}i", "Ligamenta capitis costae radiata", 4, 3, lat,
        *merge(*rad), "Fasci a ventaglio dalla faccia anteriore della testa di ogni costa ai corpi delle due vertebre con cui si articola e al disco fra di esse; alla prima, all'undicesima e alla dodicesima costa a una sola vertebra. " + SRC, "torace (Gray's 1918)"))
    out.append(entry(f"set of {side} costotransverse ligaments", f"legamenti costotrasversari {sIT[:-1]}i", "Ligamenta costotransversaria", 4, 6, lat,
        *merge(*ctr), "Dall'apice del processo trasverso di ciascuna delle prime dieci vertebre toraciche al tubercolo della costa corrispondente. " + SRC, "torace (Gray's 1918)"))
    out.append(entry(f"set of {side} radiate sternocostal ligaments", f"legamenti sternocostali raggiati {sIT[:-1]}i", "Ligamenta sternocostalia radiata", 4, 3, lat,
        *merge(*scs), "Fasci piatti a ventaglio dall'estremità mediale delle prime sette cartilagini costali alla faccia anteriore dello sterno. " + SRC, "torace (Gray's 1918)"))
    print(side, len(rad), "raggiati,", len(ctr), "costotrasversari,", len(scs), "sternocostali")
json.dump(out, open(f"{WORK}/thorax.json", "w"))
