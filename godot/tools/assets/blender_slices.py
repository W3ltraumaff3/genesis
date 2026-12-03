"""blender --background --python blender_slices.py -- <glb>   prints vertex extents per height slice (design aid)."""
import bpy, sys
path = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=path)
o = [o for o in bpy.data.objects if o.type == "MESH"][0]
vs = [o.matrix_world @ v.co for v in o.data.vertices]
zmax = max(v.z for v in vs)
n = 20
for i in range(n):
    lo, hi = zmax * i / n, zmax * (i + 1) / n
    s = [v for v in vs if lo <= v.z < hi]
    if s:
        print("SLICE z %.2f-%.2f n=%d x[%.2f,%.2f] y[%.2f,%.2f]" % (lo, hi, len(s), min(v.x for v in s), max(v.x for v in s), min(v.y for v in s), max(v.y for v in s)))
