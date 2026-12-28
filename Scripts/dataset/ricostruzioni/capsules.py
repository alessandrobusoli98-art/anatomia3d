import sys, os, json, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ligkit import *
G = lambda w: ("Ricostruzione, non dato di un atlante: nessuna fonte aperta pubblica un modello tridimensionale di questa struttura. "
       f"Gli attacchi sono anelli sulle ossa dell'atlante attorno alle superfici articolari, secondo Gray's Anatomy (1918) e la voce di Wikipedia su {w}; "
       "il manicotto segue le ossa senza attraversarle.")
up = np.array([0, 1.0, 0]); ant = np.array([0, 0, 1.0])
out = []
for side, lat, sITf in (("right", 2, "destra"), ("left", 1, "sinistra")):
    F, T, Fi, Pa, Ta = (Bone.get(f"{side} {b}") for b in ("femur", "tibia", "fibula", "patella", "talus"))
    # ginocchio: dal margine del piatto tibiale ai condili, aperto davanti (rotula e legamento rotuleo)
    ttop = T.S[:, 1].max(); fmin = F.S[:, 1].min()
    c = np.r_[T.S[T.S[:, 1] > ttop - 12].mean(0)[[0]], (ttop + fmin) / 2, T.S[T.S[:, 1] > ttop - 12].mean(0)[[2]]]
    c = np.array([c[0], c[1], c[2]])
    r_t = ring_contour(T, F, 4.0, c, up, bins=48, tol=2.0, where=lambda S: S[:, 1] > ttop - 14, outer=True)
    r_f = ring_contour(F, T, 14.0, c, up, bins=48, tol=3.0, where=lambda S: S[:, 1] < fmin + 35, outer=True)
    out.append(entry(f"articular capsule of {side} knee joint", f"capsula articolare del ginocchio {sITf}", "Capsula articularis articulationis genus", 4, 8, lat,
        *sleeve(r_t, r_f, c, up, [F, T, Fi], thick=1.6, bulge=2.5, open_dir=ant, open_deg=110),
        "Manicotto fibroso dai margini dei condili del femore ai margini del piatto tibiale; davanti manca, sostituito dalla rotula, dal legamento rotuleo e dai retinacoli. " + G("l'articolazione del ginocchio"), "ginocchio (Gray's 1918)"))
    # caviglia: dal margine della superficie articolare di tibia e fibula all'astragalo
    TF = Merged(f"{side} tibia+fibula", T, Fi)
    tmin = T.S[:, 1].min()
    c2 = np.array([*Ta.S.mean(0)[[0]], tmin - 3, *Ta.S.mean(0)[[2]]]); c2 = np.array([c2[0], c2[1], c2[2]])
    r_tf = ring_contour(TF, Ta, 3.0, c2, up, bins=40, tol=1.5, where=lambda S: S[:, 1] < tmin + 14, outer=True)
    r_ta = ring_contour(Ta, TF, 9.0, c2, up, bins=40, tol=2.5, outer=True)
    out.append(entry(f"articular capsule of {side} ankle joint", f"capsula articolare della caviglia {sITf}", "Capsula articularis articulationis talocruralis", 4, 8, lat,
        *sleeve(r_tf, r_ta, c2, up, [T, Fi, Ta], thick=1.2, bulge=2.0),
        "Manicotto sottile dai margini delle superfici articolari di tibia e fibula a quelli dell'astragalo, rinforzato ai lati dai legamenti collaterali. " + G("l'articolazione della caviglia"), "caviglia (Gray's 1918)"))
    print(side, "capsule fatte")
json.dump(out, open(f"{WORK}/capsules.json", "w"))
