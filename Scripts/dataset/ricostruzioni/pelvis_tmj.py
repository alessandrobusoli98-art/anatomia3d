import sys, os, json, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ligkit import *
from viz import viz
G = lambda w: ("Ricostruzione, non dato di un atlante: nessuna fonte aperta pubblica un modello tridimensionale di questa struttura. "
       f"Le inserzioni sono punti delle ossa dell'atlante scelti secondo Gray's Anatomy (1918) e la voce di Wikipedia su {w}; "
       "la forma segue le superfici delle ossa senza attraversarle.")
out = []
up = np.array([0, 1.0, 0]); ant = np.array([0, 0, 1.0])
Sac = Bone.get("sacrum"); L5 = Bone.get("fifth lumbar vertebra"); Mand = Bone.get("mandible")
for side, lat, sIT in (("right", 2, "destro"), ("left", 1, "sinistro")):
    lat_ = np.array([-1.0, 0, 0]) if side == "right" else np.array([1.0, 0, 0]); med = -lat_
    Hb = Bone.get(f"{side} hip bone")
    # articolazione sacroiliaca: punti del sacro vicini all'ileo
    d, _ = Hb.tree.query(Sac.S); J = Sac.S[(d < 5) & (((Sac.S - Sac.S.mean(0)) @ lat_) > 0)]
    jc = J.mean(0); ys = np.percentile(J[:, 1], [20, 50, 80])
    asi, psi = [], []
    for y in ys:
        row = J[np.abs(J[:, 1] - y) < 6]
        if len(row) < 3: continue
        fa = row[row[:, 2].argmax()]; fp = row[row[:, 2].argmin()]
        sa = Sac.nearest(fa + med * 9)[0]; ia = Hb.nearest(fa + lat_ * 9)[0]
        sp = Sac.nearest(fp + med * 10 - ant * 4)[0]; ip = Hb.nearest(fp + lat_ * 10 - ant * 4)[0]
        asi.append(band([sa, fa + ant * 3, ia], [Sac, Hb], 13, 1.8, clearance=0.5, flare=1.0))
        psi.append(band([sp, fp - ant * 4, ip], [Sac, Hb], 14, 3, clearance=0.6, flare=1.0))
    out.append(entry(f"{side} anterior sacroiliac ligament", f"legamento sacroiliaco anteriore {sIT}", "Ligamentum sacroiliacum anterius", 4, 5, lat,
        *merge(*asi), "Lamina sottile davanti all'articolazione sacroiliaca, dalla faccia pelvica dell'ala del sacro al margine dell'ileo. " + G("l'articolazione sacroiliaca"), "bacino (Gray's 1918)"))
    out.append(entry(f"{side} posterior sacroiliac ligament", f"legamento sacroiliaco posteriore {sIT}", "Ligamentum sacroiliacum posterius", 4, 5, lat,
        *merge(*psi), "Fasci robusti dietro l'articolazione sacroiliaca, dalla faccia dorsale del sacro alla tuberosità iliaca e alla spina iliaca posteriore. " + G("l'articolazione sacroiliaca"), "bacino (Gray's 1918)"))
    tp = L5.extreme(lat_, frac=0.04)
    crest = Hb.nearest(tp + lat_ * 32 + up * 6 - ant * 6)[0]
    out.append(entry(f"{side} iliolumbar ligament", f"legamento ileolombare {sIT}", "Ligamentum iliolumbale", 4, 5, lat,
        *band([tp, (tp + crest) / 2 - up * 2, crest], [L5, Hb], 9, 3, clearance=0.6),
        "Dall'apice del processo trasverso della quinta lombare alla parte posteriore del labbro interno della cresta iliaca. " + G("il legamento ileolombare"), "bacino (Gray's 1918)"))
    # ATM: condilo della mandibola e fossa mandibolare del temporale
    Tm = Bone.get(f"{side} temporal bone"); Sp = Bone.get("sphenoid bone")
    side_sel = lambda S: ((S - Mand.S.mean(0)) @ lat_) > 25
    cond = Mand.extreme(up, where=lambda S: side_sel(S) & (S[:, 2] < Mand.S[:, 2].mean()), frac=0.04)
    dT, _ = Mand.tree.query(Tm.S)
    fossa = Tm.S[(dT < 6) & (np.linalg.norm(Tm.S - cond, axis=1) < 25)]
    fc = fossa.mean(0) if len(fossa) else cond + up * 4
    tub = Tm.extreme(ant + lat_ * 0.6, where=lambda S: (np.linalg.norm(S - fc, axis=1) < 18) & (S[:, 1] < fc[1] + 3), frac=0.15)
    neck = Mand.nearest(cond - up * 10 + lat_ * 4 - ant * 2)[0]
    out.append(entry(f"lateral ligament of {side} temporomandibular joint", f"legamento laterale dell'articolazione temporo-mandibolare {sIT}", "Ligamentum laterale articulationis temporomandibularis", 4, 1, lat,
        *band([tub, (tub + neck) / 2 + lat_ * 2, neck], [Mand, Tm], 8, 2, clearance=0.5),
        "Dal tubercolo articolare alla radice del processo zigomatico, obliquo in basso e indietro, al lato laterale e posteriore del collo del condilo. " + G("l'articolazione temporo-mandibolare"), "testa (Gray's 1918)"))
    try:
        axis = fc - cond
        r1 = ring_contour(Tm, Mand, 3.0, (fc + cond) / 2, axis, bins=36, tol=1.5, where=lambda S: np.linalg.norm(S - fc, axis=1) < 22)
        # collo del condilo: sezione orizzontale 9 mm sotto l'apice, per angolo
        sl = Mand.S[(np.abs(Mand.S[:, 1] - (cond[1] - 9)) < 1.5) & (np.linalg.norm(Mand.S[:, [0, 2]] - cond[[0, 2]], axis=1) < 16)]
        cc = sl.mean(0); ang = np.arctan2(sl[:, 2] - cc[2], sl[:, 0] - cc[0])
        u = np.cross(axis / np.linalg.norm(axis), [0, 1, 0] if abs(axis[1] / np.linalg.norm(axis)) < 0.9 else [1, 0, 0]); u /= np.linalg.norm(u)
        v = np.cross(axis / np.linalg.norm(axis), u); ctr = (fc + cond) / 2
        a2 = np.arctan2((sl - ctr) @ v, (sl - ctr) @ u)
        r2 = []
        for k in range(36):
            lo = -np.pi + 2 * np.pi * k / 36; sel = (a2 >= lo) & (a2 < lo + 2 * np.pi / 36)
            r2.append(sl[sel].mean(0) if sel.any() else None)
        idx = [i for i, p in enumerate(r2) if p is not None]
        for i, p in enumerate(r2):
            if p is None:
                prev = max([j for j in idx if j < i], default=idx[-1] - 36); nxt = min([j for j in idx if j > i], default=idx[0] + 36)
                t = (i - prev) / (nxt - prev); r2[i] = r2[prev % 36] * (1 - t) + r2[nxt % 36] * t
        r2 = np.array(r2)
        out.append(entry(f"articular capsule of {side} temporomandibular joint", f"capsula articolare dell'articolazione temporo-mandibolare {sIT[:-1]}a", "Capsula articularis articulationis temporomandibularis", 4, 1, lat,
            *sleeve(r1, r2, (fc + cond) / 2, axis, [Mand, Tm], thick=1.2, bulge=1.5),
            "Manicotto lasso dal contorno della fossa mandibolare e del tubercolo articolare al collo del condilo della mandibola. " + G("l'articolazione temporo-mandibolare"), "testa (Gray's 1918)"))
    except ValueError as e: print("capsula ATM:", e)
    # sfenomandibolare: spina dello sfenoide → lingula; stilomandibolare: processo stiloideo → angolo
    spine = Sp.nearest(cond + med * 14 - up * 2 + ant * 2)[0]
    ramus_med = Mand.S[side_sel(Mand.S) & (Mand.S[:, 1] < cond[1] - 22) & (Mand.S[:, 1] > cond[1] - 38)]
    ling = ramus_med[((ramus_med - Mand.S.mean(0)) @ lat_).argmin()]
    out.append(entry(f"{side} sphenomandibular ligament", f"legamento sfenomandibolare {sIT}", "Ligamentum sphenomandibulare", 4, 1, lat,
        *band([spine, ling], [Mand], 6, 1.5, clearance=0.5),
        "Nastro sottile dalla spina dello sfenoide alla lingula del forame mandibolare, medialmente al ramo. " + G("l'articolazione temporo-mandibolare"), "testa (Gray's 1918)"))
    sty = Tm.extreme(-up, where=lambda S: (np.linalg.norm(S[:, [0, 2]] - cond[[0, 2]], axis=1) < 30) & (((S - cond) @ med) > 2), frac=0.03)
    angle = Mand.extreme(-up - ant, where=side_sel, frac=0.03)
    out.append(entry(f"{side} stylomandibular ligament", f"legamento stilomandibolare {sIT}", "Ligamentum stylomandibulare", 4, 1, lat,
        *band([sty, angle], [Mand], 6, 1.5, clearance=0.5),
        "Dall'apice del processo stiloideo al margine posteriore del ramo, vicino all'angolo della mandibola. " + G("l'articolazione temporo-mandibolare"), "testa (Gray's 1918)"))
    print(side, "stiloide→angolo %.0f mm, spina→lingula %.0f mm" % (np.linalg.norm(sty - angle), np.linalg.norm(spine - ling)))
json.dump(out, open(f"{WORK}/pelvis_tmj.json", "w")); print(len(out), "strutture")
