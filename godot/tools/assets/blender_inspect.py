"""blender --background --python blender_inspect.py -- <glb> ...   prints tris, bbox, materials and images."""
import bpy, sys
for path in sys.argv[sys.argv.index("--") + 1:]:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    for o in bpy.data.objects:
        if o.type == "MESH":
            me = o.data
            xs = [o.matrix_world @ v.co for v in me.vertices]
            mn = [min(p[i] for p in xs) for i in range(3)]; mx = [max(p[i] for p in xs) for i in range(3)]
            print("INSPECT", path.split("/")[-1], o.name, "tris", sum(len(p.vertices) - 2 for p in me.polygons),
                  "bbox", [round(a, 3) for a in mn], [round(a, 3) for a in mx], "mats", [m.name for m in me.materials])
    for im in bpy.data.images:
        print("  IMG", im.name, tuple(im.size))
