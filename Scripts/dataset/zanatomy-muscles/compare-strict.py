import sys, os, json, numpy as np, collections
sys.argv = [sys.argv[0], sys.argv[1]]
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from field import W, S
from scipy.spatial import cKDTree
Z = np.load(f"{S}/z/all.npz"); zmeta = json.load(open(f"{S}/z/all.json"))
O = np.load(f"{S}/z/ours-all.npz"); ometa = json.load(open(f"{S}/z/ours-all.json"))
def tree(systems):
    idx = [i for i, (c, n, s) in enumerate(ometa) if s in systems]
    pts = np.concatenate([O[ometa[i][0]] for i in idx]); lab = np.concatenate([np.full(len(O[ometa[i][0]]), i) for i in idx])
    return cKDTree(pts), lab
TREES = {"lig": tree({4, 5, 6}), "art": tree({8, 10}), "ven": tree({9, 10}), "bone": tree({1, 5}), "nerve": tree({7, 16}),
         "visc": tree({10, 11, 12, 13, 14, 15, 16, 17, 2})}
def kind(m):
    p = " ".join(m["paths"]); n = m["name"].lower()
    if "Arthrology" in p: return "lig"
    if "Osteology" in p: return "bone"
    if "Cardiovascular" in p:
        return "ven" if ("vein" in n or "venous" in n or "vena" in n) else "art"
    if "Nervous" in p: return "nerve"
    if "Visceral" in p: return "visc"
    return None
res = []
for m in zmeta:
    k = kind(m)
    if not k: continue
    q = W(Z[m["key"]].astype(np.float64)); T, lab = TREES[k]
    d, ix = T.query(q, distance_upper_bound=4.0); near = d < 4
    cnt = collections.Counter(lab[ix[near]].tolist())
    best = [(ometa[i][0], ometa[i][1], round(c / len(q), 2)) for i, c in cnt.most_common(2)]
    res.append({"name": m["name"], "kind": k, "verts": m["verts"], "best1": best[0][2] if best else 0, "best": best,
                "paths": m["paths"], "centroid": [round(float(x)) for x in q.mean(0)]})
json.dump(res, open(f"{S}/z/compare-strict.json", "w"))
c = collections.Counter((r["kind"], r["best1"] >= 0.35) for r in res)
print(sorted(c.items()))
