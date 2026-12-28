"""Primitive per ricostruire legamenti, capsule, menischi e cartilagini
appoggiati alle ossa dell'atlante. Niente geometria libera: ogni forma parte
da punti delle nostre ossa e ne rispetta le superfici."""
import json, os, sqlite3, numpy as np
from scipy.spatial import cKDTree

WORK = os.environ.get("LIGWORK", ".")
DB = os.path.expanduser("~/Library/Application Support/Anatomy3DPro/datasets/bodyparts3d-4.0/anatomy.sqlite")
_db = sqlite3.connect(DB)
_ids = {n: c for c, n in _db.execute("select concept_id, name_en from structures where mesh_index is not null")}

def cid(name):
    if name not in _ids: raise KeyError(name)
    return _ids[name]

class Bone:
    """Superficie di una struttura, campionata fitta per le interrogazioni."""
    _cache = {}
    @classmethod
    def get(cls, name):
        if name not in cls._cache: cls._cache[name] = Bone(name)
        return cls._cache[name]
    def __init__(self, name):
        self.name = name
        m = json.load(open(f"{WORK}/mesh/{cid(name)}.json"))
        self.P = np.array(m["positions"], dtype=np.float64).reshape(-1, 3)
        self.VN = np.array(m["normals"], dtype=np.float64).reshape(-1, 3)
        self.T = np.array(m["indices"], dtype=np.int64).reshape(-1, 3)
        a, b, c = self.P[self.T[:, 0]], self.P[self.T[:, 1]], self.P[self.T[:, 2]]
        fn = np.cross(b - a, c - a)
        # verso coerente: volume con segno positivo = normali verso l'esterno
        vol = (a * fn).sum() / 6
        if vol < 0: fn = -fn; self.T = self.T[:, [0, 2, 1]]
        self.FN = fn / np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
        # campioni sulla superficie, ~1 mm
        area = np.linalg.norm(np.cross(b - a, c - a), axis=1) / 2
        n = np.maximum(1, (area / 1.0).astype(int))
        rng = np.random.default_rng(0)
        ti = np.repeat(np.arange(len(self.T)), n)
        u, v = rng.random(len(ti)), rng.random(len(ti))
        flip = u + v > 1; u[flip], v[flip] = 1 - u[flip], 1 - v[flip]
        A, B, C = self.P[self.T[ti, 0]], self.P[self.T[ti, 1]], self.P[self.T[ti, 2]]
        self.S = A + (B - A) * u[:, None] + (C - A) * v[:, None]
        self.SN = self.FN[ti]
        self.tree = cKDTree(self.S)
    def signed(self, X):
        d, k = self.tree.query(X)
        return ((X - self.S[k]) * self.SN[k]).sum(1), self.S[k], self.SN[k], d
    def extreme(self, direction, where=None, frac=0.06):
        """Media dei campioni nell'ultimo `frac` dell'estensione lungo `direction`
        (eventualmente dentro il filtro `where`)."""
        d = np.asarray(direction, float); d /= np.linalg.norm(d)
        S = self.S if where is None else self.S[where(self.S)]
        t = S @ d; cut = t.max() - (t.max() - t.min()) * frac
        return S[t >= cut].mean(0)
    def nearest(self, X):
        d, k = self.tree.query(np.atleast_2d(X)); return self.S[k]

def push_out(X, bones, clearance):
    for b in bones:
        s, q, n, d = b.signed(X)
        bad = (s < clearance) & (d < 25)
        X[bad] = q[bad] + n[bad] * clearance
    return X

def catmull(ctrl, step=1.2):
    C = np.asarray(ctrl, float)
    if len(C) == 2:
        L = np.linalg.norm(C[1] - C[0]); n = max(4, int(L / step))
        return C[0] + (C[1] - C[0]) * np.linspace(0, 1, n)[:, None]
    P = np.vstack([C[0] * 2 - C[1], C, C[-1] * 2 - C[-2]])
    out = []
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i - 1], P[i], P[i + 1], P[i + 2]
        n = max(3, int(np.linalg.norm(p2 - p1) / step))
        for t in np.linspace(0, 1, n, endpoint=False):
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    out.append(C[-1]); return np.array(out)

def relax(path, bones, clearance, iters=40, fixed_ends=True):
    X = path.copy()
    for _ in range(iters):
        X = push_out(X, bones, clearance)
        Y = X.copy(); Y[1:-1] = 0.25 * X[:-2] + 0.5 * X[1:-1] + 0.25 * X[2:]
        if fixed_ends: Y[0], Y[-1] = path[0], path[-1]
        X = Y
    return push_out(X, bones, clearance * 0.8)

def _frames(X, bones, up=None):
    T = np.gradient(X, axis=0); T /= np.maximum(np.linalg.norm(T, axis=1, keepdims=True), 1e-9)
    if up is not None:
        N = np.tile(np.asarray(up, float), (len(X), 1))
    else:
        N = np.zeros_like(X); best = np.full(len(X), np.inf)
        for b in bones:
            s, q, n, d = b.signed(X)
            m = d < best; N[m] = n[m]; best[m] = d[m]
    # lisciatura delle normali lungo il percorso
    for _ in range(6): N[1:-1] = (N[:-2] + 2 * N[1:-1] + N[2:]) / 4
    N = N - (N * T).sum(1, keepdims=True) * T
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
    B = np.cross(T, N)
    return T, N, B

def tube(X, N, B, w, t, sides=10, taper=None):
    """Sezione ellittica (w larghezza lungo B, t spessore lungo N), chiusa alle estremità."""
    n = len(X); ang = np.linspace(0, 2 * np.pi, sides, endpoint=False)
    scale = np.ones(n) if taper is None else taper
    rings = [X[i] + N[i] * (t / 2) + (np.cos(ang)[:, None] * B[i] * w / 2 + np.sin(ang)[:, None] * N[i] * t / 2) * scale[i] for i in range(n)]
    V = np.vstack(rings); F = []
    for i in range(n - 1):
        for j in range(sides):
            a, b = i * sides + j, i * sides + (j + 1) % sides
            c, d = a + sides, b + sides
            F += [[a, c, b], [b, c, d]]
    c0 = len(V); V = np.vstack([V, X[0] + N[0] * t / 2, X[-1] + N[-1] * t / 2])
    for j in range(sides):
        F.append([c0, j, (j + 1) % sides])
        F.append([c0 + 1, (n - 1) * sides + (j + 1) % sides, (n - 1) * sides + j])
    return V, np.array(F)

def band(ctrl, bones, width, thick, clearance=0.6, up=None, round_=False, flare=1.25, hug=True):
    path = relax(catmull(ctrl), bones, clearance + thick / 2 if round_ else clearance)
    T, N, B = _frames(path, bones, up)
    n = len(path); s = np.linspace(0, 1, n)
    taper = 1 + (flare - 1) * (np.exp(-((s - 0) / 0.12) ** 2) + np.exp(-((s - 1) / 0.12) ** 2))
    X = path if not round_ else path - N * thick / 2
    sides = 12 if round_ else 10
    V, Fc = tube(X, N, B, width, thick, sides=sides, taper=taper)
    if bones and not round_ and hug:
        # la faccia interna aderisce all'osso sottostante, quella esterna la segue
        ring = V[:n * sides].reshape(n, sides, 3)
        ang = np.linspace(0, 2 * np.pi, sides, endpoint=False)
        inner = [j for j in range(sides) if np.sin(ang[j]) < -0.05]
        for j in inner:
            P = ring[:, j, :]
            best = np.full(n, np.inf); tgt = P.copy()
            for bn in bones:
                sgn, q, nn, d = bn.signed(P)
                m = (d < best) & (d < 4.5)
                tgt[m] = q[m] + nn[m] * 0.3; best[m] = d[m]
            delta = tgt - P
            # spostamento lisciato lungo la banda, limitato, nullo alle estremità
            for _ in range(8): delta[1:-1] = (delta[:-2] + 2 * delta[1:-1] + delta[2:]) / 4
            mag = np.linalg.norm(delta, axis=1, keepdims=True)
            delta *= np.minimum(1, 2.5 / np.maximum(mag, 1e-9))
            w_end = np.clip(np.minimum(np.arange(n), np.arange(n)[::-1]) / max(2, n * 0.12), 0, 1)
            delta *= w_end[:, None]
            jm = (sides - j) % sides                 # vertice speculare sulla faccia esterna
            ring[:, j, :] += delta; ring[:, jm, :] += delta
        V[:n * sides] = ring.reshape(-1, 3)
    return V, Fc

def merge(*meshes):
    V, F, off = [], [], 0
    for v, f in meshes:
        V.append(v); F.append(f + off); off += len(v)
    return np.vstack(V), np.vstack(F)

def ring_contour(bone, partner, dist, center, axis, bins=48, tol=1.5, where=None, outer=False):
    """Anello sulla superficie di `bone` alla distanza `dist` da `partner`,
    ordinato per angolo attorno all'asse del giunto."""
    d, _ = partner.tree.query(bone.S)
    m = np.abs(d - dist) < tol
    if where is not None: m &= where(bone.S)
    S = bone.S[m]
    ax = np.asarray(axis, float); ax /= np.linalg.norm(ax)
    u = np.cross(ax, [0, 1, 0] if abs(ax[1]) < 0.9 else [1, 0, 0]); u /= np.linalg.norm(u); v = np.cross(ax, u)
    R = S - center; a = np.arctan2(R @ v, R @ u)
    out = []
    for k in range(bins):
        lo, hi = -np.pi + 2 * np.pi * k / bins, -np.pi + 2 * np.pi * (k + 1) / bins
        sel = (a >= lo) & (a < hi)
        if sel.sum() == 0: out.append(None); continue
        if outer:
            Rs = R[sel] - (R[sel] @ ax)[:, None] * ax
            r = np.linalg.norm(Rs, axis=1); top = r >= np.percentile(r, 80)
            out.append(S[sel][top].mean(0))
        else:
            out.append(S[sel].mean(0))
    # buchi: interpolazione dai vicini
    idx = [i for i, p in enumerate(out) if p is not None]
    if len(idx) < bins // 3: raise ValueError(f"anello povero su {bone.name}: {len(idx)} settori")
    for i, p in enumerate(out):
        if p is None:
            prev = max([j for j in idx if j < i], default=idx[-1] - bins); nxt = min([j for j in idx if j > i], default=idx[0] + bins)
            t = (i - prev) / (nxt - prev); out[i] = out[prev % bins] * (1 - t) + out[nxt % bins] * t
    return np.array(out)

def sleeve(ring1, ring2, center, axis, bones, thick=1.6, bulge=3.0, layers=8, clearance=0.8, open_dir=None, open_deg=0):
    ax = np.asarray(axis, float); ax /= np.linalg.norm(ax)
    rows = []
    for k in range(layers + 1):
        t = k / layers
        R = ring1 * (1 - t) + ring2 * t
        rad = R - center; rad -= (rad @ ax)[:, None] * ax
        rad /= np.maximum(np.linalg.norm(rad, axis=1, keepdims=True), 1e-9)
        rows.append(R + rad * bulge * np.sin(np.pi * t))
    G = np.array(rows)                       # (layers+1, bins, 3)
    flat = push_out(G.reshape(-1, 3).copy(), bones, clearance); G = flat.reshape(G.shape)
    for _ in range(4):
        G[1:-1] = 0.5 * G[1:-1] + 0.25 * (G[:-2] + G[2:])
        G[:, :] = 0.5 * G + 0.25 * (np.roll(G, 1, 1) + np.roll(G, -1, 1))
        G = push_out(G.reshape(-1, 3).copy(), bones, clearance).reshape(G.shape)
    L, nb = G.shape[0], G.shape[1]
    rad = G - center; rad -= (rad @ ax)[..., None] * ax
    rad /= np.maximum(np.linalg.norm(rad, axis=2, keepdims=True), 1e-9)
    outer, inner = G + rad * thick, G
    V = np.vstack([outer.reshape(-1, 3), inner.reshape(-1, 3)]); F = []
    off = L * nb
    skip = set()
    if open_dir is not None and open_deg > 0:
        od = np.asarray(open_dir, float); od -= (od @ ax) * ax; od /= np.linalg.norm(od)
        for j in range(nb):
            rj = G[L // 2, j] - center; rj -= (rj @ ax) * ax; rj /= max(np.linalg.norm(rj), 1e-9)
            if np.degrees(np.arccos(np.clip(rj @ od, -1, 1))) < open_deg / 2: skip.add(j)
    for i in range(L - 1):
        for j in range(nb):
            if j in skip or (j + 1) % nb in skip: continue
            a, b = i * nb + j, i * nb + (j + 1) % nb; c, d = a + nb, b + nb
            F += [[a, c, b], [b, c, d], [off + a, off + b, off + c], [off + b, off + d, off + c]]
    for i in (0, L - 1):
        for j in range(nb):
            if j in skip or (j + 1) % nb in skip: continue
            a, b = i * nb + j, i * nb + (j + 1) % nb
            F += [[a, b, off + a], [b, off + b, off + a]]
    return V, np.array(F)

def cartilage(bone, partner, dmax, tmax, frac=0.45, subdiv=2, min_t=0.4):
    """Strato sulle superfici di `bone` rivolte a `partner` entro `dmax`:
    spessore = frac × distanza dall'osso opposto, al massimo `tmax`."""
    P, T = bone.P.copy(), bone.T.copy()
    # suddivisione adattiva: solo finché i lati medi superano i 2 mm
    edge = np.linalg.norm(P[T[:, 0]] - P[T[:, 1]], axis=1).mean()
    subdiv = 0 if edge < 2.0 else (1 if edge < 4.0 else 2)
    for _ in range(subdiv):
        edges = {}
        def mid(i, j):
            key = (min(i, j), max(i, j))
            if key not in edges:
                edges[key] = len(Plist); Plist.append((P[i] + P[j]) / 2)
            return edges[key]
        Plist = list(P); NT = []
        for a, b, c in T:
            ab, bc, ca = mid(a, b), mid(b, c), mid(c, a)
            NT += [[a, ab, ca], [ab, b, bc], [ca, bc, c], [ab, bc, ca]]
        P, T = np.array(Plist), np.array(NT)
    # normali per vertice dalle facce
    fn = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]])
    VN = np.zeros_like(P)
    for k in range(3): np.add.at(VN, T[:, k], fn)
    VN /= np.maximum(np.linalg.norm(VN, axis=1, keepdims=True), 1e-12)
    d, k = partner.tree.query(P)
    facing = ((partner.S[k] - P) * VN).sum(1) > 0
    sel = (d < dmax) & facing
    keepT = T[sel[T].all(1)]
    if len(keepT) == 0: raise ValueError("nessuna superficie articolare")
    used = np.unique(keepT); remap = -np.ones(len(P), int); remap[used] = np.arange(len(used))
    Q, N, D = P[used], VN[used], d[used]
    th = np.clip(D * frac, min_t, tmax)
    # spessore ammorbidito sui vicini e sfumato verso il bordo
    Tq = remap[keepT]
    nbr = [[] for _ in range(len(Q))]
    for a, b, c in Tq: nbr[a] += [b, c]; nbr[b] += [a, c]; nbr[c] += [a, b]
    edgecount = {}
    for a, b, c in Tq:
        for e in ((a, b), (b, c), (c, a)):
            key = (min(e), max(e)); edgecount[key] = edgecount.get(key, 0) + 1
    border = {v for e, n in edgecount.items() if n == 1 for v in e}
    for _ in range(3): th = np.array([(th[i] + th[nbr[i]].mean()) / 2 if nbr[i] else th[i] for i in range(len(Q))])
    th[list(border)] = min_t * 0.5
    outer, inner = Q + N * th[:, None], Q - N * 0.15
    V = np.vstack([outer, inner]); n = len(Q)
    F = [list(t) for t in Tq] + [[n + c, n + b, n + a] for a, b, c in Tq]
    for (a, b), cnt in edgecount.items():
        if cnt == 1:
            F += [[a, b, n + a], [b, n + b, n + a]]
    return V, np.array(F)

def meniscus(tibia, femur, side_sign, open_deg, open_dir, width=10.0, hmax=7.0, inner_h=0.6, bins=64, region=None):
    """Cuneo a C sul piatto tibiale sotto un condilo: bordo esterno alto quanto lo
    spazio fra tibia e femore (al massimo hmax), bordo interno sottile."""
    S = tibia.S
    d, _ = femur.tree.query(S)
    top = (tibia.SN[:, 1] > 0.55) & (d < 14) & region(S)
    Pl = S[top]
    c = Pl.mean(0); c[1] = Pl[:, 1].max()
    R = Pl - c; ang = np.arctan2(R[:, 2], R[:, 0]); rad = np.hypot(R[:, 0], R[:, 2])
    od = np.arctan2(open_dir[2], open_dir[0])
    rim = []
    for kk in range(bins):
        a0 = -np.pi + 2 * np.pi * kk / bins; a1 = a0 + 2 * np.pi / bins; am = (a0 + a1) / 2
        if abs(np.angle(np.exp(1j * (am - od)))) < np.radians(open_deg / 2): rim.append(None); continue
        sel = (ang >= a0) & (ang < a1)
        if sel.sum() < 3: rim.append(None); continue
        rim.append((am, np.percentile(rad[sel], 92)))
    segs = [r for r in rim if r is not None]
    # ordine continuo partendo dal bordo dell'apertura
    start = next(i for i in range(bins) if rim[i] is None and rim[(i + 1) % bins] is not None)
    seq = [rim[(start + 1 + i) % bins] for i in range(bins)]
    seq = [s for s in seq if s is not None]
    def surf_y(xz, tree_pts, top_side):
        # quota della superficie (tibia: massimo; femore: minimo) vicino al punto xz
        pass
    tT = cKDTree(tibia.S[:, [0, 2]]); fT = cKDTree(femur.S[:, [0, 2]])
    nr = 6
    # raggio esterno lisciato lungo l'arco
    ro_arr = np.array([r for _, r in seq])
    for _ in range(4): ro_arr[1:-1] = (ro_arr[:-2] + 2 * ro_arr[1:-1] + ro_arr[2:]) / 4
    XZ = np.zeros((len(seq), nr + 1, 2)); YT = np.zeros((len(seq), nr + 1)); YF = np.zeros_like(YT)
    for a, ((am, _), ro) in enumerate(zip(seq, ro_arr)):
        u = np.array([np.cos(am), np.sin(am)])
        for j in range(nr + 1):
            r = ro - width * (1 - j / nr)          # dall'interno all'esterno
            xz = c[[0, 2]] + u * r; XZ[a, j] = xz
            ii = tT.query_ball_point(xz, 2.5); jj = fT.query_ball_point(xz, 2.5)
            YT[a, j] = tibia.S[ii, 1].max() if ii else c[1]
            YF[a, j] = femur.S[jj, 1].min() if jj else YT[a, j] + hmax
    for _ in range(5):
        YT[1:-1] = (YT[:-2] + 2 * YT[1:-1] + YT[2:]) / 4; YF[1:-1] = (YF[:-2] + 2 * YF[1:-1] + YF[2:]) / 4
    rows = []
    for a in range(len(seq)):
        row = []
        for j in range(nr + 1):
            yt, yf = YT[a, j], YF[a, j]
            h = inner_h + (min(hmax, max(yf - yt - 0.4, inner_h)) - inner_h) * (j / nr) ** 0.8
            h = min(h, max(yf - yt - 0.3, 0.3))
            row.append(((XZ[a, j, 0], yt + 0.15, XZ[a, j, 1]), (XZ[a, j, 0], yt + 0.15 + h, XZ[a, j, 1])))
        rows.append(row)
    # altezze lisciate anche lungo l'arco
    H = np.array([[t[1] - b[1] for b, t in row] for row in rows])
    for _ in range(4): H[1:-1] = (H[:-2] + 2 * H[1:-1] + H[2:]) / 4
    rows = [[(b, (b[0], b[1] + H[a, j], b[2])) for j, (b, t) in enumerate(row)] for a, row in enumerate(rows)]
    nA, nR = len(rows), nr + 1
    V = []
    for row in rows:
        for b, t in row: V.append(b)
        for b, t in row: V.append(t)
    V = np.array(V); F = []
    idx = lambda a, j, top: a * 2 * nR + (nR if top else 0) + j
    for a in range(nA - 1):
        for j in range(nR - 1):
            for top, flip in ((True, False), (False, True)):
                p, q, r_, s = idx(a, j, top), idx(a, j + 1, top), idx(a + 1, j, top), idx(a + 1, j + 1, top)
                F += ([[p, r_, q], [q, r_, s]] if not flip else [[p, q, r_], [q, s, r_]])
        for j, top in ((0, None), (nR - 1, None)):
            p, q, r_, s = idx(a, j, False), idx(a, j, True), idx(a + 1, j, False), idx(a + 1, j, True)
            F += [[p, q, r_], [q, s, r_]] if j == 0 else [[p, r_, q], [q, r_, s]]
    for a in (0, nA - 1):
        for j in range(nR - 1):
            p, q, r_, s = idx(a, j, False), idx(a, j + 1, False), idx(a, j, True), idx(a, j + 1, True)
            F += [[p, r_, q], [q, r_, s]] if a == 0 else [[p, q, r_], [q, s, r_]]
    return V, np.array(F)

def entry(name_en, name_it, name_la, system, region, lat, V, F, desc, source):
    return {"conceptID": "ZL" + __import__("hashlib").md5(name_en.encode()).hexdigest()[:6].upper(),
            "nameEN": name_en, "nameIT": name_it, "nameLA": name_la, "system": system, "region": region,
            "laterality": lat, "description": desc, "source": "ricostruzione", "sourceName": source,
            "contentSource": "reconstructed", "relations": [],
            "positions": [round(float(x), 3) for x in V.ravel()], "indices": [int(i) for i in F.ravel()]}

class Merged:
    """Più superfici trattate come una sola (es. tibia e fibula per la capsula della caviglia)."""
    def __init__(self, name, *bones):
        self.name = name
        self.S = np.vstack([b.S for b in bones]); self.SN = np.vstack([b.SN for b in bones]); self.tree = cKDTree(self.S)
    def signed(self, X):
        d, k = self.tree.query(X)
        return ((X - self.S[k]) * self.SN[k]).sum(1), self.S[k], self.SN[k], d
