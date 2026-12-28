import bpy, re
pat = re.compile(r"lung|lobe of|pleura|bronch", re.I)
for o in bpy.data.objects:
    if o.type == 'MESH' and pat.search(o.name):
        me = o.data
        print("OBJ|%s|%d|%s" % (o.name, len(me.polygons), ",".join(m.name for m in me.materials if m)))
