import bpy, bmesh, json, sys
names = sys.argv[sys.argv.index("--")+1].split("|"); outp = sys.argv[-1]
out = []; dg = bpy.context.evaluated_depsgraph_get()
for n in names:
    o = bpy.data.objects[n]; ev = o.evaluated_get(dg); me = ev.to_mesh()
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.triangulate(bm, faces=bm.faces[:]); bm.verts.ensure_lookup_table()
    M = o.matrix_world; pos = []
    for v in bm.verts:
        w = M @ v.co; pos += [w.x*1000+0.9, w.z*1000-854.5, -w.y*1000-2.3]
    out.append({"source": n, "positions": pos, "indices": [v.index for f in bm.faces for v in f.verts]})
    bm.free(); ev.to_mesh_clear()
json.dump(out, open(outp, "w")); print("EXPORTED", len(out))
