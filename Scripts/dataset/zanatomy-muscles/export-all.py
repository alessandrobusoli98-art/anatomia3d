import bpy, bmesh, json, sys, numpy as np
out_npz, out_json = sys.argv[-2], sys.argv[-1]
skip_roots = ("7:Regions of human body", "8:General", "9:Special effects", "0:Labels", "Regions of human body'", "General'", "2:Muscular insertions", "Muscular insertions'")
def roots(o):
    r = set()
    for c in o.users_collection:
        r.add(c.name)
    return r
# mappa collezione -> percorso radice
parent = {}
def walk(c, path):
    for ch in c.children:
        parent[ch.name] = path + [ch.name]
        walk(ch, path + [ch.name])
walk(bpy.context.scene.collection, [])
dg = bpy.context.evaluated_depsgraph_get()
arrays, meta = {}, []
for o in bpy.data.objects:
    if o.type not in ('MESH', 'CURVE'): continue
    paths = [parent.get(c.name, [c.name]) for c in o.users_collection]
    tops = {p[0] for p in paths if p}
    if tops and all(any(t.startswith(s) for s in skip_roots) for t in tops): continue
    if o.type == 'CURVE' and o.data.bevel_depth <= 0 and o.data.bevel_object is None: continue
    try:
        ev = o.evaluated_get(dg); me = ev.to_mesh()
    except Exception as e:
        continue
    if me is None or len(me.vertices) == 0:
        ev.to_mesh_clear(); continue
    M = np.array(o.matrix_world)
    co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    w = co @ M[:3, :3].T + M[:3, 3]
    p = np.stack([w[:, 0] * 1000 + 0.9, w[:, 2] * 1000 - 854.5, -w[:, 1] * 1000 - 2.3], 1).astype(np.float32)
    n = len(p)
    if n > 4000: p = p[np.random.default_rng(0).choice(n, 4000, replace=False)]
    key = "o%d" % len(meta)
    arrays[key] = p
    meta.append({"key": key, "name": o.name, "type": o.type, "verts": n, "paths": ["/".join(x) for x in paths]})
    ev.to_mesh_clear()
np.savez_compressed(out_npz, **arrays)
json.dump(meta, open(out_json, "w"))
print("EXPORTED", len(meta))
