import sys, os, json, re, sqlite3, collections, numpy as np
DB = sys.argv[1]; sys.argv = [sys.argv[0], DB]
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from field import W, S
from scipy.spatial import cKDTree
db = sqlite3.connect(DB)
SYN = {"ophtalmic":"ophthalmic","interosseus":"interosseous","gastro-omental":"gastroepiploic","meso-appendix":"mesoappendix",
       "supra-orbital":"supraorbital","free taenia":"taenia libera","mesocolic taenia":"taenia mesocolica","omental taenia":"taenia omentalis",
       "lumbal":"lumbar","oesophagus":"esophagus","testicle":"testis","triquetrum":"triquetral","sucostal":"subcostal","potserior":"posterior"}
ORD = {"1st":"first","2d":"second","2nd":"second","3d":"third","3rd":"third","4th":"fourth","5th":"fifth"}
def norm(z):
    z = z.lower(); z = re.sub(r"(\.(l|r))?(\.\d+)*'?(\.(l|r))?$", "", z).replace("*", "")
    for a, b in SYN.items(): z = z.replace(a, b)
    for a, b in ORD.items(): z = re.sub(r"\b%s\b" % a, b, z)
    z = re.sub(r'\b(right|left)\b ?', '', z); z = re.sub(r'\b(set of|the)\b ?', '', z)
    z = z.replace(' bone', '').replace(' of ', ' ').replace(' muscles', ' ').replace(' muscle', ' ')
    z = z.replace(' finger foot', ' toe').replace('1st finger', 'thumb')
    z = re.sub(r'\b(\w+?)(ies)\b', r'\1y', z); z = re.sub(r'\b(\w+?)s\b', r'\1', z)
    return re.sub(r'\s+', ' ', z).strip()
ours = collections.defaultdict(list)
for c, n, s in db.execute("select concept_id,name_en,system from structures where mesh_index is not null"):
    ours[norm(n)].append(n)
Z = np.load(f"{S}/z/all.npz"); zmeta = {m["name"]: m for m in json.load(open(f"{S}/z/all.json"))}
O = np.load(f"{S}/z/ours-all.npz"); ometa = json.load(open(f"{S}/z/ours-all.json"))
def tree(systems):
    idx = [i for i, (c, n, s) in enumerate(ometa) if s in systems]
    return cKDTree(np.concatenate([O[ometa[i][0]] for i in idx])), np.concatenate([np.full(len(O[ometa[i][0]]), i) for i in idx])
TREES = {"lig": tree({4, 5, 6}), "art": tree({8, 9, 10}), "ven": tree({8, 9, 10}), "bone": tree({1, 5}), "nerve": tree({7, 16}),
         "visc": tree({10, 11, 12, 13, 14, 15, 16, 17, 2})}
r = json.load(open(f"{S}/z/compare-strict.json"))
cands = collections.defaultdict(list)
for x in r:
    k = norm(x["name"])
    if re.match(r"^(label|grp|curve|bezier|nurbs|\?|\[|vascular system)", k): continue
    if k in ours or x["best1"] >= 0.35: continue
    q = W(Z[zmeta[x["name"]]["key"]].astype(np.float64)); T, lab = TREES[x["kind"]]
    d, ix = T.query(q, distance_upper_bound=6.0); near = d < 6
    cnt = collections.Counter(lab[ix[near]].tolist())
    best = cnt.most_common(1)
    frac = best[0][1] / len(q) if best else 0
    side = "R" if q[:, 0].mean() < -5 else ("L" if q[:, 0].mean() > 5 else "C")
    cands[(x["kind"], k)].append({"name": x["name"], "frac": round(frac, 2), "match": ometa[best[0][0]][1] if best else "", "side": side,
                                  "verts": x["verts"], "paths": x["paths"]})
outj = {}
for (kind, k), v in sorted(cands.items()):
    present = max(e["frac"] for e in v) >= 0.3
    tag = "SIMILE" if present else "MANCA"
    print(f"{tag:6s} {kind:5s} {k:55s} lati {''.join(sorted({e['side'] for e in v}))}  {max(v, key=lambda e: e['frac'])['match'][:45] if present else ''}")
    outj[f"{kind}|{k}"] = {"tag": tag, "items": v}
json.dump(outj, open(f"{S}/z/candidates.json", "w"))
