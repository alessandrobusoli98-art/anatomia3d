import sys, os, json, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ligkit import *
SRC = ("Ricostruzione, non dato di un atlante: nessuna fonte aperta pubblica un modello tridimensionale di questa struttura. "
       "Le inserzioni sono punti delle ossa dell'atlante scelti secondo Gray's Anatomy (1918) e la voce di Wikipedia sull'articolazione "
       "dell'anca; la forma segue le superfici delle ossa senza attraversarle.")
out = []
for side, lat, sIT, sITf in (("right", 2, "destro", "destra"), ("left", 1, "sinistro", "sinistra")):
    med = np.array([1.0, 0, 0]) if side == "right" else np.array([-1.0, 0, 0]); lat_ = -med
    ant = np.array([0, 0, 1.0]); up = np.array([0, 1.0, 0])
    Hb, F = Bone.get(f"{side} hip bone"), Bone.get(f"{side} femur")
    bones = [Hb, F]
    dH, _ = F.tree.query(Hb.S); dF, _ = Hb.tree.query(F.S)
    A = Hb.S[dH < 7].mean(0); H = F.S[dF < 7].mean(0)          # acetabolo, testa del femore
    R = np.linalg.norm(F.S[dF < 7] - H, axis=1).mean() + 8      # raggio della testa (circa)
    top = F.S[:, 1].max()
    GT = F.extreme(lat_, where=lambda S: S[:, 1] > top - 45, frac=0.08)
    LT = F.extreme(med - ant * 0.6, where=lambda S: (S[:, 1] < top - 50) & (S[:, 1] > top - 90), frac=0.08)
    def front(level):
        return F.extreme(ant, where=lambda S: np.abs(S[:, 1] - level) < 4 & True, frac=0.15)
    it_up = F.extreme(ant + lat_ * 0.3, where=lambda S: np.abs(S[:, 1] - (GT[1] - 12)) < 5, frac=0.12)
    it_lo = F.extreme(ant + med * 0.4, where=lambda S: np.abs(S[:, 1] - (LT[1] + 6)) < 5, frac=0.12)
    aiis = Hb.extreme(ant, where=lambda S: (S[:, 1] > A[1] + 18) & (S[:, 1] < A[1] + 42) & (np.abs((S - A) @ med) < 25), frac=0.08)
    pub = Hb.nearest(A + med * 30 + ant * 10 - up * 6)[0]
    isch = Hb.nearest(A - ant * 24 - up * 14)[0]
    neck_post = F.extreme(-ant, where=lambda S: (np.abs(S[:, 1] - (GT[1] - 18)) < 5) & (((S - GT) @ med) > 12), frac=0.15)
    neck_base = (it_up + it_lo + neck_post) / 3
    axis = neck_base - H
    parts = []
    mid = (it_up + it_lo) / 2
    parts.append((f"{side} iliofemoral ligament", f"legamento ileofemorale {sIT}", "Ligamentum iliofemorale",
        merge(band([aiis, (aiis + it_up) / 2 + ant * 4, it_up], bones, 14, 3, clearance=1.5),
              band([aiis, (aiis + it_lo) / 2 + ant * 5, it_lo], bones, 14, 3, clearance=1.5)),
        "Legamento a Y davanti alla capsula: dalla spina iliaca anteroinferiore alle due estremità della linea intertrocanterica."))
    parts.append((f"{side} pubofemoral ligament", f"legamento pubofemorale {sIT}", "Ligamentum pubofemorale",
        band([pub, (pub + it_lo) / 2 + ant * 3 - up * 4, it_lo + med * 4], bones, 12, 2.5, clearance=1.5),
        "Dal ramo superiore del pube, vicino all'eminenza ileopettinea, alla parte inferiore del collo del femore."))
    parts.append((f"{side} ischiofemoral ligament", f"legamento ischiofemorale {sIT}", "Ligamentum ischiofemorale",
        band([isch, (isch + neck_post) / 2 - ant * 4 + up * 4, neck_post], bones, 13, 2.5, clearance=1.5),
        "Dalla faccia posteriore dell'ischio, sotto e dietro l'acetabolo, alla parte superiore e posteriore del collo del femore."))
    # capsula: dal margine dell'acetabolo alla base del collo
    try:
        r1 = ring_contour(Hb, F, 3.0, A, axis, bins=48, tol=1.5)
        r2 = ring_contour(F, Hb, np.linalg.norm(neck_base - A) * 0.55, H, axis, bins=48, tol=2.5,
                          where=lambda S: ((S - H) @ (axis / np.linalg.norm(axis))) > 5)
        parts.append((f"articular capsule of {side} hip joint", f"capsula articolare dell'anca {sITf}", "Capsula articularis articulationis coxae",
            sleeve(r1, r2, (A + neck_base) / 2, axis, bones, thick=1.8, bulge=2.0),
            "Manicotto fibroso dal margine dell'acetabolo alla base del collo del femore (davanti alla linea intertrocanterica, dietro a metà del collo); i legamenti ileofemorale, pubofemorale e ischiofemorale ne sono ispessimenti."))
    except ValueError as e:
        print("capsula:", e)
    # Testa del femore come sfera (minimi quadrati sui punti a contatto).
    Ph = F.S[dF < 10]
    Am = np.c_[2 * Ph, np.ones(len(Ph))]; sol, *_ = np.linalg.lstsq(Am, (Ph ** 2).sum(1), rcond=None)
    Hc = sol[:3]; Hr = np.sqrt(sol[3] + (Hc ** 2).sum())
    # Margine dell'acetabolo: punti dell'osso dell'anca a 2-4 mm dal femore,
    # per angolo attorno all'asse acetabolo→testa. Il buco più ampio è
    # l'incisura acetabolare: lì il labbro manca e c'è il legamento trasverso.
    ax2 = (Hc - A) / np.linalg.norm(Hc - A)
    u = np.cross(ax2, up); u /= np.linalg.norm(u); v = np.cross(ax2, u)
    m = (dH > 1.5) & (dH < 4.5); Rm = Hb.S[m]
    ang = np.arctan2((Rm - A) @ v, (Rm - A) @ u)
    bins = 72; pts = [None] * bins
    for k in range(bins):
        sel = (ang >= -np.pi + 2 * np.pi * k / bins) & (ang < -np.pi + 2 * np.pi * (k + 1) / bins)
        if sel.sum(): pts[k] = Rm[sel].mean(0)
    # incisura: la parte più bassa del margine, nel piano dell'acetabolo
    nd = -up - (-up @ ax2) * ax2; nd /= np.linalg.norm(nd)
    a_notch = np.arctan2(nd @ v, nd @ u)
    def bin_of(a): return int(((a + np.pi) / (2 * np.pi)) * bins) % bins
    half = int(round(25 / 360 * bins))
    kn = bin_of(a_notch)
    notch_bins = {(kn + d) % bins for d in range(-half, half + 1)}
    filled = [k for k in range(bins) if pts[k] is not None]
    for k in range(bins):
        if pts[k] is None:
            prev = max([j for j in filled if j < k], default=filled[-1] - bins); nxt = min([j for j in filled if j > k], default=filled[0] + bins)
            t = (k - prev) / (nxt - prev); pts[k] = pts[prev % bins] * (1 - t) + pts[nxt % bins] * t
    g1 = (kn + half + 1) % bins
    order = [(g1 + i) % bins for i in range(bins - len(notch_bins))]
    lab = np.array([pts[k] for k in order])
    for _ in range(3): lab[1:-1] = (lab[:-2] + 2 * lab[1:-1] + lab[2:]) / 4
    parts.append((f"{side} acetabular labrum", f"labbro acetabolare {sIT}", "Labrum acetabuli",
        band(list(lab[::2]), [F], 5, 4, round_=True, clearance=0.4, flare=1.0),
        "Anello fibrocartilagineo sul margine dell'acetabolo, interrotto in basso dall'incisura acetabolare."))
    e0, e1 = pts[(kn - half - 1) % bins], pts[g1]
    parts.append((f"{side} transverse acetabular ligament", f"legamento trasverso dell'acetabolo {sIT}", "Ligamentum transversum acetabuli",
        band([e0, (e0 + e1) / 2 + ax2 * 2, e1], [F], 6, 3, round_=True, clearance=0.4, flare=1.0),
        "Ponte fibroso sopra l'incisura acetabolare, fra i due estremi del margine: chiude in basso l'anello del labbro."))
    best = len(notch_bins)
    rim_r = np.linalg.norm(lab - A, axis=1).mean()
    notch_pt = Hb.nearest(A + nd * rim_r * 0.75)[0]
    dirf = (A - Hc) / np.linalg.norm(A - Hc)
    fovea = F.nearest(Hc + dirf * Hr)[0]
    # percorso sulla superficie della testa, dalla fovea verso l'incisura
    d0 = (fovea - Hc) / np.linalg.norm(fovea - Hc); d1 = (notch_pt - Hc) / np.linalg.norm(notch_pt - Hc)
    arc = [Hc + (d0 * (1 - t) + d1 * t) / np.linalg.norm(d0 * (1 - t) + d1 * t) * (Hr + 1.5) for t in np.linspace(0, 1, 6)]
    arc[-1] = notch_pt
    parts.append((f"ligament of head of {side} femur", f"legamento della testa del femore {sIT}", "Ligamentum capitis femoris",
        band(arc, [F], 6, 3, round_=True, clearance=0.3, flare=1.0),
        "Cordone appiattito dalla fovea della testa del femore all'incisura acetabolare e al legamento trasverso."))
    print(side, "testa: raggio %.1f mm, buco dell'incisura %d settori su %d, legamento della testa %.1f mm" % (Hr, best, bins, np.linalg.norm(fovea - notch_pt)))
    for en, it, la, (V, Fc), how in parts:
        out.append(entry(en, it, la, 4 if "labrum" not in en else 5, 5, lat, V, Fc, how + " " + SRC, "anca (Gray's 1918)"))
        print(f"{en:45s} {len(V):6d} v {len(Fc):6d} t")
    if side == "right":
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from viz import viz
        viz([o for o in out if o["nameEN"].startswith(("right", "articular capsule of right", "ligament of head of right"))], bones, (A + H) / 2,
            f"{os.environ.get('RDIR', '.')}/hip.png", half=80)
json.dump(out, open(f"{WORK}/hip.json", "w"))
