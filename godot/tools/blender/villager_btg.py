"""Optional body-type shape keys from the purchased Body Type Generator Pro
add-on (GPL-3 tool, not part of this repository).

If the add-on is found (env BTG_ADDON_DIR, default the maintainer's download
folder) the generator places its 19 guide markers from our known body
landmarks, lets it generate zones and preset shape keys on a copy of each body
mesh, and copies the deltas back as generic keys build_slim, build_heavy,
build_strong, build_old, build_curvy. Head and hands are excluded (hair, hats
and props are separate meshes that must keep fitting). Without the add-on the
bodies simply have no build keys; the game handles both.
"""

import os
import sys

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

import villager_lib as L
import villager_bodies as B

DEFAULT_DIR = r"D:/Game Dev Assets/Superhive/Body Type Generator Pro v3.1/addon_windows"
# generic key -> preset per sex
KEYS = {
    "MALE": {"build_slim": "SLIM", "build_heavy": "HEAVY", "build_strong": "MUSCULAR", "build_old": "ELDERLY"},
    "FEMALE": {"build_slim": "SLIM", "build_heavy": "HEAVY", "build_strong": "ATHLETIC", "build_curvy": "CURVY"},
}
_enabled = None


def enable():
    """Returns True when the add-on is available and enabled."""
    global _enabled
    if _enabled is not None:
        return _enabled
    path = os.environ.get("BTG_ADDON_DIR", DEFAULT_DIR)
    _enabled = False
    if os.path.isdir(os.path.join(path, "body_type_generator_pro")):
        if path not in sys.path:
            sys.path.append(path)
        try:
            import addon_utils
            addon_utils.enable("body_type_generator_pro", default_set=True)
            _enabled = hasattr(bpy.context.scene, "btg")
        except Exception as e:  # noqa: BLE001 - optional tool
            print("BTG not usable:", e)
    print("Body Type Generator Pro:", "enabled" if _enabled else "not found (no build shape keys)")
    return _enabled


def _markers(obj, P):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bvh = BVHTree.FromBMesh(bm)

    def surf(p, d=None):
        p = Vector(p)
        if d is not None:
            hit = bvh.ray_cast(p - Vector(d) * 0.5, Vector(d), 1.0)
            if hit[0] is not None:
                return hit[0]
        return bvh.find_nearest(p)[0]

    pts = L.rig_points(P)
    hc = B.head_centre(P)
    fwd = (0, 1, 0)
    m = {
        "HeadTop": surf(hc + Vector((0, 0, 0.3)), (0, 0, -1)),
        "Chin": surf(hc + Vector((0, -0.1, -0.13))),
        "NeckBase": surf(Vector((0, 0, P["neck"])), fwd),
        "ChestCenter": surf(Vector((0, 0, P["chest"] + 0.06)), fwd),
        "UnderChest": surf(Vector((0, 0, P["chest"] - 0.03)), fwd),
        "WaistCenter": surf(Vector((0, 0, P["belt"])), fwd),
        "BellyCenter": surf(Vector((0, 0, (P["belt"] + P["hip"]) * 0.5)), fwd),
        "PelvisCenter": surf(Vector((0, 0, P["hip"] - 0.02)), fwd),
        "Crotch": surf(Vector((0, 0.0, P["hip"] - 0.09)), (0, 0, 1)),
    }
    for s, side in ((1, "L"), (-1, "R")):
        pre = "Left" if s > 0 else "Right"
        m["Shoulder_" + side] = surf(pts[pre + "UpperArm"][0] + Vector((0, 0, 0.05)))
        m["Waist_" + side] = surf(Vector((s * 0.4, 0, P["belt"])), (-s, 0, 0))
        m["Hip_" + side] = surf(Vector((s * 0.5, 0, P["hip"] - 0.03)), (-s, 0, 0))
        m["Knee_" + side] = surf(Vector((s * P["leg_x"], 0, P["knee"])), fwd)
        m["Ankle_" + side] = surf(Vector((s * P["leg_x"], 0, P["ankle"] + 0.02)), fwd)
    bm.free()
    return m


def add_build_keys(obj, P, sex, scratch):
    """Adds build_* shape keys to obj (a skinned body mesh). Returns their names."""
    if not enable():
        return []
    from body_type_generator_pro.core.smart_placement import create_marker_empty
    from body_type_generator_pro.core.guide_system import validate_marker_positions
    work = obj.copy()
    work.data = obj.data.copy()
    work.parent = None
    work.modifiers.clear()
    for vg in list(work.vertex_groups):
        work.vertex_groups.remove(vg)
    scratch.objects.link(work)
    for o in [o for o in bpy.data.objects if o.name.startswith("BTG_")]:
        bpy.data.objects.remove(o, do_unlink=True)
    for k, v in _markers(work, P).items():
        create_marker_empty("BTG_Point_" + k, v)
    problems = validate_marker_positions(work)
    if problems:
        print("BTG markers rejected on %s: %s" % (obj.name, problems))
        _cleanup(work)
        return []
    sc = bpy.context.scene
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    bpy.context.view_layer.objects.active = work
    work.select_set(True)
    sc.btg.body_mesh = work
    sc.btg.sex_preset = sex
    made = []
    # Head/hands keep their shape: accessories and props are separate meshes.
    keep = [1.0] * len(obj.data.vertices)
    for name in ("Head", "LeftHand", "RightHand"):
        vg = obj.vertex_groups.get(name)
        if vg is None:
            continue
        for v in obj.data.vertices:
            for g in v.groups:
                if g.group == vg.index:
                    keep[v.index] = max(0.0, keep[v.index] - g.weight)
    for generic, preset in KEYS[sex].items():
        try:
            r = bpy.ops.btg.create_preset_shapekey(preset_key=preset)
        except Exception as e:  # noqa: BLE001 - optional tool
            print("BTG preset %s failed on %s: %s" % (preset, obj.name, e))
            continue
        if "FINISHED" not in r or work.data.shape_keys is None:
            continue
        src = work.data.shape_keys.key_blocks.get("BTG_%s_%s" % (sex.capitalize(), preset.capitalize()))
        if src is None:
            continue
        if obj.data.shape_keys is None:
            obj.shape_key_add(name="Basis", from_mix=False)
        dst = obj.shape_key_add(name=generic, from_mix=False)
        basis = work.data.shape_keys.key_blocks["Basis"]
        for i in range(len(obj.data.vertices)):
            d = (src.data[i].co - basis.data[i].co) * keep[i]
            dst.data[i].co = obj.data.vertices[i].co + d
        dst.value = 0.0
        made.append(generic)
    _cleanup(work)
    return made


def _cleanup(work):
    for o in [o for o in bpy.data.objects if o.name.startswith("BTG_")]:
        bpy.data.objects.remove(o, do_unlink=True)
    bpy.context.scene.btg.body_mesh = None
    me = work.data
    bpy.data.objects.remove(work, do_unlink=True)
    bpy.data.meshes.remove(me)
