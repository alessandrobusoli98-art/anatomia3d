import sys, os, json, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ligkit import *
from viz import viz
SRC = ("Ricostruzione, non dato di un atlante: nessuna fonte aperta pubblica un modello tridimensionale di questa struttura. "
       "Le inserzioni sono punti delle vertebre dell'atlante scelti secondo Gray's Anatomy (1918) e la voce di Wikipedia sui "
       "legamenti della colonna vertebrale; la forma segue le superfici delle ossa senza attraversarle.")
ORD = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth"]
names = ["atlas", "axis"] + [f"{o} cervical vertebra" for o in ORD[2:7]] + [f"{o} thoracic vertebra" for o in ORD[:12]] + [f"{o} lumbar vertebra" for o in ORD[:5]]
V = [Bone.get(n) for n in names]; Sac = Bone.get("sacrum"); Occ = Bone.get("occipital bone")
discs = []
for c, n in [(c, n) for n, c in __import__("ligkit")._ids.items() if "intervertebral disk" in n]:
    try: discs.append(Bone.get(n))
    except Exception: pass
ant = np.array([0, 0, 1.0]); up = np.array([0, 1.0, 0])
xm = np.median(np.concatenate([b.S[:, 0] for b in V]))
def mid(b, half=4): return b.S[np.abs(b.S[:, 0] - xm) < half]
info = []
for n, b in zip(names, V):
    M = mid(b)
    yc = np.median(M[:, 1])
    sl = M[np.abs(M[:, 1] - yc) < 6] if n not in ("atlas",) else M
    z = np.sort(sl[:, 2]); gaps = np.diff(z); k = gaps.argmax()
    canal_front, canal_back = z[k + 1], z[k]          # z cresce in avanti: davanti = corpo, dietro = arco
    body = M[M[:, 2] > canal_front - 1]; arch = M[M[:, 2] < canal_back + 1]
    info.append(dict(name=n, b=b,
        body_ant=body[body[:, 2].argmax()] if len(body) else None,
        body_post=np.array([xm, np.median(body[:, 1]) if len(body) else yc, canal_front]),
        spine_tip=arch[arch[:, 2].argmin()] if len(arch) else None,
        lam_top=arch[(arch[:, 2] > canal_back - 8)][:, 1].max() if len(arch) else None,
        lam_bot=arch[(arch[:, 2] > canal_back - 8)][:, 1].min() if len(arch) else None,
        canal_back=canal_back, yc=yc))
sac_mid = mid(Sac)
sac_ant = sac_mid[sac_mid[:, 1] > np.percentile(sac_mid[:, 1], 85)]; sac_ant = sac_ant[sac_ant[:, 2].argmax()]
sup = [b for b in V] + [Sac] + discs
out = []
# legamento longitudinale anteriore: dall'atlante (tubercolo anteriore) al sacro
pts = [i["body_ant"] for i in info if i["body_ant"] is not None and i["name"] != "atlas"]
atl = mid(V[0]); atl_ant = atl[atl[:, 2].argmax()]
ALL = [atl_ant] + pts + [sac_ant]
out.append(entry("anterior longitudinal ligament", "legamento longitudinale anteriore", "Ligamentum longitudinale anterius", 4, 6, 0,
    *band(ALL, sup, 14, 1.6, clearance=0.3, flare=1.0),
    "Lungo nastro sulla faccia anteriore dei corpi vertebrali e dei dischi, dal tubercolo anteriore dell'atlante alla faccia pelvica del sacro. " + SRC, "colonna (Gray's 1918)"))
# legamento longitudinale posteriore: faccia posteriore dei corpi, dentro il canale
PLL = [i["body_post"] for i in info if i["name"] not in ("atlas",)]
sac_post = sac_mid[(sac_mid[:, 1] > np.percentile(sac_mid[:, 1], 80))]; zs = np.sort(sac_post[:, 2]); k = np.diff(zs).argmax()
PLL.append(np.array([xm, sac_post[:, 1].max() - 8, zs[k + 1]]))
out.append(entry("posterior longitudinal ligament", "legamento longitudinale posteriore", "Ligamentum longitudinale posterius", 4, 6, 0,
    *band(PLL, sup, 9, 1.4, clearance=0.2, flare=1.0, up=ant),
    "Nastro sulla faccia posteriore dei corpi vertebrali, dentro il canale vertebrale, dall'epistrofeo al sacro. " + SRC, "colonna (Gray's 1918)"))
# sopraspinoso: apici dei processi spinosi da C7 al sacro
tips = [i["spine_tip"] for i in info[6:] if i["spine_tip"] is not None]
sac_crest = sac_mid[sac_mid[:, 2].argmin()]
out.append(entry("supraspinous ligament", "legamento sopraspinoso", "Ligamentum supraspinale", 4, 6, 0,
    *band(tips + [sac_crest], sup, 6, 3, clearance=0.4, flare=1.0, up=-ant),
    "Cordone fibroso sugli apici dei processi spinosi dalla settima cervicale al sacro. " + SRC, "colonna (Gray's 1918)"))
# nucale: setto sagittale dalla protuberanza occipitale esterna a C7
eop = Occ.extreme(-ant, where=lambda S: np.abs(S[:, 0] - xm) < 6, frac=0.04)
cerv_tips = [i["spine_tip"] for i in info[1:7] if i["spine_tip"] is not None]
nuc_path = [eop] + cerv_tips
Vn, Fn = band(nuc_path, sup + [Occ], 14, 2.0, clearance=0.4, flare=1.0, up=np.array([1.0, 0, 0]))
out.append(entry("nuchal ligament", "legamento nucale", "Ligamentum nuchae", 4, 2, 0, Vn, Fn,
    "Setto sagittale fibroso dalla protuberanza occipitale esterna e dalla cresta occipitale esterna agli apici dei processi spinosi cervicali, fino a C7. " + SRC, "colonna (Gray's 1918)"))
# interspinosi e gialli: un elemento per spazio, riuniti in due insiemi
isp, flv = [], []
for a, b in zip(info[1:], info[2:]):
    if a["spine_tip"] is None or b["spine_tip"] is None: continue
    # interspinoso: dal margine inferiore del processo spinoso sopra al superiore di quello sotto
    A = a["b"].S[(np.abs(a["b"].S[:, 0] - xm) < 3) & (a["b"].S[:, 2] < a["canal_back"] - 6)]
    B = b["b"].S[(np.abs(b["b"].S[:, 0] - xm) < 3) & (b["b"].S[:, 2] < b["canal_back"] - 6)]
    if len(A) < 5 or len(B) < 5: continue
    pa = A[A[:, 1].argmin()]; pb = B[B[:, 1].argmax()]
    if np.linalg.norm(pa - pb) > 3: isp.append(band([pa, pb], [], 10, 1.5, up=np.array([1.0, 0, 0]), flare=1.0))
    # giallo: dalla lamina sopra a quella sotto, appena dietro il canale, due metà
    for sgn in (-1, 1):
        LA = a["b"].S[(np.abs(a["b"].S[:, 0] - xm - sgn * 9) < 4) & (np.abs(a["b"].S[:, 2] - a["canal_back"] + 3) < 5)]
        LB = b["b"].S[(np.abs(b["b"].S[:, 0] - xm - sgn * 9) < 4) & (np.abs(b["b"].S[:, 2] - b["canal_back"] + 3) < 5)]
        if len(LA) < 3 or len(LB) < 3: continue
        la_ = LA[LA[:, 1].argmin()]; lb_ = LB[LB[:, 1].argmax()]
        if np.linalg.norm(la_ - lb_) > 2: flv.append(band([la_, lb_], [], 9, 2.5, up=ant, flare=1.0))
if isp:
    out.append(entry("set of interspinous ligaments", "legamenti interspinosi", "Ligamenta interspinalia", 4, 6, 0, *merge(*isp),
        "Lamine sottili fra processi spinosi adiacenti, dalla radice all'apice, una per ogni spazio. " + SRC, "colonna (Gray's 1918)"))
if flv:
    out.append(entry("set of ligamenta flava", "legamenti gialli", "Ligamenta flava", 4, 6, 0, *merge(*flv),
        "Lamine elastiche fra le lamine delle vertebre adiacenti, una per lato in ogni spazio, che chiudono dietro il canale vertebrale. " + SRC, "colonna (Gray's 1918)"))
print(len(isp), "spazi interspinosi,", len(flv), "legamenti gialli")
viz(out, V + [Sac], np.array([xm, np.mean([i["yc"] for i in info]), np.mean([i["canal_back"] for i in info])]), f"{os.environ['RDIR']}/spine.png", half=380)
json.dump(out, open(f"{WORK}/spine.json", "w"))
