import sys, json, os, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from warp import build, Warp, S
from scipy.spatial import cKDTree
src, disp = build(sys.argv[1])
np.savez(f"{S}/z/anchors.npz", src=src, disp=disp)
W = Warp(src, disp)
Z = {z["source"]: np.array(z["positions"]).reshape(-1, 3) for z in json.load(open(f"{S}/z/muscles.json"))}
tests = [("Platysma.r","FMA45739"),("Platysma.l","FMA45740"),("Soleus muscle.r","FMA22558"),("Gracilis muscle.r","FMA43883"),
 ("Teres major muscle.r","FMA32551"),("Teres major muscle.l","FMA32552"),("Psoas muscle.r","FMA22342"),("Gluteus maximus muscle.l","FMA22329"),
 ("External abdominal oblique.r","FMA13336"),("Rhomboid major muscle.l","FMA13380"),("Teres minor muscle.l","FMA32554"),("Iliacus muscle.l","FMA22323")]
for zs, c in tests:
    if zs not in Z or not os.path.exists(f"{S}/z/ours/{c}.json"): print("skip", zs, c); continue
    o = np.array(json.load(open(f"{S}/z/ours/{c}.json"))); t = cKDTree(o)
    a = np.median(t.query(Z[zs])[0]); b = np.median(t.query(W(Z[zs]))[0])
    print(f"{zs:32s} prima {a:5.1f} mm  dopo {b:5.1f} mm")
