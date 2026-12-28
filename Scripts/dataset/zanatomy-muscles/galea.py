import sys, os, json, re, hashlib, sqlite3, collections, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from warp import Warp, S
from specs import PAIRED, ONLY_RIGHT, UNPAIRED, LIGAMENTS, FACE
from scipy.spatial import cKDTree
DB = sys.argv[1]
db = sqlite3.connect(DB)
rng = np.random.default_rng(1)

Zall = json.load(open(f"{S}/z/muscles.json"))
# Le mesh da importare nella versione alleggerita (decimazione a collasso di
# spigoli in Blender, al massimo ~20.000 triangoli per oggetto); le ancore
# usano le originali.
_dec = {z["source"]: z for z in json.load(open(f"{S}/z/muscles-dec.json"))}
Zimp = [_dec.get(z["source"], z) for z in Zall]
def arr(z): return np.array(z["positions"], dtype=np.float64).reshape(-1, 3)

# --- ancore ossee
A = np.load(f"{S}/z/anchors.npz"); bsrc, bdisp = A["src"], A["disp"]
W0 = Warp(bsrc, bdisp)

# --- ancore muscolari: muscoli presenti in entrambi gli atlanti
ours = {}
_new = {x["conceptID"] for x in json.load(open(f"{S}/z/import.json"))}
for c, n, lat in db.execute("select concept_id, name_en, laterality from structures where mesh_index is not null and system in (2,3)"):
    if c in _new: continue
    k = re.sub(r'\b(right|left)\b ?', '', n.lower()).replace(' of ', ' ').strip()
    ours[(k, lat)] = c
def zkey(name):
    b = re.sub(r"(\.(l|r))?(\.\d+)?'?(\.(l|r))?$", "", name).lower()
    return b.replace(' muscles', '').replace(' muscle', '').replace(' of ', ' ').strip()
soft_src, soft_disp, used = [], [], []
for z in Zall:
    P = arr(z); lat = 2 if P[:, 0].mean() < 0 else 1
    c = ours.get((zkey(z["source"]), lat))
    if not c: continue
    O = np.array(json.load(open(f"{S}/z/ours/{c}.json")))
    if len(P) > 1500: P = P[rng.choice(len(P), 1500, replace=False)]
    Q = W0(P)
    d, k = cKDTree(O).query(Q)
    if np.median(d) > 5: continue
    keep = d < 6
    soft_src.append(P[keep]); soft_disp.append(O[k[keep]] - P[keep]); used.append((z["source"], c, round(float(np.median(d)), 1)))
print("ancore muscolari da", len(used), "muscoli,", sum(len(x) for x in soft_src), "punti")
W = Warp(np.concatenate([bsrc] + soft_src), np.concatenate([bdisp] + soft_disp))

# --- cute (con normali) per i mimici
skin = np.array(json.load(open(f"{S}/z/skin.json")))
# La cute del dataset ha due superfici, esterna e interna, con normali
# opposte: si tiene solo l'esterna, la cui normale si allontana dal centro
# della sezione del corpo a quella quota (testa e tronco).
sc, sn = skin[:, :3], skin[:, 3:]
outer = np.zeros(len(sc), bool)
for y0 in range(-60, 870, 10):
    sl = np.where((sc[:, 1] >= y0) & (sc[:, 1] < y0 + 10) & (np.abs(sc[:, 0]) < 200))[0]
    if len(sl) == 0: continue
    cen = np.array([0.0, 0.0, np.median(sc[sl, 2])])
    v = sc[sl] - cen; v[:, 1] = 0
    outer[sl] = (v * sn[sl]).sum(1) > 0
oc, on = sc[outer], sn[outer] / np.linalg.norm(sn[outer], axis=1, keepdims=True)
skinT = cKDTree(oc)
print("vertici della cute esterna:", outer.sum(), "su", len(sc))
def under_skin(P, margin):
    """Riporta sotto la cute esterna i punti che la oltrepassano o la sfiorano."""
    d, k = skinT.query(P)
    h = ((P - oc[k]) * on[k]).sum(1)          # >0 fuori dalla cute
    bad = (h > -margin) & (d < 25)
    P = P.copy(); P[bad] -= on[k[bad]] * (h[bad] + margin)[:, None]
    return P, int(bad.sum())

# Parete addominale: retto, obliquo interno, trasverso e piramidale stanno
# sotto l'obliquo esterno, che in BodyParts3D comprende anche la lamina
# anteriore della guaina del retto. Per ogni quota e angolo attorno all'asse
# del corpo si prende la distanza dall'asse della faccia profonda
# dell'obliquo esterno; i vertici dei muscoli nuovi che la oltrepassano
# tornano sotto, con un piccolo margine.
EO = np.concatenate([np.array(json.load(open(f"{S}/z/n-{c}.json")))[:, :3] for c in ("FMA13336", "FMA13337")])
_sk = skin[:, :3]
def _axis_z(y):
    sl = _sk[(np.abs(_sk[:, 1] - y) < 5) & (np.abs(_sk[:, 0]) < 160)]
    return 0.5 * (sl[:, 2].min() + sl[:, 2].max()) if len(sl) else 0.0
_YB, _AB = 5.0, np.radians(2.0)
_zc = {}
def _polar(P):
    yb = np.floor(P[:, 1] / _YB).astype(int)
    zc = np.array([_zc.setdefault(b, _axis_z((b + 0.5) * _YB)) for b in yb])
    dx, dz = P[:, 0], P[:, 2] - zc
    return yb, np.floor(np.arctan2(dx, dz) / _AB).astype(int), np.hypot(dx, dz), zc
_eyb, _eab, _er, _ = _polar(EO)
_deep = {}
for a, b, r in zip(_eyb, _eab, _er):
    k = (a, b); _deep[k] = min(_deep.get(k, 1e9), r)
def under_external_oblique(P, margin=0.8):
    yb, ab, r, zc = _polar(P)
    lim = np.array([_deep.get((a, b), 1e9) for a, b in zip(yb, ab)]) - margin
    bad = r > lim
    P = P.copy()
    f = np.where(bad, lim / np.maximum(r, 1e-6), 1.0)
    P[:, 0] *= f; P[:, 2] = zc + (P[:, 2] - zc) * f
    return P, int(bad.sum())
WALL = {"Rectus abdominis muscle", "Internal abdominal oblique", "Transversus abdominis muscle", "Pyramidalis muscle"}


G = json.load(open(f"{S}/z/galea-z.json"))[0]
P = np.array(G["positions"]).reshape(-1, 3)
Q = W(P)
Q, pushed = under_skin(Q, 1.2)
print("galea: vertici", len(P), "spostamento mediano %.1f mm" % np.median(np.linalg.norm(Q - P, axis=1)), "sotto cute", pushed)
desc = ("Lamina tendinea che copre la volta del cranio fra i ventri frontale e occipitale dell'occipitofrontale, che vi si inseriscono. "
        "Geometria da Z-Anatomy (Okubo K., Kervyn G., CC BY-SA 4.0): BodyParts3D non la contiene), adattata allo scheletro di BodyParts3D con lo stesso spostamento ancorato "
        "alle ossa e ai muscoli usato per i ventri frontale e occipitale, e tenuta sotto la cute.")
json.dump([{"conceptID": "ZA3DE262", "positions": [round(float(v), 3) for v in Q.ravel()], "indices": G["indices"],
            "description": desc}], open(f"{S}/z/galea-replace.json", "w"))
