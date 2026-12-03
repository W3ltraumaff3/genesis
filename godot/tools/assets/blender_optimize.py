"""Optimise the prop GLBs for the game: decimate, downscale + JPEG-compress textures, re-export, render preview.

  blender --background --python blender_optimize.py -- <models_dir> <orig_dir> <prop> [<prop> ...]

Reads <orig_dir>/<prop>/<prop>.glb (untouched originals, kept outside the repo), writes <models_dir>/<prop>/<prop>.glb
and <models_dir>/<prop>/preview.jpg. Special fixes: lantern_post (clean solid post), market_stall (striped awning).
Origin stays at the base centre (the Pixal3D pipeline already put it there), real-world scale is kept.
"""
import bpy, bmesh, sys, math, os, pathlib
from mathutils import Vector

BUDGET = {"barrel": 3000, "crate": 3000, "bench": 3000, "bucket": 3000, "fence": 3000, "wheelbarrow": 4000,
          "lantern_post": 3500, "market_stall": 6500, "hand_cart": 6000, "haystack": 4000}
args = sys.argv[sys.argv.index("--") + 1:]
models, orig, props = pathlib.Path(args[0]), pathlib.Path(args[1]), args[2:]


def mat_simple(name, color, rough=0.8, image=None):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value = rough
    if image:
        t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = image
        m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
    else:
        b.inputs["Base Color"].default_value = (*color, 1)
    m.diffuse_color = (*color, 1)
    return m


def stripes_image(n=12, px=256):
    img = bpy.data.images.new("AwningStripes", px, px)
    red, cream = (0.62, 0.12, 0.10, 1), (0.93, 0.87, 0.74, 1)
    pix = []
    for y in range(px):
        for x in range(px):
            pix.extend(red if int(x / px * n) % 2 == 0 else cream)
    img.pixels = pix; img.pack()
    return img


def add_awning(obj):
    """Striped canvas over the gabled roof of the market stall (ridge along x, found from the roof slices)."""
    xs = 0.79
    ridge_y, ridge_z = 0.08, 2.09
    front = (-0.41, 1.66)   # y, z of the front eave
    back = (0.51, 1.58)
    bm = bmesh.new(); uv = bm.loops.layers.uv.new("UVMap")
    def quad(p0, p1, p2, p3, uvs):
        vs = [bm.verts.new(p) for p in (p0, p1, p2, p3)]
        f = bm.faces.new(vs)
        for l, u in zip(f.loops, uvs): l[uv].uv = u
    n = 12
    quad((-xs, ridge_y, ridge_z), (xs, ridge_y, ridge_z), (xs, front[0], front[1]), (-xs, front[0], front[1]), [(0, 1), (1, 1), (1, 0), (0, 0)])
    quad((xs, ridge_y, ridge_z), (-xs, ridge_y, ridge_z), (-xs, back[0], back[1]), (xs, back[0], back[1]), [(1, 1), (0, 1), (0, 0), (1, 0)])
    # hanging valances at both eaves
    quad((-xs, front[0], front[1]), (xs, front[0], front[1]), (xs, front[0] - 0.02, front[1] - 0.14), (-xs, front[0] - 0.02, front[1] - 0.14), [(0, 1), (1, 1), (1, 0), (0, 0)])
    quad((xs, back[0], back[1]), (-xs, back[0], back[1]), (-xs, back[0] + 0.02, back[1] - 0.14), (xs, back[0] + 0.02, back[1] - 0.14), [(1, 1), (0, 1), (0, 0), (1, 0)])
    me = bpy.data.meshes.new("Awning"); bm.to_mesh(me); bm.free()
    aw = bpy.data.objects.new("Awning", me); bpy.context.collection.objects.link(aw)
    # thicken a little so it is visible from below as well
    sol = aw.modifiers.new("Solid", "SOLIDIFY"); sol.thickness = 0.015; sol.offset = 1
    aw.data.materials.append(mat_simple("M_Awning", (1, 1, 1), 0.85, stripes_image()))
    bpy.context.view_layer.objects.active = aw
    bpy.ops.object.modifier_apply(modifier="Solid")
    return aw


def fix_lantern_post(obj):
    """The generated post had a patchy, holey texture: replace everything below the lantern with a clean solid post."""
    bm = bmesh.new(); bm.from_mesh(obj.data)
    kill = [f for f in bm.faces if sum(v.co.z for v in f.verts) / len(f.verts) < 1.22]
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(obj.data); bm.free()
    post = bpy.data.meshes.new("Post"); b2 = bmesh.new()
    bmesh.ops.create_cube(b2, size=1.0)
    for v in b2.verts:
        v.co.x = 0.02 + v.co.x * 0.22; v.co.y = 0.03 + v.co.y * 0.22; v.co.z = (v.co.z + 0.5) * 1.30
    bmesh.ops.bevel(b2, geom=b2.edges[:], offset=0.01, segments=1, affect="EDGES")
    b2.to_mesh(post); b2.free()
    po = bpy.data.objects.new("PostBox", post); bpy.context.collection.objects.link(po)
    po.data.materials.append(mat_simple("M_PostWood", (0.20, 0.12, 0.07), 0.85))
    return po


def shrink_images(sizes):
    for im in list(bpy.data.images):
        key = next((k for k in sizes if k in im.name), None)
        if key and im.size[0] > sizes[key]:
            im.scale(sizes[key], sizes[key])


def tris(o): return sum(len(p.vertices) - 2 for p in o.data.polygons)


def render_preview(path):
    bpy.ops.object.select_all(action="DESELECT")
    objs = [o for o in bpy.data.objects if o.type == "MESH"]
    pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
    mn = Vector([min(p[i] for p in pts) for i in range(3)]); mx = Vector([max(p[i] for p in pts) for i in range(3)])
    c = (mn + mx) / 2; r = (mx - mn).length
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading; sh.light = "STUDIO"; sh.color_type = "TEXTURE"; sh.show_shadows = True
    sc.render.resolution_x = sc.render.resolution_y = 512
    sc.render.image_settings.file_format = "JPEG"; sc.render.image_settings.quality = 85
    sc.world = bpy.data.worlds.new("W"); sc.world.color = (0.75, 0.75, 0.75)
    sc.view_settings.view_transform = "Standard"
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); sc.collection.objects.link(cam); sc.camera = cam
    d = Vector((1.0, -1.25, 0.8)).normalized() * r * 1.55
    cam.location = c + d
    cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = str(path); bpy.ops.render.render(write_still=True)


for prop in props:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    src = orig / prop / f"{prop}.glb"
    before = src.stat().st_size
    bpy.ops.import_scene.gltf(filepath=str(src))
    obj = [o for o in bpy.data.objects if o.type == "MESH"][0]
    bpy.context.view_layer.objects.active = obj
    extra = []
    if prop == "lantern_post": extra.append(fix_lantern_post(obj))
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.mesh.remove_doubles(threshold=0.0004); bpy.ops.object.mode_set(mode='OBJECT')
    n0 = tris(obj)
    d = obj.modifiers.new("Dec", "DECIMATE"); d.ratio = min(1.0, BUDGET[prop] / n0); d.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier="Dec")
    if prop == "market_stall": extra.append(add_awning(obj))
    shrink_images({"BaseColor": 1024, "Normal": 512, "ORM": 512})
    # join extras into one object (separate materials remain; the generated texture material stays unique)
    if extra:
        bpy.ops.object.select_all(action="DESELECT")
        for o in [obj] + extra: o.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.join()
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    out = models / prop / f"{prop}.glb"
    bpy.ops.export_scene.gltf(filepath=str(out), export_format="GLB", export_image_format="JPEG", export_jpeg_quality=82,
                              export_apply=True, export_materials="EXPORT")
    render_preview(models / prop / "preview.jpg")
    print("OPT", prop, "tris", n0, "->", tris(obj), "size MB", round(before / 1e6, 2), "->", round(out.stat().st_size / 1e6, 2))
