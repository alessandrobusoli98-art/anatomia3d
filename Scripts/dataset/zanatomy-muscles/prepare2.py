import sys, os, json, re, hashlib, sqlite3, collections, numpy as np
DB = sys.argv[1]; sys.argv = [sys.argv[0], DB]
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from field import W, under_skin, S
from warp import Warp, icp
from specs2 import S as SPECS, PLEXUS, AGREE
from scipy.spatial import cKDTree
db = sqlite3.connect(DB)
rng = np.random.default_rng(2)

# --- campo speculare: nostro lato destro specchiato -> nostro lato sinistro
pairs = []
names = {n: c for c, n in db.execute("select concept_id, name_en from structures where mesh_index is not null and system in (1,2)")}
for n, c in names.items():
    if "right " in n:
        o = names.get(n.replace("right ", "left "))
        if o: pairs.append((c, o))
src, disp = [], []
OURS = f"{S}/z/all-ours"
for r, l in pairs:
    R = np.array(json.load(open(f"{OURS}/{r}.json"))); L = np.array(json.load(open(f"{OURS}/{l}.json")))
    if len(R) < 30 or len(L) < 30: continue
    R = R.copy(); R[:, 0] *= -1
    if len(R) > 1500: R = R[rng.choice(len(R), 1500, replace=False)]
    if np.linalg.norm(R.mean(0) - L.mean(0)) > 60: continue
    Rr, t, X, d, k = icp(R, L, iters=25)
    if np.median(d) > 3: continue
    src.append(R); disp.append(L[k] - R)
MIR = Warp(np.concatenate(src), np.concatenate(disp))
print("campo speculare da", len(src), "coppie,", sum(len(x) for x in src), "punti")

# Cute esterna per tutto il corpo: la normale deve allontanarsi dal
# baricentro locale della cute (celle da 30 mm con le vicine), che negli arti
# sta dentro l'arto e nel tronco dentro il tronco.
_sk = np.array(json.load(open(f"{S}/z/skin.json")))
_sc, _sn = _sk[:, :3], _sk[:, 3:] / np.linalg.norm(_sk[:, 3:], axis=1, keepdims=True)
_cell = 30.0
_key = np.floor(_sc / _cell).astype(int)
_acc = collections.defaultdict(lambda: [np.zeros(3), 0])
for k, p in zip(map(tuple, _key), _sc):
    a = _acc[k]; a[0] += p; a[1] += 1
_cent = np.zeros_like(_sc)
for i, k in enumerate(map(tuple, _key)):
    tot, n = np.zeros(3), 0
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                a = _acc.get((k[0]+dx, k[1]+dy, k[2]+dz))
                if a: tot += a[0]; n += a[1]
    _cent[i] = tot / n
_outer = ((_sc - _cent) * _sn).sum(1) > 0
_oc, _on = _sc[_outer], _sn[_outer]; _oT = cKDTree(_oc)
print("cute esterna (locale):", int(_outer.sum()), "su", len(_sc))
def under_skin(P, margin):
    d, k = _oT.query(P)
    h = ((P - _oc[k]) * _on[k]).sum(1)
    bad = (h > -margin) & (d < 15)
    P = P.copy(); P[bad] -= _on[k[bad]] * (h[bad] + margin)[:, None]
    mv = (h[bad] + margin) if bad.any() else np.zeros(1)
    return P, f"{int(bad.sum())} (mediana {np.median(mv):.1f}, max {mv.max():.1f} mm)"

def zid(name): return "ZA" + hashlib.md5(name.encode()).hexdigest()[:6].upper()
existing = {r[0] for r in db.execute("select concept_id from concepts")}
def base(n): return re.sub(r"(\.(l|r))?(\.\d+)*'?(\.(l|r))?$", "", n).replace("*", "").strip()

geo = json.load(open(f"{S}/z/sel2-geo.json"))
groups = collections.defaultdict(list)   # (specKey, side) -> [(P, idx, source)]
for g in geo:
    P = np.array(g["positions"], dtype=np.float64).reshape(-1, 3)
    key = g["source"] if g["source"] in PLEXUS else base(g["source"])
    spec = PLEXUS.get(key) or SPECS.get(key)
    if spec is None: continue
    mode = spec[6]
    side = 0 if mode == "c" else (2 if P[:, 0].mean() < 0 else 1)
    if mode == "mir" and side == 1: continue          # il sinistro si ricava dal destro
    groups[(key, side)].append((P, g["indices"], g["source"]))

def finish(Q, idx, region):
    Q, pushed = under_skin(Q, 0.8)
    return Q, pushed

items, report = [], []
def emit(key, side, Q, idx, sources, mirrored):
    spec = PLEXUS.get(key) or SPECS[key]
    en, it, la, system, region, gender, mode = spec[:7]
    sEN = {2: "right", 1: "left", 0: ""}[side]
    sIT = {2: AGREE[gender][0], 1: AGREE[gender][1], 0: ""}[side]
    nameEN = re.sub(r"\s+", " ", en.format(s=sEN)).strip(); nameIT = re.sub(r"\s+", " ", it.format(s=sIT)).strip()
    cid = zid(nameEN); assert cid not in existing, (cid, nameEN)
    extra = (spec[7] + " ") if len(spec) > 7 else ""
    how = ("Lato sinistro ricostruito per simmetria: Z-Anatomy ha solo il destro (o lo ha in un'altra posa); la geometria destra, "
           "adattata al nostro scheletro, è specchiata e portata sul nostro lato sinistro con uno spostamento ancorato alle coppie "
           "di ossa e muscoli destro/sinistro dell'atlante. " if mirrored else "")
    descr = (extra + "Ricostruzione da Z-Anatomy (Okubo K., Kervyn G., CC BY-SA 4.0): BodyParts3D non contiene questa struttura. "
             "La geometria è quella di Z-Anatomy, adattata allo scheletro di BodyParts3D con lo spostamento ancorato alle ossa "
             "e ai muscoli usato per i muscoli importati. " + how).strip()
    items.append({"conceptID": cid, "nameEN": nameEN, "nameIT": nameIT, "nameLA": la, "system": system, "region": region,
                  "laterality": side, "description": descr, "source": "z-anatomy", "sourceName": " + ".join(sources),
                  "contentSource": "reconstructed", "relations": [],
                  "positions": [round(float(v), 3) for v in Q.ravel()], "indices": idx})

for (key, side), parts in sorted(groups.items()):
    pos, idx, srcs = [], [], []
    for P, ind, s in parts:
        base_i = sum(len(p) for p in pos); pos.append(P); idx += [i + base_i for i in ind]; srcs.append(s)
    P = np.concatenate(pos)
    Q = W(P); pushed = 0
    emit(key, side, Q, idx, srcs, False)
    report.append(f"{items[-1]['nameEN']:62s} {len(P):6d} v  sotto cute {pushed}")
    spec = PLEXUS.get(key) or SPECS[key]
    if spec[6] == "mir":
        M = Q.copy(); M[:, 0] *= -1
        L = MIR(M); pushed = 0
        # specchiare inverte l'orientamento dei triangoli
        tri = np.array(idx).reshape(-1, 3)[:, [0, 2, 1]].ravel().tolist()
        emit(key, 1, L, tri, srcs, True)
        report.append(f"{items[-1]['nameEN']:62s} {len(P):6d} v  sotto cute {pushed}  (speculare)")
print("\n".join(report))
json.dump(items, open(f"{S}/z/import2.json", "w"))
print("strutture:", len(items), "triangoli:", sum(len(x["indices"]) // 3 for x in items))
