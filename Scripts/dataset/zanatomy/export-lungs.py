import bpy, bmesh, json, sys
names = ["Superior lobe of right lung", "Middle lobe of right lung", "Inferior lobe of right lung",
         "Superior lobe of left lung", "Inferior lobe of left lung", "Main bronchus.r", "Main bronchus.l"]
out = []
dg = bpy.context.evaluated_depsgraph_get()
for n in names:
    o = bpy.data.objects[n]
    ev = o.evaluated_get(dg)
    me = ev.to_mesh()
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.triangulate(bm, faces=bm.faces[:]); bm.verts.ensure_lookup_table()
    M = o.matrix_world
    pos = []
    for v in bm.verts:
        w = M @ v.co
        # Trasformazione Z-Anatomy → pack, verificata sulle impronte.
        pos += [w.x * 1000 + 0.9, w.z * 1000 - 854.5, -w.y * 1000 - 2.3]
    idx = [v.index for f in bm.faces for v in f.verts]
    out.append({"source": n, "positions": pos, "indices": idx})
    bm.free(); ev.to_mesh_clear()
    print("EXP|%s|%d verts|%d tris" % (n, len(pos)//3, len(idx)//3))
json.dump(out, open(sys.argv[-1], "w"))
