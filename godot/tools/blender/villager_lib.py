"""Shared helpers for the villager generator (run inside Blender 5.x).

Coordinates are Blender's: Z up, the character faces -Y, its left side is +X.
The glTF exporter turns that into Godot's Y up with the character facing +Z.

Everything here is deterministic: no randomness without an explicit seed.
"""

import math
import random

import bmesh
import bpy
from mathutils import Matrix, Quaternion, Vector, Euler
from mathutils.bvhtree import BVHTree

# --- zones (UV2.x) -----------------------------------------------------------------
# The Godot shader colours each zone from per-instance palette slots, or from a
# fixed colour for prop materials. Keep in sync with
# godot/src/view/characters/villager.gdshader.
SKIN, TOP, FOREARM, ACCENT, BOTTOM, SHIN, SHOES, BELT, APRON, HAIR, HAT, HAT2 = range(12)
METAL, WOOD, STRAW, LINEN, STONE, DARKWOOD, BREAD, RED, GREEN, ORANGE, SOLE, BABYFACE, APRON_BIB, EYE_WHITE, IRIS, PUPIL, SHAWL = range(12, 29)
# Body zones the shader can collapse (toggle without extra draw calls).
COLLAPSE_APRON = APRON

# --- skeleton ----------------------------------------------------------------------
# Godot SkeletonProfileHumanoid names, plus a prop bone on each hand.
BONES = [
    ("Root", None),
    ("Hips", "Root"),
    ("Spine", "Hips"),
    ("Chest", "Spine"),
    ("Neck", "Chest"),
    ("Head", "Neck"),
    # Hair, hats and beards bind here (at the head centre), so a body with a
    # different head can scale/fit the whole kit by posing one bone.
    ("HeadAcc", "Head"),
    ("LeftShoulder", "Chest"),
    ("LeftUpperArm", "LeftShoulder"),
    ("LeftLowerArm", "LeftUpperArm"),
    ("LeftHand", "LeftLowerArm"),
    ("LeftProp", "LeftHand"),
    ("RightShoulder", "Chest"),
    ("RightUpperArm", "RightShoulder"),
    ("RightLowerArm", "RightUpperArm"),
    ("RightHand", "RightLowerArm"),
    ("RightProp", "RightHand"),
    ("LeftUpperLeg", "Hips"),
    ("LeftLowerLeg", "LeftUpperLeg"),
    ("LeftFoot", "LeftLowerLeg"),
    ("LeftToes", "LeftFoot"),
    ("RightUpperLeg", "Hips"),
    ("RightLowerLeg", "RightUpperLeg"),
    ("RightFoot", "RightLowerLeg"),
    ("RightToes", "RightFoot"),
]
BONE_NAMES = [b[0] for b in BONES]
DEFORM_BONES = [b for b in BONE_NAMES if b != "Root"]
# Arms hang in an A-pose this many degrees out from vertical.
ARM_ANGLE = 38.0


def arm_dir(side):
    a = math.radians(ARM_ANGLE)
    return Vector((side * math.sin(a), 0.0, -math.cos(a)))


def rig_points(P):
    """Bone head/tail positions (and roll reference) for a body proportion dict P."""
    pts = {}
    pts["Root"] = (Vector((0, 0, 0)), Vector((0, 0, 0.12)), Vector((0, -1, 0)))
    pts["Hips"] = (Vector((0, 0, P["hip"])), Vector((0, 0, P["spine"])), Vector((0, -1, 0)))
    pts["Spine"] = (Vector((0, 0, P["spine"])), Vector((0, 0, P["chest"])), Vector((0, -1, 0)))
    pts["Chest"] = (Vector((0, 0, P["chest"])), Vector((0, 0, P["neck"])), Vector((0, -1, 0)))
    pts["Neck"] = (Vector((0, 0, P["neck"])), Vector((0, 0, P["head"])), Vector((0, -1, 0)))
    pts["Head"] = (Vector((0, 0, P["head"])), Vector((0, 0, P["head"] + 0.27)), Vector((0, -1, 0)))
    hc = Vector((0, 0, P["head"])) + Vector(P.get("head_acc", (0.0, -0.006, 0.128)))
    pts["HeadAcc"] = (hc, hc + Vector((0, 0, 0.1)), Vector((0, -1, 0)))
    for side, pre in ((1, "Left"), (-1, "Right")):
        sh = Vector((side * 0.035, 0.0, P["shoulder"] - 0.02))
        ua = Vector((side * P["sh_x"], 0.0, P["shoulder"]))
        d = arm_dir(side)
        la = ua + d * P["upper"]
        hd = la + d * P["lower"]
        ht = hd + d * 0.1
        pts[pre + "Shoulder"] = (sh, ua, Vector((0, -1, 0)))
        pts[pre + "UpperArm"] = (ua, la, Vector((0, -1, 0)))
        pts[pre + "LowerArm"] = (la, hd, Vector((0, -1, 0)))
        pts[pre + "Hand"] = (hd, ht, Vector((0, -1, 0)))
        pc = hd + d * 0.05
        pts[pre + "Prop"] = (pc, pc + d * 0.06, Vector((0, -1, 0)))
        lx = side * P["leg_x"]
        hip = Vector((lx, 0.0, P["hip"] - 0.04))
        knee = Vector((lx, -0.008, P["knee"]))
        ankle = Vector((lx, 0.0, P["ankle"]))
        ball = Vector((lx, -P["foot"] * 0.62, 0.025))
        toe = Vector((lx, -P["foot"] * 0.95, 0.025))
        pts[pre + "UpperLeg"] = (hip, knee, Vector((0, -1, 0)))
        pts[pre + "LowerLeg"] = (knee, ankle, Vector((0, -1, 0)))
        pts[pre + "Foot"] = (ankle, ball, Vector((0, 0, 1)))
        pts[pre + "Toes"] = (ball, toe, Vector((0, 0, 1)))
    return pts


def make_armature(name, P, collection, points=None):
    arm = bpy.data.armatures.new(name)
    obj = bpy.data.objects.new(name, arm)
    collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    for o in bpy.data.objects:
        if o.name in bpy.context.view_layer.objects:
            o.select_set(False)
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    pts = points or rig_points(P)
    ebs = {}
    for bname, parent in BONES:
        h, t, roll_ref = pts[bname]
        eb = arm.edit_bones.new(bname)
        eb.head = h
        eb.tail = t
        eb.align_roll(roll_ref)
        eb.use_deform = bname in DEFORM_BONES
        if parent:
            eb.parent = ebs[parent]
        ebs[bname] = eb
    bpy.ops.object.mode_set(mode="OBJECT")
    obj["rig_points"] = {k: [list(v[0]), list(v[1])] for k, v in pts.items()}
    return obj


def bone_segments(P):
    pts = rig_points(P)
    return {k: (v[0], v[1]) for k, v in pts.items()}


# --- geometry -----------------------------------------------------------------------

class Geo:
    """A small polygon soup (quads/tris/ngons)."""

    def __init__(self):
        self.v = []
        self.f = []

    def add_v(self, p):
        self.v.append(Vector(p))
        return len(self.v) - 1

    def add_f(self, idx):
        self.f.append(tuple(idx))

    def merge(self, other):
        o = len(self.v)
        self.v.extend([Vector(p) for p in other.v])
        self.f.extend([tuple(i + o for i in f) for f in other.f])
        return self

    def transform(self, m):
        self.v = [m @ p for p in self.v]
        return self


def _frame(t):
    t = t.normalized()
    ref = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((0, -1, 0))
    u = ref.cross(t).normalized()
    w = t.cross(u).normalized()
    return u, w


def loft(rings, segs, cap0=True, cap1=True, frames=None, shape=None):
    """Tube through ring centres. rings: list of (centre, rx, ry) or
    (centre, rx, ry, exponent). The ring plane is perpendicular to the path
    (or given per ring by frames: list of (u, w) axes). shape(i, a) -> radius
    multiplier for ring i at angle a. Angle 0 points along u.
    """
    g = Geo()
    n = len(rings)
    idx = []
    for i, r in enumerate(rings):
        c = Vector(r[0])
        rx, ry = r[1], r[2]
        ex = r[3] if len(r) > 3 else 2.0
        if frames is not None:
            u, w = frames[i]
        else:
            if i == 0:
                t = Vector(rings[1][0]) - c
            elif i == n - 1:
                t = c - Vector(rings[i - 1][0])
            else:
                t = Vector(rings[i + 1][0]) - Vector(rings[i - 1][0])
            u, w = _frame(t)
        row = []
        for j in range(segs):
            a = 2 * math.pi * j / segs
            ca, sa = math.cos(a), math.sin(a)
            # Superellipse: exponent > 2 makes a boxier, chunkier section.
            px = math.copysign(abs(ca) ** (2.0 / ex), ca)
            py = math.copysign(abs(sa) ** (2.0 / ex), sa)
            k = shape(i, a) if shape else 1.0
            row.append(g.add_v(c + u * (px * rx * k) + w * (py * ry * k)))
        idx.append(row)
    for i in range(n - 1):
        for j in range(segs):
            j2 = (j + 1) % segs
            g.add_f((idx[i][j], idx[i][j2], idx[i + 1][j2], idx[i + 1][j]))
    if cap0:
        c = sum((g.v[k] for k in idx[0]), Vector()) / segs
        ci = g.add_v(c)
        for j in range(segs):
            g.add_f((idx[0][(j + 1) % segs], idx[0][j], ci))
    if cap1:
        c = sum((g.v[k] for k in idx[-1]), Vector()) / segs
        ci = g.add_v(c)
        for j in range(segs):
            g.add_f((idx[-1][j], idx[-1][(j + 1) % segs], ci))
    return g


def ellipsoid(c, r, segs=8, rings=6, fn=None):
    """UV ellipsoid; fn(dir) -> radius multiplier for shaping."""
    g = Geo()
    c = Vector(c)
    top = g.add_v(c + Vector((0, 0, r[2] * (fn(Vector((0, 0, 1))) if fn else 1.0))))
    rows = []
    for i in range(1, rings):
        el = math.pi / 2 - math.pi * i / rings
        row = []
        for j in range(segs):
            az = 2 * math.pi * j / segs
            d = Vector((math.cos(el) * math.cos(az), math.cos(el) * math.sin(az), math.sin(el)))
            k = fn(d) if fn else 1.0
            row.append(g.add_v(c + Vector((d.x * r[0], d.y * r[1], d.z * r[2])) * k))
        rows.append(row)
    bot = g.add_v(c - Vector((0, 0, r[2] * (fn(Vector((0, 0, -1))) if fn else 1.0))))
    for j in range(segs):
        j2 = (j + 1) % segs
        g.add_f((top, rows[0][j], rows[0][j2]))
    for i in range(len(rows) - 1):
        for j in range(segs):
            j2 = (j + 1) % segs
            g.add_f((rows[i][j], rows[i + 1][j], rows[i + 1][j2], rows[i][j2]))
    for j in range(segs):
        j2 = (j + 1) % segs
        g.add_f((rows[-1][j], bot, rows[-1][j2]))
    return g


def box(c, half, bevel_rings=False):
    c = Vector(c)
    hx, hy, hz = half
    g = Geo()
    for z in (-hz, hz):
        for y in (-hy, hy):
            for x in (-hx, hx):
                g.add_v(c + Vector((x, y, z)))
    for f in ((0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)):
        g.add_f(f)
    return g


def lathe(profile, segs, cap_bottom=False, cap_top=False, center=(0, 0), squash=1.0, shape=None):
    """Surface of revolution around Z: profile = [(z, r), ...] bottom to top."""
    rings = []
    frames = []
    for (z, r) in profile:
        rings.append(((center[0], center[1], z), r, r * squash))
        frames.append((Vector((1, 0, 0)), Vector((0, 1, 0))))
    return loft(rings, segs, cap0=cap_bottom, cap1=cap_top, frames=frames, shape=shape)


# --- parts and mesh assembly -----------------------------------------------------------

class Part:
    """A piece of a character mesh before subdivision.

    zone: int, or fn(centre, normal) -> int (evaluated per final face).
    weights: list of bone names (distance-weighted), or fn(pos) -> {bone: w}.
    uv: fn(face_centre, vertex_pos) -> (u, v) or None (no face texture).
    """

    def __init__(self, name, geo, zone, weights, subdiv=1, uv=None, solidify=0.0, smooth=True,
                 lod_subdiv=None, recalc=True, vertex_weights=None, shape_keys=None):
        self.recalc = recalc
        # Optional per-vertex data (only kept when the part is not subdivided):
        # vertex_weights: [{bone: w}] per geo vertex; shape_keys: {name: [Vector]}.
        self.vertex_weights = vertex_weights
        self.shape_keys = shape_keys
        self.name = name
        self.geo = geo
        self.zone = zone
        self.weights = weights
        self.subdiv = subdiv
        self.uv = uv
        self.solidify = solidify
        self.smooth = smooth
        self.lod_subdiv = lod_subdiv


def _geo_to_mesh(name, geo):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(p) for p in geo.v], [], [tuple(f) for f in geo.f])
    me.validate(clean_customdata=False)
    me.update()
    return me


def evaluate_part(part, level, scratch):
    """Applies solidify + subdivision; returns (verts, faces) lists."""
    me = _geo_to_mesh("tmp_" + part.name, part.geo)
    obj = bpy.data.objects.new("tmp_" + part.name, me)
    scratch.objects.link(obj)
    if part.recalc:
        # Consistent outward normals (closed parts; open sheets keep their winding).
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(me)
        bm.free()
    if part.solidify > 0.0:
        m = obj.modifiers.new("solid", "SOLIDIFY")
        m.thickness = part.solidify
        m.offset = -1.0
        m.use_even_offset = True
    if level > 0:
        m = obj.modifiers.new("subd", "SUBSURF")
        m.levels = level
        m.render_levels = level
        m.quality = 3
        m.boundary_smooth = "PRESERVE_CORNERS"
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me2 = bpy.data.meshes.new_from_object(ev)
    verts = [v.co.copy() for v in me2.vertices]
    faces = [tuple(p.vertices) for p in me2.polygons]
    bpy.data.objects.remove(obj)
    bpy.data.meshes.remove(me)
    bpy.data.meshes.remove(me2)
    return verts, faces


def _seg_dist(p, a, b):
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
    return (a + ab * t - p).length


def distance_weights(p, bones, segs, power=4.0, keep=4, bias=None):
    ws = {}
    for b in bones:
        a, c = segs[b]
        d = _seg_dist(p, a, c) * (bias.get(b, 1.0) if bias else 1.0)
        ws[b] = 1.0 / (d ** power + 1e-7)
    top = sorted(ws.items(), key=lambda kv: -kv[1])[:keep]
    tot = sum(w for _, w in top)
    out = {b: w / tot for b, w in top if w / tot > 0.01}
    tot = sum(out.values())
    return {b: w / tot for b, w in out.items()}


def build_mesh_object(name, parts, segs, collection, scratch, lod=0, ao=True, armature=None):
    """Assembles parts into one skinned mesh object with UV (face) and UV2 (zone, AO)."""
    verts, faces, fzone, fuv, vweights = [], [], [], [], []
    smooth_flags = []
    keys = {}   # name -> {vertex index: position}
    for part in parts:
        level = part.subdiv
        if lod >= 1:
            level = 0 if part.lod_subdiv is None else part.lod_subdiv[min(lod, len(part.lod_subdiv)) - 1]
        pv, pf = evaluate_part(part, level, scratch)
        off = len(verts)
        verts.extend(pv)
        exact = level == 0 and part.solidify == 0.0 and len(pv) == len(part.geo.v)
        if exact and part.shape_keys:
            for kname, kpos in part.shape_keys.items():
                d = keys.setdefault(kname, {})
                for i, kp in enumerate(kpos):
                    d[off + i] = kp
        for vi, v in enumerate(pv):
            if exact and part.vertex_weights is not None:
                vweights.append(part.vertex_weights[vi])
            elif callable(part.weights):
                vweights.append(part.weights(v))
            elif isinstance(part.weights, dict):
                vweights.append(dict(part.weights))
            else:
                vweights.append(distance_weights(v, part.weights, segs))
        for f in pf:
            ff = tuple(i + off for i in f)
            faces.append(ff)
            cen = sum((verts[i] for i in ff), Vector()) / len(ff)
            nrm = _poly_normal([verts[i] for i in ff])
            z = part.zone(cen, nrm) if callable(part.zone) else part.zone
            fzone.append(z)
            if part.uv is not None:
                fuv.append([part.uv(cen, verts[i]) for i in ff])
            else:
                fuv.append(None)
            smooth_flags.append(part.smooth)
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(p) for p in verts], [], faces)
    me.update()
    for poly, sm in zip(me.polygons, smooth_flags):
        poly.use_smooth = sm
    obj = bpy.data.objects.new(name, me)
    collection.objects.link(obj)
    # AO by ray casting against the assembled mesh.
    ao_v = [1.0] * len(verts)
    if ao:
        ao_v = vertex_ao(me)
    uv0 = me.uv_layers.new(name="UVMap")
    uv1 = me.uv_layers.new(name="UV2")
    for poly, z, fu in zip(me.polygons, fzone, fuv):
        for k, li in enumerate(poly.loop_indices):
            vi = me.loops[li].vertex_index
            if fu is not None and fu[k] is not None:
                uv0.data[li].uv = fu[k]
            else:
                uv0.data[li].uv = (-1.0, -1.0)
            # glTF flips V on export (v' = 1 - v), so store 1 - ao.
            uv1.data[li].uv = (float(z), 1.0 - ao_v[vi])
    # Skin weights.
    groups = {}
    for b in DEFORM_BONES:
        groups[b] = obj.vertex_groups.new(name=b)
    for i, ws in enumerate(vweights):
        for b, w in ws.items():
            groups[b].add([i], w, "REPLACE")
    if keys:
        obj.shape_key_add(name="Basis", from_mix=False)
        for kname, d in keys.items():
            kb = obj.shape_key_add(name=kname, from_mix=False)
            for i, kp in d.items():
                kb.data[i].co = kp
            kb.value = 0.0
    if armature is not None:
        obj.parent = armature
        m = obj.modifiers.new("Armature", "ARMATURE")
        m.object = armature
    return obj


def _poly_normal(pts):
    n = Vector()
    for i in range(len(pts)):
        a = pts[i]
        b = pts[(i + 1) % len(pts)]
        n.x += (a.y - b.y) * (a.z + b.z)
        n.y += (a.z - b.z) * (a.x + b.x)
        n.z += (a.x - b.x) * (a.y + b.y)
    return n.normalized() if n.length > 1e-12 else Vector((0, 0, 1))


def _hemisphere_dirs(n=24, seed=7):
    rnd = random.Random(seed)
    dirs = []
    for i in range(n):
        # Cosine-weighted hemisphere around +Z.
        u, v = (i + rnd.random()) / n, rnd.random()
        r = math.sqrt(u)
        th = 2 * math.pi * v
        dirs.append(Vector((r * math.cos(th), r * math.sin(th), math.sqrt(max(0.0, 1 - u)))))
    return dirs


def vertex_ao(me, dist=0.22, strength=0.85):
    me.calc_loop_triangles()
    bm = bmesh.new()
    bm.from_mesh(me)
    bvh = BVHTree.FromBMesh(bm)
    bm.verts.ensure_lookup_table()
    dirs = _hemisphere_dirs()
    out = []
    for v in bm.verts:
        n = v.normal
        if n.length < 0.5:
            out.append(1.0)
            continue
        q = n.to_track_quat("Z", "Y")
        occ = 0
        o = v.co + n * 0.004
        for d in dirs:
            hit = bvh.ray_cast(o, q @ d, dist)
            if hit[0] is not None:
                occ += 1
        a = 1.0 - strength * occ / len(dirs)
        out.append(max(0.15, a))
    bm.free()
    return out


# --- scene helpers ------------------------------------------------------------------------

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for c in list(bpy.data.collections):
        bpy.data.collections.remove(c)


def new_collection(name):
    c = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(c)
    return c


def export_glb(path, objects, animations=False):
    for o in bpy.data.objects:
        if o.name in bpy.context.view_layer.objects:
            o.select_set(False)
    for o in objects:
        o.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_texcoords=True,
        export_normals=True,
        export_tangents=False,
        export_materials="NONE",
        export_vertex_color="NONE",
        export_skins=True,
        export_influence_nb=4,
        export_def_bones=False,
        export_morph=True,
        export_morph_normal=False,
        export_morph_animation=False,
        export_animations=animations,
        export_animation_mode="ACTIONS",
        export_force_sampling=True,
        export_frame_step=1,
        export_optimize_animation_size=False,
        export_anim_single_armature=True,
        export_reset_pose_bones=True,
        export_rest_position_armature=True,
        export_leaf_bone=False,
        export_cameras=False,
        export_lights=False,
        export_extras=False,
        export_image_format="NONE",
    )
