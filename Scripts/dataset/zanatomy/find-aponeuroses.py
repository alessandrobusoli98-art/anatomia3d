import bpy, re
pat = re.compile(r"aponeur|fascia|retinac|membrane|sheath|tract|galea|linea alba|raphe|septum", re.I)
for o in bpy.data.objects:
    if o.type == 'MESH' and pat.search(o.name):
        print("OBJ|%s|%d|%s|%s" % (o.name, len(o.data.polygons), ",".join(m.name for m in o.data.materials if m), ",".join(c.name for c in o.users_collection)[:40]))
