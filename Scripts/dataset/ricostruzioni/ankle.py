import sys, os, json, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ligkit import *
from viz import viz
SRC = ("Ricostruzione, non dato di un atlante: nessuna fonte aperta pubblica un modello tridimensionale di questa struttura. "
       "Le inserzioni sono punti delle ossa dell'atlante scelti secondo Gray's Anatomy (1918) e le voci di Wikipedia sulla caviglia "
       "e sui legamenti del piede; la forma segue le superfici delle ossa senza attraversarle.")
out = []
for side, lat, sIT in (("right", 2, "destro"), ("left", 1, "sinistro")):
    med = np.array([1.0, 0, 0]) if side == "right" else np.array([-1.0, 0, 0]); lat_ = -med
    up = np.array([0, 1.0, 0])
    Ti, Fi, Ta, Ca = (Bone.get(f"{side} {b}") for b in ("tibia", "fibula", "talus", "calcaneus"))
    Na, Cu = Bone.get(f"navicular bone of {side} foot"), Bone.get(f"{side} cuboid bone")
    # asse anteriore del piede: dal calcagno al secondo metatarso (il piede è ruotato verso l'esterno)
    M2 = Bone.get(f"{side} second metatarsal bone")
    ant = M2.S.mean(0) - Ca.S.mean(0); ant[1] = 0; ant /= np.linalg.norm(ant)
    med = np.cross(up, ant) * (1 if side == "left" else -1); med /= np.linalg.norm(med)
    if (Ti.S.mean(0) - Fi.S.mean(0)) @ med < 0: med = -med
    lat_ = -med
    bones = [Ti, Fi, Ta, Ca, Na, Cu]
    tmin = Ti.S[:, 1].min(); fmin = Fi.S[:, 1].min()
    dist_t = lambda S: S[:, 1] < tmin + 30
    tc = Ti.S[dist_t(Ti.S)].mean(0)
    mm = Ti.extreme(-up, where=lambda S: (S[:, 1] < tmin + 30) & (((S - tc) @ med) > 6), frac=0.2)       # malleolo mediale
    lm = Fi.extreme(-up, frac=0.04)                                                                       # malleolo laterale
    lm_ant = Fi.extreme(ant, where=lambda S: S[:, 1] < fmin + 22, frac=0.15)
    lm_fossa = Fi.extreme(-ant + med * 0.7, where=lambda S: S[:, 1] < fmin + 18, frac=0.12)
    talus_neck_l = Ta.extreme(lat_ + ant * 0.8, frac=0.08)
    talus_post = Ta.extreme(-ant + lat_ * 0.3, frac=0.06)
    talus_med_ant = Ta.extreme(med + ant * 0.7, frac=0.08)
    talus_med_post = Ta.extreme(med - ant * 0.7, frac=0.08)
    calc_lat = Ca.extreme(lat_, where=lambda S: np.abs((S - lm) @ ant + 12) < 8, frac=0.15)
    sust = Ca.extreme(med, where=lambda S: S[:, 1] > np.percentile(Ca.S[:, 1], 55), frac=0.06)          # sustentaculum tali
    nav_tub = Na.extreme(med, frac=0.08); nav_pl = Na.extreme(-up + med * 0.3, frac=0.1); nav_lat = Na.extreme(lat_, frac=0.1)
    calc_ant_dors = Ca.extreme(ant + up * 0.6, frac=0.05); calc_ant_pl = Ca.extreme(ant - up * 0.8, frac=0.05)
    cub_dm = Cu.extreme(med + up * 0.7, frac=0.1); cub_pl = Cu.extreme(-up, frac=0.1)
    lvl = fmin + 30
    tib_al = Ti.extreme(ant + lat_, where=lambda S: np.abs(S[:, 1] - lvl) < 6, frac=0.1)
    fib_a = Fi.extreme(ant + med * 0.5, where=lambda S: np.abs(S[:, 1] - lvl) < 6, frac=0.15)
    tib_pl = Ti.extreme(-ant + lat_, where=lambda S: np.abs(S[:, 1] - lvl) < 6, frac=0.1)
    fib_p = Fi.extreme(-ant + med * 0.5, where=lambda S: np.abs(S[:, 1] - lvl) < 6, frac=0.15)
    # origini delle quattro parti del deltoideo distribuite lungo il malleolo mediale
    mm_a = Ti.nearest(mm + ant * 6 + up * 4)[0]; mm_p = Ti.nearest(mm - ant * 6 + up * 3)[0]; mm_d = Ti.nearest(mm + ant * 2 + up * 6 - med * 2)[0]
    parts = [
      (f"{side} anterior talofibular ligament", f"legamento talofibulare anteriore {sIT}", "Ligamentum talofibulare anterius",
       band([lm_ant, talus_neck_l], bones, 10, 2.2), "Dal margine anteriore del malleolo laterale al collo dell'astragalo, sul lato laterale."),
      (f"{side} posterior talofibular ligament", f"legamento talofibulare posteriore {sIT}", "Ligamentum talofibulare posterius",
       band([lm_fossa, talus_post], bones, 9, 3), "Dalla fossa malleolare della fibula al processo posteriore dell'astragalo."),
      (f"{side} calcaneofibular ligament", f"legamento calcaneofibulare {sIT}", "Ligamentum calcaneofibulare",
       band([lm, (lm + calc_lat) / 2 + lat_ * 2, calc_lat], bones, 6, 4, round_=True), "Cordone dall'apice del malleolo laterale alla faccia laterale del calcagno, in basso e indietro."),
      (f"tibionavicular part of {side} deltoid ligament", f"parte tibionavicolare del legamento deltoideo {sIT}", "Pars tibionavicularis ligamenti collateralis medialis",
       band([mm_a, (mm_a + nav_tub) / 2 + med * 3, nav_tub], bones, 8, 1.6), "Dal margine anteriore del malleolo mediale alla tuberosità del navicolare."),
      (f"tibiocalcaneal part of {side} deltoid ligament", f"parte tibiocalcaneare del legamento deltoideo {sIT}", "Pars tibiocalcanea ligamenti collateralis medialis",
       band([mm, sust], bones, 9, 1.8), "Dall'apice del malleolo mediale al sustentacolo dell'astragalo del calcagno."),
      (f"anterior tibiotalar part of {side} deltoid ligament", f"parte tibiotalare anteriore del legamento deltoideo {sIT}", "Pars tibiotalaris anterior ligamenti collateralis medialis",
       band([mm_d, talus_med_ant], bones, 7, 1.6), "Dal malleolo mediale alla faccia mediale del collo dell'astragalo."),
      (f"posterior tibiotalar part of {side} deltoid ligament", f"parte tibiotalare posteriore del legamento deltoideo {sIT}", "Pars tibiotalaris posterior ligamenti collateralis medialis",
       band([mm_p, talus_med_post], bones, 9, 2.2), "Dalla faccia posteriore del malleolo mediale al tubercolo mediale dell'astragalo."),
      (f"{side} anterior tibiofibular ligament", f"legamento tibiofibulare anteriore {sIT}", "Ligamentum tibiofibulare anterius",
       band([tib_al, fib_a + (lm - fib_a) * 0.25], bones, 12, 2), "Davanti all'articolazione tibiofibulare distale, dal margine anterolaterale della tibia al margine anteriore del malleolo laterale."),
      (f"{side} posterior tibiofibular ligament", f"legamento tibiofibulare posteriore {sIT}", "Ligamentum tibiofibulare posterius",
       band([tib_pl, fib_p + (lm - fib_p) * 0.25], bones, 12, 2.5), "Dietro all'articolazione tibiofibulare distale, dal margine posterolaterale della tibia al malleolo laterale."),
      (f"{side} plantar calcaneonavicular ligament", f"legamento calcaneonavicolare plantare {sIT}", "Ligamentum calcaneonaviculare plantare",
       band([sust, (sust + nav_pl) / 2 - up * 3, nav_pl], bones, 14, 3), "Legamento «a molla»: dal sustentacolo dell'astragalo alla faccia plantare del navicolare, sotto la testa dell'astragalo."),
      (f"{side} bifurcate ligament", f"legamento biforcato {sIT}", "Ligamentum bifurcatum",
       merge(band([calc_ant_dors, nav_lat], bones, 6, 2), band([calc_ant_dors, cub_dm], bones, 6, 2)),
       "A Y dalla parte anteriore della faccia dorsale del calcagno: un capo al navicolare (calcaneonavicolare), uno al cuboide (calcaneocuboideo)."),
      (f"{side} plantar calcaneocuboid ligament", f"legamento calcaneocuboideo plantare {sIT}", "Ligamentum calcaneocuboideum plantare",
       band([calc_ant_pl, cub_pl], bones, 16, 3), "Legamento plantare corto: dalla parte anteriore della faccia plantare del calcagno alla faccia plantare del cuboide."),
    ]
    for en, it, la, (V, Fc), how in parts:
        out.append(entry(en, it, la, 4, 8, lat, V, Fc, how + " " + SRC, "caviglia e piede (Gray's 1918)"))
    if side == "right": viz(out, bones, (lm + mm) / 2, f"{os.environ['RDIR']}/ankle.png", half=60)
print(len(out), "strutture")
json.dump(out, open(f"{WORK}/ankle.json", "w"))
