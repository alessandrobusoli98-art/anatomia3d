import bpy, re
pat = re.compile(r"tendon|aponeur|calcane|achill|retinac", re.I)
for o in bpy.data.objects:
    if o.type == 'MESH' and pat.search(o.name):
        print("OBJ|%s|%d|%s" % (o.name, len(o.data.polygons), ",".join(m.name for m in o.data.materials if m)))
