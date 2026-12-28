import sys, os, json, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ligkit import *
SRC = ("Ricostruzione, non dato di un atlante: nessuna fonte aperta pubblica un modello tridimensionale della cartilagine articolare "
       "di questo atlante. Lo strato copre le superfici dell'osso rivolte all'osso opposto dell'articolazione, come le descrive Gray's "
       "Anatomy (1918); lo spessore è una frazione dello spazio articolare del modello, con un massimo indicativo per articolazione, "
       "e si assottiglia verso il bordo.")
JOINTS = [  # (osso, partner, articolazione EN, articolazione IT, dmax, tmax, frac, regione)
 ("humerus", "scapula", "shoulder joint", "della spalla", 6, 2.0, 0.45, 7),
 ("scapula", "humerus", "shoulder joint", "della spalla", 6, 2.0, 0.45, 7),
 ("humerus", "ulna", "elbow joint", "del gomito", 7, 1.6, 0.45, 7),
 ("humerus", "radius", "elbow joint", "del gomito", 7, 1.6, 0.45, 7),
 ("ulna", "humerus", "elbow joint", "del gomito", 7, 1.6, 0.45, 7),
 ("radius", "humerus", "elbow joint", "del gomito", 7, 1.6, 0.45, 7),
 ("radius", "scaphoid", "wrist joint", "del polso", 6, 1.2, 0.45, 7),
 ("radius", "lunate", "wrist joint", "del polso", 6, 1.2, 0.45, 7),
 ("scaphoid", "radius", "wrist joint", "del polso", 6, 1.2, 0.45, 7),
 ("lunate", "radius", "wrist joint", "del polso", 6, 1.2, 0.45, 7),
 ("femur", "hip bone", "hip joint", "dell'anca", 8, 2.5, 0.45, 8),
 ("hip bone", "femur", "hip joint", "dell'anca", 8, 2.5, 0.45, 5),
 ("femur", "tibia", "knee joint", "del ginocchio", 10, 3.0, 0.3, 8),
 ("tibia", "femur", "knee joint", "del ginocchio", 10, 3.0, 0.3, 8),
 ("femur", "patella", "knee joint", "del ginocchio", 12, 3.0, 0.45, 8),
 ("patella", "femur", "knee joint", "del ginocchio", 12, 4.0, 0.45, 8),
 ("tibia", "talus", "ankle joint", "della caviglia", 7, 1.6, 0.45, 8),
 ("talus", "tibia", "ankle joint", "della caviglia", 7, 1.6, 0.45, 8),
 ("fibula", "talus", "ankle joint", "della caviglia", 6, 1.4, 0.45, 8),
 ("talus", "fibula", "ankle joint", "della caviglia", 6, 1.4, 0.45, 8),
]
IT = {"humerus": "dell'omero", "scapula": "della scapola", "ulna": "dell'ulna", "radius": "del radio", "scaphoid": "dello scafoide",
      "lunate": "del semilunare", "femur": "del femore", "hip bone": "dell'osso dell'anca", "tibia": "della tibia", "patella": "della rotula",
      "talus": "dell'astragalo", "fibula": "della fibula"}
out = []
for side, lat, sIT, sITf in (("right", 2, "destro", "destra"), ("left", 1, "sinistro", "sinistra")):
    for bone, partner, jEN, jIT, dmax, tmax, frac, reg in JOINTS:
        B, P = Bone.get(f"{side} {bone}"), Bone.get(f"{side} {partner}")
        try:
            V, F = cartilage(B, P, dmax, tmax, frac=frac)
        except ValueError as e:
            print("  saltata:", side, bone, "→", partner, e); continue
        sideIT = sIT if bone not in ("scapula", "ulna", "tibia", "patella", "fibula") else sITf
        en = f"articular cartilage of {side} {bone} at {jEN}" + (f" (facing {partner})" if bone in ("humerus", "radius", "femur", "talus") and partner in ("ulna", "radius", "scaphoid", "lunate", "patella", "tibia", "fibula", "humerus") and jEN in ("elbow joint", "wrist joint", "knee joint", "ankle joint") else "")
        it = f"cartilagine articolare {IT[bone]} {sideIT} nell'articolazione {jIT}" + (f", verso {IT[partner].replace('dell', 'l').replace('del ', 'il ').replace('della ', 'la ').replace('dello ', 'lo ')}" if "(facing" in en else "")
        th = np.linalg.norm(V[:len(V) // 2] - V[len(V) // 2:], axis=1)
        out.append(entry(en, it, "Cartilago articularis", 5, reg, lat, V, F,
            f"Cartilagine articolare {IT[bone]} nell'articolazione {jIT}. " + SRC, "cartilagine articolare (Gray's 1918)"))
        print(f"  {en:70s} {len(F):6d} t  spessore max {th.max():.1f} mm")
json.dump(out, open(f"{WORK}/cartilage.json", "w")); print(len(out), "strutture")
