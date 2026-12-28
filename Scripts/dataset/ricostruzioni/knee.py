import sys, os, json, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ligkit import *
SRC = ("Ricostruzione, non dato di un atlante: nessuna fonte aperta pubblica un modello tridimensionale di questa struttura. "
       "Le inserzioni sono punti delle ossa dell'atlante scelti secondo Gray's Anatomy (1918) e la voce di Wikipedia sull'articolazione "
       "del ginocchio; la forma segue le superfici delle ossa senza attraversarle.")
out = []
for side, lat, sIT, sITf in (("right", 2, "destro", "destra"), ("left", 1, "sinistro", "sinistra")):
    med = np.array([1.0, 0, 0]) if side == "right" else np.array([-1.0, 0, 0])
    lat_ = -med; ant = np.array([0, 0, 1.0]); up = np.array([0, 1.0, 0])
    F, T, Fi, Pa = (Bone.get(f"{side} {b}") for b in ("femur", "tibia", "fibula", "patella"))
    bones = [F, T, Fi, Pa]
    fmin = F.S[:, 1].min(); ttop = T.S[:, 1].max()
    distal = lambda S: S[:, 1] < fmin + 55
    epi_m = F.extreme(med, where=lambda S: (S[:, 1] > fmin + 15) & (S[:, 1] < fmin + 55))
    epi_l = F.extreme(lat_, where=lambda S: (S[:, 1] > fmin + 15) & (S[:, 1] < fmin + 55))
    tib_m = T.extreme(med, where=lambda S: (S[:, 1] < ttop - 48) & (S[:, 1] > ttop - 62), frac=0.15)
    fib_head = Fi.extreme(lat_, where=lambda S: S[:, 1] > Fi.S[:, 1].max() - 18, frac=0.2)
    # piatto tibiale e area intercondiloidea
    plateau = T.S[(T.S[:, 1] > ttop - 12) & (T.SN[:, 1] > 0.5)]
    c = plateau.mean(0)
    def on_tibia_top(p):
        near = T.S[np.linalg.norm(T.S[:, [0, 2]] - p[[0, 2]], axis=1) < 3]
        return near[near[:, 1].argmax()] if len(near) else T.nearest(p)[0]
    fc = F.S[distal(F.S)].mean(0)
    ant_ic = on_tibia_top(c + ant * 12)
    post_ic = T.extreme(-ant, where=lambda S: (np.abs((S - c) @ med) < 6) & (S[:, 1] > ttop - 14), frac=0.15)
    # Pareti della fossa intercondiloidea: campioni del femore distale vicini al
    # piano mediano della fossa (x del centro del piatto tibiale), dal lato del
    # condilo laterale per il crociato anteriore e del mediale per il posteriore.
    xc = c @ med
    box = (F.S[:, 1] > fmin + 10) & (F.S[:, 1] < fmin + 32)
    def wall(side_dir, zsel):
        off = (F.S - c) @ side_dir
        m = box & (off > 1.5) & (off < 16) & zsel(F.S)
        W = F.S[m]; o = off[m]
        W = W[o <= np.percentile(o, 25)]           # la superficie rivolta al centro
        return W[W[:, 1] >= np.percentile(W[:, 1], 50)].mean(0)
    zf = F.S[box][:, 2]; zmid = np.percentile(zf, 50)
    acl_f = wall(lat_, lambda S: S[:, 2] < zmid - 4)
    pcl_f = wall(med, lambda S: S[:, 2] > zmid + 2)
    pt_a = Bone.get(f"{side} patellar tendon on apex of patella").S.mean(0)
    pt_b = Bone.get(f"{side} patellar tendon on anterior tibial tuberosity").S.mean(0)
    parts = [
      (f"{side} tibial collateral ligament", f"legamento collaterale tibiale {sIT}", "Ligamentum collaterale tibiale",
       band([epi_m, (epi_m + tib_m) / 2 + med * 2, tib_m], bones, 11, 2.0, up=None),
       "Dall'epicondilo mediale del femore alla faccia mediale della tibia, 5–6 cm sotto la rima articolare: banda piatta e larga."),
      (f"{side} fibular collateral ligament", f"legamento collaterale fibulare {sIT}", "Ligamentum collaterale fibulare",
       band([epi_l, fib_head], bones, 5, 4, round_=True),
       "Cordone rotondo dall'epicondilo laterale del femore alla faccia laterale della testa della fibula."),
      (f"{side} anterior cruciate ligament", f"legamento crociato anteriore {sIT}", "Ligamentum cruciatum anterius",
       band([ant_ic, acl_f], [T], 10, 7, round_=True, clearance=0.2),
       "Dall'area intercondiloidea anteriore della tibia alla parte posteriore della faccia mediale del condilo laterale del femore."),
      (f"{side} posterior cruciate ligament", f"legamento crociato posteriore {sIT}", "Ligamentum cruciatum posterius",
       band([post_ic, pcl_f], [T], 12, 8, round_=True, clearance=0.2),
       "Dall'area intercondiloidea posteriore della tibia alla parte anteriore della faccia laterale del condilo mediale del femore."),
      (f"{side} patellar ligament", f"legamento rotuleo {sIT}", "Ligamentum patellae",
       band([pt_a, pt_b], [Pa, T], 24, 5, up=ant, flare=1.1),
       "Continuazione del tendine del quadricipite dall'apice della rotula alla tuberosità tibiale: va dall'una all'altra impronta di Z-Anatomy già nell'atlante."),
    ]
    medial_half = lambda S, s=med: ((S - c) @ s) > 3
    lateral_half = lambda S, s=lat_: ((S - c) @ s) > 3
    parts.append((f"{side} medial meniscus", f"menisco mediale {sIT}", "Meniscus medialis",
        meniscus(T, F, 1, 70, lat_, width=10, region=medial_half),
        "Cuneo a C sul condilo tibiale mediale, aperto verso l'area intercondiloidea: il bordo esterno è alto quanto lo spazio fra tibia e femore nel modello, quello interno sottile."))
    parts.append((f"{side} lateral meniscus", f"menisco laterale {sIT}", "Meniscus lateralis",
        meniscus(T, F, 1, 40, med, width=10, region=lateral_half),
        "Cuneo quasi ad anello sul condilo tibiale laterale, più chiuso del mediale: il bordo esterno è alto quanto lo spazio fra tibia e femore nel modello."))
    for en, it, la, (V, Fc), how in parts:
        out.append(entry(en, it, la, 4 if "menisc" not in en else 5, 8, lat, V, Fc, how + " " + SRC, "ginocchio (Gray's 1918)"))
        print(f"{en:40s} {len(V):6d} v {len(Fc):6d} t")
json.dump(out, open(f"{WORK}/knee.json", "w"))
