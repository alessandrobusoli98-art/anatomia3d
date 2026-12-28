import bpy, bmesh, json, sys
names = sys.argv[sys.argv.index("--")+1].split("|"); outp = sys.argv[-1]
TARGET = 12000
out = []
for n in names:
    o = bpy.data.objects[n]
    added = None
    if o.type == 'CURVE':
        o.data.bevel_resolution = min(o.data.bevel_resolution, 2)
        o.data.resolution_u = min(o.data.resolution_u, 6)
    else:
        tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
        if tris > TARGET:
            added = o.modifiers.new("dec", "DECIMATE"); added.decimate_type = "COLLAPSE"; added.ratio = max(0.15, TARGET / tris)
    dg = bpy.context.evaluated_depsgraph_get()
    ev = o.evaluated_get(dg); me = ev.to_mesh()
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.triangulate(bm, faces=bm.faces[:]); bm.verts.ensure_lookup_table()
    M = o.matrix_world; pos = []
    for v in bm.verts:
        w = M @ v.co; pos += [round(w.x*1000+0.9,3), round(w.z*1000-854.5,3), round(-w.y*1000-2.3,3)]
    idx = [v.index for f in bm.faces for v in f.verts]
    out.append({"source": n, "positions": pos, "indices": idx})
    bm.free(); ev.to_mesh_clear()
    if added: o.modifiers.remove(added)
json.dump(out, open(outp, "w")); print("EXPORTED", len(out), sum(len(x["indices"])//3 for x in out))
