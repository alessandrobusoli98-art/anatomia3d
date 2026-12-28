"""Campo di spostamento Z-Anatomy -> atlante, ancorato alle ossa."""
import json, os, numpy as np, sqlite3
from scipy.spatial import cKDTree
S = os.environ.get("ZWORK", ".")  # cartella di lavoro, vedi README

def kabsch(A, B):
    ca, cb = A.mean(0), B.mean(0)
    H = (A - ca).T @ (B - cb)
    U, _, Vt = np.linalg.svd(H)
    d = np.sign(np.linalg.det(Vt.T @ U.T))
    D = np.diag([1, 1, d])
    R = Vt.T @ D @ U.T
    return R, cb - R @ ca

def icp(Z, O, iters=40):
    tree = cKDTree(O)
    R, t = np.eye(3), O.mean(0) - Z.mean(0)
    for _ in range(iters):
        X = Z @ R.T + t
        d, k = tree.query(X)
        keep = d <= np.percentile(d, 80)
        R, t = kabsch(Z[keep], O[k[keep]])
    X = Z @ R.T + t
    d, k = tree.query(X)
    return R, t, X, d, k

def build(db_path, verbose=True):
    pairs = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "bonepairs.json")))
    db = sqlite3.connect(db_path)
    cid = {n: c for c, n in db.execute("select concept_id, name_en from structures")}
    Zb = {z["source"]: np.array(z["positions"]).reshape(-1, 3) for z in json.load(open(f"{S}/z/bones-z.json"))}
    jobs = [(zn, False, c) for zn, c in pairs.items()]
    for zn, our in [("Humerus.r", "left humerus"), ("Scapula.r", "left scapula"), ("Clavicle.r", "left clavicle")]:
        jobs.append((zn, True, cid[our]))
    src, disp, report = [], [], []
    rng = np.random.default_rng(0)
    for zn, mirror, c in jobs:
        Z = Zb[zn].copy()
        if mirror: Z[:, 0] *= -1
        O = np.array(json.load(open(f"{S}/z/bones/{c}.json")))
        if len(Z) > 3000: Z = Z[rng.choice(len(Z), 3000, replace=False)]
        if np.linalg.norm(Z.mean(0) - O.mean(0)) > 80:
            report.append((zn, mirror, c, None, "centroide lontano")); continue
        R, t, X, d, k = icp(Z, O)
        med = float(np.median(d))
        ang = float(np.degrees(np.arccos(np.clip((np.trace(R) - 1) / 2, -1, 1))))
        if med > 4 or ang > 25:
            report.append((zn, mirror, c, med, f"scartato rot {ang:.0f}°")); continue
        report.append((zn, mirror, c, med, f"rot {ang:.1f}° trasl {np.round(t,0)}"))
        src.append(Z); disp.append(O[k] - Z)
    src, disp = np.concatenate(src), np.concatenate(disp)
    if verbose:
        for r in report: print("  ", r)
        print("ancore:", len(src))
    return src, disp

class Warp:
    def __init__(self, src, disp, k=40):
        self.src, self.disp, self.k = src, disp, k
        self.tree = cKDTree(src)
    def __call__(self, P):
        d, i = self.tree.query(P, k=self.k)
        sigma = 1.5 * d[:, :1] + 10.0
        w = np.exp(-(d / sigma) ** 2)
        w /= w.sum(1, keepdims=True)
        return P + (w[..., None] * self.disp[i]).sum(1)
