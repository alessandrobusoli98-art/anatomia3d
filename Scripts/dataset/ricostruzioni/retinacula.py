import sys, os, json, sqlite3, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ligkit
from ligkit import *
from viz import viz
G = lambda w: ("Ricostruzione, non dato di un atlante: nessuna fonte aperta pubblica un modello tridimensionale di questa struttura. "
       f"Le inserzioni sono punti delle ossa dell'atlante scelti secondo Gray's Anatomy (1918) e la voce di Wikipedia su {w}; "
       "il nastro si appoggia alle ossa e nel tratto centrale sale sopra i tendini del modello.")
db = sqlite3.connect(ligkit.DB)
soft = [n for (n,) in db.execute("select name_en from structures where mesh_index is not null and system in (2,3)")]
tendons_only = {n for (n,) in db.execute("select name_en from structures where mesh_index is not null and system = 3")}
def supports_near(points, radius=35, side=None, only_tendons=False):
    return []  # i retinacoli si appoggiano solo alle ossa; il percorso sale sopra i tendini
    P = np.atleast_2d(points); res = []
    for n in soft:
        if only_tendons and n not in tendons_only: continue
        if side and side not in n: continue
        try: b = Bone.get(n)
        except Exception: continue
        if np.min(np.linalg.norm(b.S[::7, None, :] - P[None, :, :], axis=2)) < radius: res.append(b)
    return res
out = []
up = np.array([0, 1.0, 0])
for side, lat, sIT in (("right", 2, "destro"), ("left", 1, "sinistro")):
    Ti, Fi, Ta, Ca = (Bone.get(f"{side} {b}") for b in ("tibia", "fibula", "talus", "calcaneus"))
    Na = Bone.get(f"navicular bone of {side} foot"); MC = Bone.get(f"{side} medial cuneiform bone")
    M2 = Bone.get(f"{side} second metatarsal bone")
    ant = M2.S.mean(0) - Ca.S.mean(0); ant[1] = 0; ant /= np.linalg.norm(ant)
    med = np.cross(up, ant); med /= np.linalg.norm(med)
    if (Ti.S.mean(0) - Fi.S.mean(0)) @ med < 0: med = -med
    lat_ = -med
    tmin = Ti.S[:, 1].min(); fmin = Fi.S[:, 1].min()
    lv = tmin + 45
    t_ant = Ti.extreme(ant + med * 0.4, where=lambda S: np.abs(S[:, 1] - lv) < 5, frac=0.15)
    f_ant = Fi.extreme(ant + lat_ * 0.3, where=lambda S: np.abs(S[:, 1] - lv) < 5, frac=0.2)
    mid = (t_ant + f_ant) / 2 + ant * 12
    sup = [Ti, Fi] + supports_near([t_ant, f_ant, mid], 30, side)
    out.append(entry(f"{side} superior extensor retinaculum", f"retinacolo superiore degli estensori {sIT}", "Retinaculum musculorum extensorum superius", 4, 8, lat,
        *band([t_ant, mid, f_ant], sup, 24, 1.2, clearance=0.8, flare=1.0, up=ant),
        "Nastro trasverso davanti alla parte distale della gamba, dal margine anteriore della tibia a quello della fibula, sopra i tendini degli estensori. " + G("i retinacoli della caviglia"), "caviglia (Gray's 1918)"))
    mm = Ti.extreme(-up, where=lambda S: (S[:, 1] < tmin + 30) & (((S - Ti.S[Ti.S[:, 1] < tmin + 30].mean(0)) @ med) > 6), frac=0.2)
    lm = Fi.extreme(-up, frac=0.04)
    calc_stem = Ca.extreme(lat_ + up * 0.8 + ant * 0.6, frac=0.04)
    dorsum = Ta.extreme(up + ant * 0.8, frac=0.05) + up * 6
    mc_med = MC.extreme(med, frac=0.1)
    sup2 = [Ti, Fi, Ta, Ca, Na, MC] + supports_near([calc_stem, dorsum, mm, mc_med], 30, side)
    out.append(entry(f"{side} inferior extensor retinaculum", f"retinacolo inferiore degli estensori {sIT}", "Retinaculum musculorum extensorum inferius", 4, 8, lat,
        *merge(band([calc_stem, dorsum, mm + up * 4 + ant * 4], sup2, 14, 1.2, clearance=0.8, hug=False, up=(up + ant) / np.sqrt(2)),
               band([dorsum, (dorsum + mc_med) / 2 + up * 4, mc_med], sup2, 12, 1.2, clearance=0.8, hug=False, up=(up + med) / np.sqrt(2))),
        "A Y sul dorso del piede: il tronco nasce dalla faccia superiore del calcagno, sul lato laterale; un ramo sale al malleolo mediale, l'altro scende al margine mediale del piede. " + G("i retinacoli della caviglia"), "caviglia (Gray's 1918)"))
    calc_mp = Ca.extreme(med - ant * 0.8 - up * 0.5, frac=0.04)
    mm_post = Ti.extreme(-ant + med * 0.6, where=lambda S: S[:, 1] < tmin + 20, frac=0.1)
    sup3 = [Ti, Ta, Ca] + supports_near([mm_post, calc_mp], 30, side)
    out.append(entry(f"{side} flexor retinaculum of ankle", f"retinacolo dei flessori della caviglia {sIT}", "Retinaculum musculorum flexorum pedis", 4, 8, lat,
        *band([mm_post, (mm_post + calc_mp) / 2 + med * 6, calc_mp], sup3, 22, 1.2, clearance=0.8, hug=False, up=med),
        "Dal malleolo mediale al processo mediale della tuberosità del calcagno, sopra i tendini del tibiale posteriore, del flessore lungo delle dita e del flessore lungo dell'alluce. " + G("i retinacoli della caviglia"), "caviglia (Gray's 1918)"))
    lm_post = Fi.extreme(-ant + lat_ * 0.5, where=lambda S: S[:, 1] < fmin + 25, frac=0.12)
    calc_lp = Ca.extreme(lat_ - ant * 0.8, frac=0.06)
    sup4 = [Fi, Ca, Ta] + supports_near([lm_post, calc_lp], 25, side)
    out.append(entry(f"{side} superior fibular retinaculum", f"retinacolo superiore dei peronieri {sIT}", "Retinaculum musculorum fibularium superius", 4, 8, lat,
        *band([lm_post, (lm_post + calc_lp) / 2 + lat_ * 5, calc_lp], sup4, 11, 1.2, clearance=0.8, hug=False, up=lat_),
        "Dal margine posteriore del malleolo laterale alla faccia laterale del calcagno, sopra i tendini dei muscoli peronieri. " + G("i retinacoli della caviglia"), "caviglia (Gray's 1918)"))
    cl_a = Ca.extreme(lat_ + ant * 0.6 + up * 0.3, frac=0.05); cl_b = Ca.extreme(lat_ - up * 0.4, where=lambda S: ((S - Ca.S.mean(0)) @ ant) > -5, frac=0.06)
    sup5 = [Ca] + supports_near([cl_a, cl_b], 25, side)
    out.append(entry(f"{side} inferior fibular retinaculum", f"retinacolo inferiore dei peronieri {sIT}", "Retinaculum musculorum fibularium inferius", 4, 8, lat,
        *band([cl_a, (cl_a + cl_b) / 2 + lat_ * 6, cl_b], sup5, 9, 1.2, clearance=0.8, hug=False, up=lat_),
        "Sulla faccia laterale del calcagno, sopra e sotto la troclea peroneale, a fissare i tendini dei peronieri. " + G("i retinacoli della caviglia"), "caviglia (Gray's 1918)"))
    # polso: retinacolo degli estensori, sul dorso (verso -z in posizione anatomica)
    Ra, Ul = Bone.get(f"{side} radius"), Bone.get(f"{side} ulna"); Tq = Bone.get(f"{side} triquetral"); Pi = Bone.get(f"{side} pisiform")
    rmin = Ra.S[:, 1].min()
    # dorso del polso: dai tendini flessori a quelli estensori, all'altezza del polso
    lvl_sel = lambda S: np.abs(S[:, 1] - (rmin + 25)) < 15
    ext = Bone.get(f"{side} extensor digitorum"); flx = Bone.get(f"{side} flexor digitorum superficialis")
    ep, fp = ext.S[lvl_sel(ext.S)], flx.S[lvl_sel(flx.S)]
    dors = (ep.mean(0) if len(ep) else ext.S.mean(0)) - (fp.mean(0) if len(fp) else flx.S.mean(0)); dors[1] = 0; dors /= np.linalg.norm(dors)
    armmed = Ul.S[Ul.S[:, 1] < rmin + 40].mean(0) - Ra.S[Ra.S[:, 1] < rmin + 40].mean(0); armmed[1] = 0
    armmed -= (armmed @ dors) * dors; armmed /= np.linalg.norm(armmed)
    print(side, "dorso", dors.round(2), "mediale", armmed.round(2))
    r_lat = Ra.extreme(-armmed + dors * 0.4, where=lambda S: np.abs(S[:, 1] - (rmin + 22)) < 5, frac=0.12)
    tq = Tq.extreme(armmed + dors * 0.6, frac=0.15)
    ul_sty = Ul.extreme(-up + armmed * 0.3, frac=0.04)
    midw = (r_lat + tq) / 2 + dors * 10
    sup6 = [Ra, Ul, Tq, Pi] + supports_near([r_lat, midw, tq], 22, side, only_tendons=True)
    out.append(entry(f"{side} extensor retinaculum of wrist", f"retinacolo degli estensori del polso {sIT}", "Retinaculum musculorum extensorum", 4, 7, lat,
        *band([r_lat, midw, (tq + ul_sty) / 2], sup6, 22, 1.2, clearance=0.8, hug=False, up=dors),
        "Nastro obliquo sul dorso del polso, dal margine laterale dell'estremità distale del radio al piramidale, al pisiforme e al processo stiloideo dell'ulna, sopra i tendini degli estensori. " + G("il retinacolo degli estensori"), "polso (Gray's 1918)"))
    print(side, "fatto")
json.dump(out, open(f"{WORK}/retinacula.json", "w")); print(len(out), "strutture")
