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
for c, n, lat in db.execute("select concept_id, name_en, laterality from structures where mesh_index is not null and system in (2,3)"):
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

def zid(name):
    return "ZA" + hashlib.md5(name.encode()).hexdigest()[:6].upper()
existing = {r[0] for r in db.execute("select concept_id from concepts")}

# footprint orfane da collegare
feet = {"right latissimus dorsi": ["ZA0EDE75", "ZA9787B1"], "left latissimus dorsi": ["ZA85F749"],
        "right internal oblique": ["ZAA9E986"], "left internal oblique": ["ZA6C5C5F"],
        "right quadratus plantae": ["ZA480FDD"], "left quadratus plantae": ["ZA8FEFC6"]}

def objects_for(key, side):
    out, seen = [], set()
    for z in Zimp:
        if not z["source"].lower().startswith(key.lower()): continue
        P = arr(z)
        s = 0 if side == 0 else (2 if P[:, 0].mean() < 0 else 1)
        if s != side: continue
        sig = (len(P), tuple(np.round(P.mean(0), 0)))
        if sig in seen: continue
        seen.add(sig); out.append(z)
    return out

items, report = [], []
jobs = [(sp, s) for sp in PAIRED for s in (2, 1)] + [(sp, 2) for sp in ONLY_RIGHT] + [(sp, 0) for sp in UNPAIRED]
for (key, en, it, la, region), side in jobs:
    objs = objects_for(key, side)
    if not objs: report.append(f"!! nessun oggetto per {key} lato {side}"); continue
    pos, idx = [], []
    for z in objs:
        base = sum(len(p) for p in pos)
        pos.append(arr(z)); idx += [i + base for i in z["indices"]]
    P = np.concatenate(pos)
    Q = W(P)
    pushed = 0
    margin = 1.2 if key in FACE else 0.6
    if region in (1, 2, 3, 4, 5, 6): Q, pushed = under_skin(Q, margin)
    if key in WALL:
        Q, n_wall = under_external_oblique(Q)
        report.append(f"   {key}: {n_wall} vertici riportati sotto l'obliquo esterno")
    if key == "Latissimus dorsi":
        # Sopra gli erettori della colonna il gran dorsale è aponeurotico e si
        # fonde con la lamina posteriore della fascia toracolombare, che
        # l'atlante ha già: lì si tolgono i triangoli del muscolo, così si
        # vede la fascia e le fibre carnose partono dal suo margine laterale.
        F = np.array(json.load(open(f"{S}/z/{'ZA8A832A' if side == 2 else 'ZA79DD9C'}.json")))
        cell = 4.0
        occ = {}
        for q in F:
            k = (int(np.floor(q[0] / cell)), int(np.floor(q[1] / cell)))
            occ[k] = max(occ.get(k, -1e9), q[2])
        grown = dict(occ)
        for (i, j), z in occ.items():
            for di in (-1, 0, 1):
                for dj in (-1, 0, 1):
                    kk = (i + di, j + dj); grown[kk] = max(grown.get(kk, -1e9), z)
        tri = np.array(idx).reshape(-1, 3); cen = Q[tri].mean(1)
        drop = np.zeros(len(tri), bool)
        for t, c in enumerate(cen):
            z = grown.get((int(np.floor(c[0] / cell)), int(np.floor(c[1] / cell))))
            if z is not None and c[2] > z - 25: drop[t] = True
        tri = tri[~drop]
        used = np.unique(tri); remap = -np.ones(len(Q), int); remap[used] = np.arange(len(used))
        Q = Q[used]; idx = remap[tri].ravel().tolist()
        report.append(f"   gran dorsale: tolti {int(drop.sum())} triangoli sopra la lamina toracolombare")
    sEN = {2: "right", 1: "left", 0: ""}[side]; sIT = {2: "destro", 1: "sinistro", 0: ""}[side]
    nameEN = en.format(s=sEN).strip(); nameIT = it.format(s=sIT).strip()
    if side == 1 and nameIT.endswith("sinistro") and ("muscoli" in nameIT): nameIT = nameIT[:-1] + "i"
    if side == 2 and ("muscoli" in nameIT): nameIT = nameIT[:-1] + "i"
    cid = zid(nameEN); assert cid not in existing, cid
    rel = [[f, cid, "attachmentOf"] for f in feet.get(nameEN, [])]
    sys_ = 4 if key in LIGAMENTS else 2
    descr = ("Ricostruzione da Z-Anatomy (Okubo K., Kervyn G., CC BY-SA 4.0): BodyParts3D non contiene questa struttura. "
             "La geometria è quella di Z-Anatomy, adattata allo scheletro di BodyParts3D con uno spostamento ancorato "
             "alle ossa corrispondenti e ai muscoli presenti in entrambi gli atlanti"
             + (", e tenuta sotto la cute." if key in FACE else ".")
             + (" Nel tratto lombare la porzione che ricade sopra gli erettori della colonna è tolta: lì il muscolo è "
                "aponeurotico e coincide con la lamina posteriore della fascia toracolombare, che è una struttura a sé."
                if key == "Latissimus dorsi" else ""))
    items.append({"conceptID": cid, "nameEN": nameEN, "nameIT": nameIT, "nameLA": la, "system": sys_,
                  "region": region, "laterality": side, "description": descr, "source": "z-anatomy",
                  "sourceName": " + ".join(z["source"] for z in objs), "contentSource": "reconstructed",
                  "relations": rel, "positions": [round(float(v), 3) for v in Q.ravel()], "indices": idx})
    report.append(f"{nameEN:52s} {len(objs)} ogg. {len(Q):6d} v  sotto cute: {pushed}")
print("\n".join(report))
json.dump(items, open(f"{S}/z/import.json", "w"))
print("strutture:", len(items))
