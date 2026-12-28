import json, sqlite3, sys, hashlib
db = sqlite3.connect(sys.argv[1]); out = sys.argv[2]
def one(name):
    r = db.execute("select concept_id from structures where mesh_index is not null and name_en=?", (name,)).fetchone()
    if not r: raise SystemExit("manca: " + name)
    return r[0]
def like(pat, lat=None):
    q = "select concept_id from structures where mesh_index is not null and name_en like ?"
    args = [pat]
    if lat is not None: q += " and laterality=?"; args.append(lat)
    return [r[0] for r in db.execute(q, args)]
def tendons_of(ids):
    out = []
    for m in ids:
        out += [r[0] for r in db.execute("select src from relations where dst=? and kind='partOf'", (m,)) if r[0].startswith("TD") or r[0].startswith("TB")]
    return out
def zid(key): return "ZA" + hashlib.sha1(key.encode()).hexdigest()[:6].upper()
C = lambda i: {"id": i}
def EXT(i, axis, slab=None):
    r = {"id": i, "pick": "extreme", "axis": axis}
    if slab: r["slab"] = slab
    return r
def LERP(a, b, t): return {"lerp": [a, b, t]}
SRC = ("Ricostruzione, non dato del dataset: lamina adagiata sulle strutture che riveste nel nostro modello, fra reperi veri "
       "(ossa, impronte di inserzione, margini dei muscoli), secondo le inserzioni descritte in Gray's Anatomy (1918) e "
       "nelle voci Plantar fascia, Palmar aponeurosis e Thoracolumbar fascia di Wikipedia, consultate il 5 novembre 2026. "
       "Nessuna fonte aperta ne pubblica un modello tridimensionale.")
sheets = []
for side, lat, it, la, lateral in (("right", 2, "destra", "dextra", "-x"), ("left", 1, "sinistra", "sinistra", "x")):
    # ---------------- plantare
    calc = one(f"{side} calcaneus"); mt = [one(f"{side} {o} metatarsal bone") for o in ["first","second","third","fourth","fifth"]]
    ph = [one(f"proximal phalanx of {side} {t}") for t in ["big toe","second toe","third toe","fourth toe","little toe"]]
    fdb = one(f"{side} flexor digitorum brevis"); abh = one(f"{side} abductor hallucis"); adm = one(f"abductor digiti minimi of {side} foot")
    apex = [r[0] for r in db.execute("select concept_id from structures where name_en like ? and name_en like '%calcaneal tube%'", (f"{side} flexor digitorum brevis on medial process%",))][0]
    muscles = like(f"%of {side} foot") + [fdb, abh] + like(f"%head of {side} flexor hallucis brevis") + like(f"%head of {side} adductor hallucis") + like(f"{side} quadratus plantae") + like(f"%lumbrical of {side} foot") + like(f"%plantar interosseous of {side} foot")
    bones = [calc] + mt + ph + like(f"{side} cuboid bone") + like(f"navicular bone of {side} foot") + like(f"{side} % cuneiform bone") + like(f"sesamoid bone of {side} foot") + like(f"{side} talus")
    supports = sorted(set(bones + muscles + tendons_of(muscles) + tendons_of(like(f"{side} flexor digitorum longus") + like(f"{side} flexor hallucis longus"))))
    axes = {"distal": {"from": C(calc), "to": C(mt[2])}}
    heads = [EXT(m, "distal") for m in mt]; bases = [EXT(m, "-distal") for m in mt]
    necks = [LERP(bases[i], heads[i], 0.78) for i in range(5)]
    strips = [{"fan": {"apex": C(apex), "base": necks}}]
    for i in range(5): strips.append({"band": {"from": necks[i], "to": EXT(ph[i], "-distal"), "halfWidth": 3.5}})
    sheets.append({"conceptID": zid(f"plantar aponeurosis|{side}"), "nameEN": f"{side} plantar aponeurosis", "nameIT": f"aponeurosi plantare {it}", "nameLA": f"aponeurosis plantaris {la}",
        "system": 3, "region": 8, "laterality": lat, "source": "ricostruzione", "sourceName": "plantar aponeurosis (Wikipedia, testo da Gray's)",
        "description": "Porzione centrale dell'aponeurosi plantare: dal processo mediale della tuberosità calcaneale (impronta d'origine del flessore breve delle dita) si allarga a ventaglio sopra i muscoli plantari e, vicino alle teste dei metatarsi, si divide in cinque processi verso le basi delle falangi prossimali. " + SRC,
        "supports": supports, "direction": "-y", "axes": axes, "offset": 2.5, "strips": strips})
    # ---------------- palmare
    ret = one(f"flexor retinaculum of {side} wrist"); mc = [one(f"{side} {o} metacarpal bone") for o in ["first","second","third","fourth","fifth"]]
    fph = [one(f"proximal phalanx of {side} {f} finger") for f in ["index","middle","ring","little"]]
    fds = one(f"{side} flexor digitorum superficialis"); fdp = one(f"{side} flexor digitorum profundus"); lum = one(f"set of lumbricals of {side} hand")
    carpals = like(f"{side} capitate") + like(f"{side} hamate") + like(f"{side} trapezoid") + like(f"{side} lunate") + like(f"{side} scaphoid") + like(f"{side} trapezium") + like(f"{side} pisiform") + like(f"{side} triquetral")
    hand_muscles = like(f"%of {side} hand") + like(f"{side} palmaris longus") + like(f"{side} flexor pollicis brevis") + like(f"{side} abductor pollicis brevis") + like(f"{side} opponens pollicis") + like(f"{side} adductor pollicis") + [fds, fdp, lum, ret]
    supports = sorted(set(mc + fph + carpals + hand_muscles + tendons_of(hand_muscles)))
    axes = {"distal": {"from": C(ret), "to": C(fph[1])}}
    heads = [EXT(m, "distal") for m in mc[1:]]; bases = [EXT(m, "-distal") for m in mc[1:]]
    necks = [LERP(bases[i], heads[i], 0.78) for i in range(4)]
    # Apice: margine distale del retinacolo, da lato radiale a ulnare; base:
    # colli dei metacarpi II–V. Le fasce ai lati restano ai bordi del ventaglio.
    apexR = EXT(ret, "distal", {"axis": lateral, "at": EXT(mc[1], "-distal"), "half": 9})
    apexU = EXT(ret, "distal", {"axis": lateral, "at": EXT(mc[4], "-distal"), "half": 9})
    strips = [{"left": [apexR, necks[0]], "right": [apexU, necks[3]]}]
    for i in range(4): strips.append({"band": {"from": necks[i], "to": EXT(fph[i], "-distal"), "halfWidth": 3.0}})
    sheets.append({"conceptID": zid(f"palmar aponeurosis|{side}"), "nameEN": f"{side} palmar aponeurosis", "nameIT": f"aponeurosi palmare {it}", "nameLA": f"aponeurosis palmaris {la}",
        "system": 3, "region": 7, "laterality": lat, "source": "ricostruzione", "sourceName": "palmar aponeurosis (Wikipedia, testo da Gray's)",
        "description": "Porzione centrale dell'aponeurosi palmare: l'apice continua il margine distale del retinacolo dei flessori (legamento trasverso del carpo) e riceve il tendine del palmare lungo; la base si divide in quattro slip, uno per dito dall'indice al mignolo, sopra i tendini flessori. " + SRC,
        "supports": supports, "outwardFrom": carpals, "outwardTo": [ret], "axes": axes, "offset": 1.5, "strips": strips})
    # ---------------- toracolombare, lamina posteriore
    t12 = one("twelfth thoracic vertebra"); lumb = [one(f"{o} lumbar vertebra") for o in ["first","second","third","fourth","fifth"]]; sac = one("sacrum"); hip = one(f"{side} hip bone")
    ilc = one(f"{side} iliocostalis lumborum"); lon = one(f"{side} longissimus thoracis")
    es_iliac = [r[0] for r in db.execute("select concept_id from structures where name_en=?", (f"{side} iliac origin of Erector spinae muscles",))][0]
    ld_iliac = [r[0] for r in db.execute("select concept_id from structures where name_en=?", (f"{side} iliac origin of Latissimus dorsi",))][0]
    back_muscles = [ilc, lon] + like(f"{side} spinalis thoracis") + like(f"{side} serratus posterior inferior") + like(f"{side} lumbar rotator") + like(f"%lumbar intertransversarius") + like(f"{side} quadratus lumborum") + like(f"{side} multifidus%")
    supports = sorted(set([t12, sac, hip] + lumb + back_muscles + tendons_of(back_muscles) + like("intervertebral disk of % lumbar vertebra")))
    medial = [EXT(t12, "-z")] + [EXT(v, "-z") for v in lumb] + [EXT(sac, "-z", {"axis": "y", "at": EXT(sac, "y"), "half": 25})]
    # Bordo laterale: margine laterale dell'ileocostale a ogni livello
    # vertebrale (si restringe scendendo), poi la cresta iliaca all'origine
    # del grande dorsale e quella degli erettori.
    lateral_edge = [EXT(ilc, lateral, {"axis": "y", "at": EXT(v, "-z"), "half": 12}) for v in [t12] + lumb] + [C(ld_iliac), C(es_iliac)]
    sheets.append({"conceptID": zid(f"thoracolumbar fascia posterior|{side}"), "nameEN": f"posterior layer of {side} thoracolumbar fascia", "nameIT": f"lamina posteriore della fascia toracolombare {it}", "nameLA": f"lamina posterior fasciae thoracolumbalis {la}",
        "system": 3, "region": 6, "laterality": lat, "source": "ricostruzione", "sourceName": "thoracolumbar fascia, posterior layer (Wikipedia, testo da Gray's)",
        "description": "Lamina posteriore della fascia toracolombare nel tratto lombare: dai processi spinosi di T12, delle vertebre lombari e della cresta sacrale mediana si stende sopra gli erettori della colonna fino al margine laterale dell'ileocostale e alla cresta iliaca, dove dà origine al grande dorsale. " + SRC,
        "supports": supports, "direction": "-z", "offset": 1.5, "strips": [{"left": medial, "right": lateral_edge}]})
json.dump({"sheets": sheets}, open(out, "w"), indent=1)
print(len(sheets), "lamine;", [ (s["nameEN"], len(s["supports"])) for s in sheets ])
