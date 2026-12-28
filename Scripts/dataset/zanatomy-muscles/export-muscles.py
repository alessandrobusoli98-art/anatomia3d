import bpy, bmesh, json, sys
out = []
dg = bpy.context.evaluated_depsgraph_get()
for o in bpy.data.objects:
    if o.type != 'MESH': continue
    cols = [c.name for c in o.users_collection]
    if "Muscular system'" not in cols: continue
    ev = o.evaluated_get(dg); me = ev.to_mesh()
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.triangulate(bm, faces=bm.faces[:]); bm.verts.ensure_lookup_table()
    M = o.matrix_world; pos = []
    for v in bm.verts:
        w = M @ v.co; pos += [round(w.x*1000+0.9,3), round(w.z*1000-854.5,3), round(-w.y*1000-2.3,3)]
    idx = [v.index for f in bm.faces for v in f.verts]
    out.append({"source": o.name, "cols": cols, "positions": pos, "indices": idx})
    bm.free(); ev.to_mesh_clear()
json.dump(out, open(sys.argv[-1], "w"))
print("EXPORTED", len(out))
