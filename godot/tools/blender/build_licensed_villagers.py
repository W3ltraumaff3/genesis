"""Turns the purchased stylized body packs into villager bodies for the game.

The packs (Superhive "Base Meshes Collection": 09 stylized bodies, 10 the same
bodies with facial shape keys) may not be redistributed, so this script reads
them from the maintainer's disk and writes into the gitignored
godot/assets/licensed/characters/. The game prefers these bodies when present
and falls back to the committed kit (build_villagers.py) otherwise.

  blender -b --python godot/tools/blender/build_licensed_villagers.py -- \
      [--src "D:/Game Dev Assets/Superhive/Base Meshes Collection"] [--out dir] [--only adult_m,child_f]

Per body: drop the sculpted hair and mouth interior, keep body and eyeballs,
re-rig onto our skeleton (same bone names and roll rules as the kit, so the
kit's animations, props and hair work unchanged; hair/hats are fitted with the
HeadAcc bone), paint clothing zones and add skirts/hems/belts/aprons from
measured proportions, decimate to three LODs and carry four expression shape
keys (expr_smile, expr_sad, expr_open, expr_angry) onto LOD0.
"""

import json
import math
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402
from mathutils.kdtree import KDTree  # noqa: E402
from mathutils.geometry import barycentric_transform  # noqa: E402

import villager_lib as L  # noqa: E402
import villager_bodies as B  # noqa: E402
import villager_faces as F  # noqa: E402
import villager_garments as G  # noqa: E402
from villager_lib import (SKIN, TOP, FOREARM, ACCENT, BOTTOM, SHIN, SHOES, BELT, SOLE, EYE_WHITE, IRIS, PUPIL)  # noqa: E402

DEFAULT_SRC = r"D:/Game Dev Assets/Superhive/Base Meshes Collection"
P10 = "10_Stylized_Human_Body_Base_IK_FK_Rig_Shape_Keys"
P09 = "09_Stylized_Human_Body_Base_Mesh_3D_Model_Pack"
# variant -> (pack, folder, outfits)
BODIES = {
    "adult_m": (P10, "Male_Shape_Keys", ["tunic", "robe"]),
    "adult_f": (P10, "Female_Shape_Keys", ["dress", "robe"]),
    "adult_m_strong": (P10, "Strong_Male_Shape_Keys", ["tunic"]),
    "adult_f_strong": (P10, "Strong_Female_Shape_Keys", ["dress"]),
    "child_m": (P10, "Boy_Shape_Keys", ["tunic"]),
    "child_f": (P10, "Girl_Shape_Keys", ["dress"]),
    "adult_m_fat": (P09, "StylizedFatMaleBodyBaseMesh3DModel", ["tunic", "robe"]),
    "adult_f_fat": (P09, "StylizedFatFemaleBodyBaseMesh3DModel", ["dress", "robe"]),
    "child_m_fat": (P09, "StylizedFatBoyBodyBaseMesh3DModel", ["tunic"]),
    "child_f_fat": (P09, "StylizedFatGirlBodyBaseMesh3DModel", ["dress"]),
}
# Variants the game asks for that reuse another body (elders stoop through the animations).
ALIASES = {
    "elder_m": {"use": "adult_m"}, "elder_f": {"use": "adult_f"},
    "elder_m_fat": {"use": "adult_m_fat"}, "elder_f_fat": {"use": "adult_f_fat"},
    "baby": {"use": "child_m_fat", "scale": 0.62, "head_scale": 1.3},
}
LOD_TRIS = [5200, 1600, 520]
# Heights in the game (metres, before the view's readability scale): the packs differ.
TARGET_HEIGHT = {"adult": 1.74, "adult_f": 1.66, "adult_f_strong": 1.68, "adult_f_fat": 1.64, "child": 1.16, "child_f": 1.12}
# Source bone -> our bone; fingers fold into the hand, facial rig into the head.
BONE_MAP = {
    "Hips": "Hips", "Spine": "Spine", "Spine1": "Chest", "Spine2": "Chest", "Neck": "Neck", "Head": "Head",
    "Shoulder_L": "LeftShoulder", "Arm_L": "LeftUpperArm", "ForeArm_L": "LeftLowerArm", "Hand_L": "LeftHand",
    "Shoulder_R": "RightShoulder", "Arm_R": "RightUpperArm", "ForeArm_R": "RightLowerArm", "Hand_R": "RightHand",
    "UpLeg_L": "LeftUpperLeg", "Leg_L": "LeftLowerLeg", "Foot_L": "LeftFoot", "Toe_L": "LeftToes",
    "UpLeg_R": "RightUpperLeg", "Leg_R": "RightLowerLeg", "Foot_R": "RightFoot", "Toe_R": "RightToes",
}
EXPRESSIONS = {
    "expr_smile": {"mouthSmileLeft": 1.0, "mouthSmileRight": 1.0, "cheekPuff": 0.15, "mouthDimpleLeft": 0.3, "mouthDimpleRight": 0.3},
    "expr_sad": {"mouthFrownLeft": 1.0, "mouthFrownRight": 1.0, "mouthLowerDownLeft": 0.2, "mouthLowerDownRight": 0.2},
    "expr_open": {"jawOpen": 0.55, "mouthFunnel": 0.2},
    "expr_angry": {"mouthPressLeft": 0.8, "mouthPressRight": 0.8, "mouthFrownLeft": 0.5, "mouthFrownRight": 0.5, "mouthStretchLeft": 0.3, "mouthStretchRight": 0.3},
}
# Head bone scale: stylized bodies get slightly larger heads so faces read from the strategy camera.
HEAD_READ = {"adult": 1.12, "child": 1.08}


def map_bone(name, parents):
    n = name
    for _ in range(8):
        base = n
        for pre in ("IK_", "FK_", "DEF-", "ORG-", "MCH-"):
            base = base.replace(pre, "")
        if base in BONE_MAP:
            return BONE_MAP[base]
        if base.startswith("Hand") and base.endswith("_L"):
            return "LeftHand"
        if base.startswith("Hand") and base.endswith("_R"):
            return "RightHand"
        n = parents.get(n)
        if n is None:
            return None
    return None


def find_body(blend):
    bpy.ops.wm.open_mainfile(filepath=blend)
    best = None
    for o in bpy.data.objects:
        if o.type != "MESH" or not any(m.type == "ARMATURE" for m in o.modifiers):
            continue
        score = len(o.data.vertices) + (100000 if o.data.shape_keys else 0)
        if best is None or score > best[0]:
            best = (score, o)
    if best is None:
        raise RuntimeError("no rigged body in %s" % blend)
    obj = best[1]
    arm = next((m.object for m in obj.modifiers if m.type == "ARMATURE" and m.object), obj.parent)
    return obj, arm


def islands(bm):
    bm.verts.ensure_lookup_table()
    seen = set()
    out = []
    for v in bm.verts:
        if v.index in seen:
            continue
        stack = [v]
        comp = []
        seen.add(v.index)
        while stack:
            x = stack.pop()
            comp.append(x.index)
            for e in x.link_edges:
                y = e.other_vert(x)
                if y.index not in seen:
                    seen.add(y.index)
                    stack.append(y)
        out.append(comp)
    out.sort(key=len, reverse=True)
    return out


def joints(arm):
    mw = arm.matrix_world
    j = {}
    for b in arm.data.bones:
        j[b.name] = (mw @ b.head_local, mw @ b.tail_local)
    return j


def process(variant, blend, outfits, out_dir, scratch_name="Scratch"):
    obj, arm = find_body(blend)
    J = joints(arm)
    parents = {b.name: (b.parent.name if b.parent else None) for b in arm.data.bones}
    mw = obj.matrix_world
    me = obj.data
    sk = me.shape_keys
    # --- high-res copy in world space: body + eyes, weights remapped ---------------------
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.transform(mw)
    isl = islands(bm)
    head_z = J["Head"][0].z
    body = set(isl[0])
    eyes = []
    for comp in isl[1:]:
        if not (80 <= len(comp) <= 800):
            continue
        c = sum((bm.verts[i].co for i in comp), Vector()) / len(comp)
        r = max((bm.verts[i].co - c).length for i in comp)
        if c.z > head_z + 0.02 and 0.008 < abs(c.x) < 0.09 and r < 0.035:
            eyes.append((comp, c, r))
    eyes = sorted(eyes, key=lambda e: -len(e[0]))[:2]
    keep = body | {i for e in eyes for i in e[0]}
    bm.verts.ensure_lookup_table()
    kept = sorted(keep)
    remap = {old: new for new, old in enumerate(kept)}
    co = [bm.verts[i].co.copy() for i in kept]
    faces = []
    for f in bm.faces:
        vs = [v.index for v in f.verts]
        if all(i in remap for i in vs):
            faces.append([remap[i] for i in vs])
    eye_of = {}
    for k, (comp, c, r) in enumerate(eyes):
        for i in comp:
            eye_of[remap[i]] = (c, r)
    # Expression keys (world space, high res).
    keyco = {}
    if sk:
        basis = sk.key_blocks[0]
        for ename, mix in EXPRESSIONS.items():
            if not all(n in sk.key_blocks for n in mix):
                continue
            pos = []
            for i in kept:
                d = Vector()
                for n, w in mix.items():
                    d += (sk.key_blocks[n].data[i].co - basis.data[i].co) * w
                pos.append(co[len(pos)] + (mw.to_3x3() @ d))
            keyco[ename] = pos
    # Weights onto our bones.
    groups = {g.index: map_bone(g.name, parents) for g in obj.vertex_groups}
    weights = []
    for i in kept:
        acc = {}
        for g in me.vertices[i].groups:
            b = groups.get(g.group)
            if b and g.weight > 0.0:
                acc[b] = acc.get(b, 0.0) + g.weight
        if not acc:
            acc = {"Head": 1.0} if co[len(weights)].z > J["Neck"][0].z else {"Hips": 1.0}
        top = sorted(acc.items(), key=lambda kv: -kv[1])[:4]
        tot = sum(w for _, w in top)
        weights.append({b: w / tot for b, w in top})
    bm.free()
    # --- our skeleton on their joints ------------------------------------------------------------
    pts = {}
    jl = lambda n: J[n][0]
    hc, head_r, eye_mid, eye_dx = _head_fit(co, weights, eyes, J)
    pts["Root"] = (Vector((0, 0, 0)), Vector((0, 0, 0.12)), Vector((0, -1, 0)))
    pts["Hips"] = (jl("Hips"), jl("Spine"), Vector((0, -1, 0)))
    pts["Spine"] = (jl("Spine"), jl("Spine1"), Vector((0, -1, 0)))
    pts["Chest"] = (jl("Spine1"), jl("Neck"), Vector((0, -1, 0)))
    pts["Neck"] = (jl("Neck"), jl("Head"), Vector((0, -1, 0)))
    pts["Head"] = (jl("Head"), jl("Head") + Vector((0, 0, 0.27)), Vector((0, -1, 0)))
    pts["HeadAcc"] = (hc, hc + Vector((0, 0, 0.1)), Vector((0, -1, 0)))
    for s, pre in (("L", "Left"), ("R", "Right")):
        pts[pre + "Shoulder"] = (jl("Shoulder_" + s), jl("Arm_" + s), Vector((0, -1, 0)))
        pts[pre + "UpperArm"] = (jl("Arm_" + s), jl("ForeArm_" + s), Vector((0, -1, 0)))
        pts[pre + "LowerArm"] = (jl("ForeArm_" + s), jl("Hand_" + s), Vector((0, -1, 0)))
        hd = jl("Hand_" + s)
        d = (hd - jl("ForeArm_" + s)).normalized()
        pts[pre + "Hand"] = (hd, hd + d * 0.1, Vector((0, -1, 0)))
        pc = hd + d * 0.06
        pts[pre + "Prop"] = (pc, pc + d * 0.06, Vector((0, -1, 0)))
        pts[pre + "UpperLeg"] = (jl("UpLeg_" + s), jl("Leg_" + s), Vector((0, -1, 0)))
        pts[pre + "LowerLeg"] = (jl("Leg_" + s), jl("Foot_" + s), Vector((0, -1, 0)))
        toe = jl("Toe_" + s)
        pts[pre + "Foot"] = (jl("Foot_" + s), toe, Vector((0, 0, 1)))
        tt = J["Toe_" + s][1]
        pts[pre + "Toes"] = (toe, toe + (tt - toe).normalized() * max((tt - toe).length, 0.04), Vector((0, 0, 1)))
    # --- proportions for the clothing builders -------------------------------------------------
    P = _measure(co, weights, J)
    # --- clothing geometry -----------------------------------------------------------------------
    body = G.Body(co, faces, weights)
    scratch = L.new_collection(scratch_name)
    col = L.new_collection("Out_" + variant)
    rig = L.make_armature("Rig_" + variant, P, col, points=pts)
    segs = {k: (v[0], v[1]) for k, v in pts.items()}
    objs = [rig]
    report = {}
    fc = _face_coords(eye_mid, eye_dx)
    female = "_f" in variant
    for outfit in outfits:
        garments = [g for g, z in G.outfit_garments(body, P, J, outfit)]
        if female:
            garments.append(G.shawl_garment(body, P, J))
        shells = [(g, G.build(body, g)) for g in garments]
        covered = [any(g.opaque and g.covers(body, i) for g in garments) for i in range(len(co))]
        bfaces = [f for f in faces if not all(covered[i] for i in f) or any(i in eye_of for i in f)]
        shares = _shares(shells)
        for lod, target in enumerate(LOD_TRIS):
            body_target = target * shares["body"]
            gco, gfaces, gw, gkeys, geye = _decimate(co, bfaces, weights, keyco if lod == 0 else {}, eye_of, body_target, lod)
            geo = L.Geo()
            geo.v = gco
            geo.f = [tuple(f) for f in gfaces]
            kd = _kd(gco)

            def zone(cen, nrm, P=P, outfit=outfit, kd=kd, gw=gw, geye=geye):
                idx = kd.find(cen)[1]
                if geye[idx]:
                    e = min(eyes, key=lambda e: (e[1] - cen).length)
                    dirv = (cen - e[1]).normalized()
                    if dirv.y < -0.84:
                        return PUPIL
                    if dirv.y < -0.5:
                        return IRIS
                    return EYE_WHITE
                # Exposed body: skin; legs under a dress wear stockings.
                if outfit == "dress" and cen.z < P["belt"] and gw[idx].get("Head", 0.0) < 0.5 and \
                        sum(gw[idx].get(b, 0.0) for b in ("LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "Hips")) > 0.4:
                    return BOTTOM
                return SKIN

            def uv(cen, v, fc=fc, P=P, kd=kd, gw=gw, geye=geye):
                idx = kd.find(cen)[1]
                if geye[idx] or cen.y > fc["front_y"] or gw[idx].get("Head", 0.0) < 0.5:
                    return None
                return (0.5 + (v.x - fc["cx"]) / fc["span"], 0.5 + (v.z - fc["cz"]) / fc["span"])

            parts = _split_eyes(geo, gw, gkeys, geye, zone, uv)
            for g, (sv, sf, sw) in shells:
                if not sf:
                    continue
                if lod == 2 and g.name in ("vest", "bodice"):
                    # Far away the jerkin and bodice are painted on the shirt instead.
                    continue
                dco, dfaces, dw, _k, _e = _decimate(sv, sf, sw, {}, {}, target * shares[g.name], 0)
                gg = L.Geo()
                gg.v = dco
                gg.f = [tuple(f) for f in dfaces]
                parts.append(L.Part(g.name, gg, _garment_zone(g, dco, dw), None, subdiv=0, recalc=False, vertex_weights=dw))
            q = min(lod, 2)
            parts.append(_center(B.skirt_part(P, outfit, (16, 12, 10)[q], q), P))
            parts += [_center(p, P) for p in B.belt_parts(P, outfit, (10, 10, 8)[q], q)]
            parts += [_center(p, P) for p in B.apron_parts(P, outfit, q)]
            name = "%s_%s_lod%d" % (variant, outfit, lod)
            ob = L.build_mesh_object(name, parts, segs, col, scratch, lod=0, armature=rig)
            objs.append(ob)
            report[name] = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    L.export_glb(os.path.join(out_dir, "villager_%s.glb" % variant), objs)
    height = max(p.z for p in co)
    target = TARGET_HEIGHT.get(variant, TARGET_HEIGHT["child" if variant.startswith("child") else "adult"])
    info = {
        "hip": round(pts["Hips"][0].z, 4), "height": round(height, 4), "scale": round(target / height, 4),
        "head_scale": HEAD_READ["child" if variant.startswith("child") else "adult"], "hand_scale": 1.0,
        "acc_scale": [round(head_r.x / B.HEAD_R.x, 4), round(head_r.y / B.HEAD_R.y, 4), round(head_r.z / B.HEAD_R.z, 4)],
        "outfits": outfits, "expressions": sorted(keyco.keys()), "eyes": len(eyes),
    }
    return info, report


def _kd(points):
    kd = KDTree(len(points))
    for i, p in enumerate(points):
        kd.insert(p, i)
    kd.balance()
    return kd


def _shares(shells):
    """Triangle budget per LOD split between the body and the garments (by their size)."""
    sizes = {"body": 3.0}
    for g, (sv, sf, sw) in shells:
        sizes[g.name] = {"shirt": 1.2, "vest": 0.5, "bodice": 0.4, "trousers": 0.8, "boots": 0.45, "shawl": 0.45}.get(g.name, 0.5) \
            if sf else 0.0
    tot = sum(sizes.values())
    return {k: v / tot for k, v in sizes.items()}


def _garment_zone(g, verts, weights):
    """Sleeves past the elbow are FOREARM (rolled sleeves show skin), the rest the garment's zone."""
    if g.name != "shirt":
        return g.zone
    kd = _kd(verts)

    def zone(cen, nrm):
        w = weights[kd.find(cen)[1]]
        lo = w.get("LeftLowerArm", 0.0) + w.get("RightLowerArm", 0.0)
        up = w.get("LeftUpperArm", 0.0) + w.get("RightUpperArm", 0.0)
        return FOREARM if lo > up and lo > 0.3 else g.zone
    return zone


def _split_eyes(geo, gw, gkeys, geye, zone, uv):
    """Body and eyeballs as separate parts, so body faces never pick eye zones."""
    out = []
    for want in (False, True):
        fl = [f for f in geo.f if all(geye[i] == want for i in f)]
        if not fl:
            continue
        used = sorted({i for f in fl for i in f})
        rm = {o: k for k, o in enumerate(used)}
        g = L.Geo()
        g.v = [geo.v[i] for i in used]
        g.f = [tuple(rm[i] for i in f) for f in fl]
        keys = {k: [kp[i] for i in used] for k, kp in gkeys.items()} if gkeys else None
        out.append(L.Part("eyes" if want else "body", g, zone, None, subdiv=0, uv=None if want else uv, recalc=False,
                          vertex_weights=[gw[i] for i in used], shape_keys=keys))
    return out


def _center(part, P):
    """Clothing builders work around y = 0; the scanned body's centre line is at P['cy']."""
    part.geo.transform(__import__("mathutils").Matrix.Translation((0, P["cy"], 0)))
    if part.vertex_weights is None and callable(part.weights):
        fn = part.weights
        cy = P["cy"]
        part.weights = lambda p, fn=fn, cy=cy: fn(Vector((p.x, p.y - cy, p.z)))
    return part


def _nearest_eye(p, eyes):
    for comp, c, r in eyes:
        if (p - c).length < r * 1.25:
            return (c, r)
    return None


def _head_fit(co, weights, eyes, J):
    """Head centre and radii (skin of the head only), eye midpoint and spacing."""
    pts = [p for p, w in zip(co, weights) if w.get("Head", 0.0) > 0.7]
    if not pts:
        pts = [p for p in co if p.z > J["Head"][0].z]
    xs = [p.x for p in pts]
    ys = [p.y for p in pts]
    zs = [p.z for p in pts]
    c = Vector(((min(xs) + max(xs)) * 0.5, (min(ys) + max(ys)) * 0.5, (min(zs) + max(zs)) * 0.5))
    r = Vector(((max(xs) - min(xs)) * 0.5, (max(ys) - min(ys)) * 0.5, (max(zs) - min(zs)) * 0.5))
    if len(eyes) == 2:
        mid = (eyes[0][1] + eyes[1][1]) * 0.5
        dx = abs(eyes[0][1].x - eyes[1][1].x) * 0.5
    else:
        mid = c + Vector((0, -r.y, 0))
        dx = r.x * 0.38
    return c, r, mid, dx


def _face_coords(eye_mid, eye_dx):
    # Face atlas metrics (villager_faces.py): eyes at x +-0.047, z -0.012 of a 0.30 m cell.
    span = F.SPAN * eye_dx / 0.047
    return {"span": span, "cx": eye_mid.x, "cz": eye_mid.z + 0.012 * span / F.SPAN, "front_y": eye_mid.y + 0.05}


def _measure(co, weights, J):
    def section(z, half=0.025):
        pts = [p for p, w in zip(co, weights) if abs(p.z - z) < half and
               sum(w.get(b, 0) for b in ("Hips", "Spine", "Chest", "LeftUpperLeg", "RightUpperLeg")) > 0.6]
        if not pts:
            return 0.15, 0.1, 0.0
        xs = [p.x for p in pts]
        ys = [p.y for p in pts]
        return (max(xs) - min(xs)) * 0.5, (max(ys) - min(ys)) * 0.5, (max(ys) + min(ys)) * 0.5
    hip = J["Hips"][0].z
    spine = J["Spine"][0].z
    chest = J["Spine1"][0].z
    best = None
    for k in range(12):
        z = hip + (chest - hip) * k / 11
        w, d, cy = section(z, 0.015)
        if best is None or w < best[1]:
            best = (z, w, d, cy)
    belt, w_waist, d_waist, cy = best
    w_hip, d_hip, _ = section(hip - 0.03)
    w_belly, d_belly, _ = section((belt + chest) * 0.5)
    w_chest, d_chest, _ = section(chest + 0.03)
    w_upper, d_upper, _ = section((chest + J["Neck"][0].z) * 0.5)
    knee = J["Leg_L"][0].z
    ankle = J["Foot_L"][0].z
    height = max(p.z for p in co)
    k = height / 1.75
    P = dict(B.ADULT_M)
    P.update(hip=hip, spine=spine, chest=chest, neck=J["Neck"][0].z, head=J["Head"][0].z, belt=belt,
             shoulder=J["Arm_L"][0].z, sh_x=J["Arm_L"][0].x, leg_x=J["UpLeg_L"][0].x, knee=knee, ankle=ankle,
             w_waist=w_waist, d_waist=d_waist, w_hip=max(w_hip, w_waist), d_hip=max(d_hip, d_waist),
             w_belly=w_belly, d_belly=d_belly, belly_fwd=0.0, w_chest=w_chest, d_chest=d_chest, chest_fwd=0.0,
             w_upper=w_upper, d_upper=d_upper, cy=cy,
             shin=ankle + (knee - ankle) * 0.55, tunic_hem=hip - (hip - knee) * 0.42, skirt_hem=ankle + 0.07 * k,
             hem_r=max(w_hip * 1.55, 0.2 * k), robe_hem=ankle + 0.02, foot=0.17 * k)
    return P


def _vertex_zone(p, w, P, is_eye):
    if is_eye:
        return EYE_WHITE
    return _face_zone(p, Vector((0, 0, 0)), P, "tunic", weights=w)


def _face_zone(c, n, P, outfit, weights=None):
    """Clothing zones on the scanned body (front is -y around the centre line P['cy'])."""
    w = weights or {}
    g = lambda *names: sum(w.get(x, 0.0) for x in names)
    z = c.z
    y = c.y - P["cy"]
    front = y < -0.01
    side = abs(c.x)
    if g("Head", "HeadAcc") > 0.5 or (z > P["neck"] - 0.005 and g("Neck", "Head") > 0.3):
        return SKIN
    if g("LeftHand", "RightHand") > 0.5:
        return SKIN
    if g("LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm") > 0.5:
        return FOREARM if g("LeftLowerArm", "RightLowerArm") > g("LeftUpperArm", "RightUpperArm") else TOP
    if g("LeftFoot", "RightFoot", "LeftToes", "RightToes") > 0.5 or z < P["ankle"] + 0.03:
        return SOLE if n.z < -0.6 else SHOES
    if g("LeftLowerLeg", "RightLowerLeg", "LeftUpperLeg", "RightUpperLeg") > 0.5:
        return SHIN if z < P["shin"] else BOTTOM
    if z < P["hip"] - 0.04:
        return BOTTOM
    # Large, horizontal zone boundaries only: decimated bodies make fine patterns ragged.
    if outfit == "dress":
        if abs(z - P["belt"]) < 0.016:
            return BELT
        if z < P["belt"]:
            return BOTTOM
        return ACCENT if z < P["chest"] + 0.02 else TOP
    if outfit == "robe":
        if abs(z - P["belt"]) < 0.018:
            return BELT
        return TOP
    if abs(z - P["belt"]) < 0.022:
        return BELT
    # Tunic: a sleeveless jerkin (accent) over the shirt (top, the sleeves).
    return ACCENT if z > P["belt"] else TOP


def _smooth_feet(co, faces, weights, keyco, rounds=8):
    """Bare sculpted toes become soft boots: Laplacian smoothing on the feet."""
    foot = [sum(w.get(b, 0.0) for b in ("LeftFoot", "RightFoot", "LeftToes", "RightToes")) for w in weights]
    nb = [set() for _ in co]
    for f in faces:
        for k in range(len(f)):
            a, b = f[k], f[(k + 1) % len(f)]
            nb[a].add(b)
            nb[b].add(a)
    idx = [i for i in range(len(co)) if foot[i] > 0.35 and nb[i]]
    for _ in range(rounds):
        new = {}
        for i in idx:
            avg = sum((co[j] for j in nb[i]), Vector()) / len(nb[i])
            new[i] = co[i].lerp(avg, 0.6 * min(1.0, foot[i]))
        for i, p in new.items():
            d = p - co[i]
            co[i] = p
            for kpos in keyco.values():
                kpos[i] = kpos[i] + d


def _vertex_normals(co, faces):
    n = [Vector() for _ in co]
    for f in faces:
        a, b, c = co[f[0]], co[f[1]], co[f[2]]
        fn = (b - a).cross(c - a)
        for i in f:
            n[i] += fn
    return [v.normalized() if v.length > 1e-12 else Vector((0, 0, 1)) for v in n]


def _decimate(co, faces, weights, keyco, eye_of, target, lod):
    """Collapse-decimates the body (eyes less, dropped at LOD2); carries weights and
    expression keys by barycentric mapping onto the high-res surface."""
    body_faces = [f for f in faces if not any(i in eye_of for i in f)]
    eye_faces = [f for f in faces if all(i in eye_of for i in f)]
    out_co, out_f, out_w, out_k, out_eye = [], [], [], {k: [] for k in keyco}, []
    for kind, fl in (("body", body_faces), ("eyes", eye_faces)):
        if not fl or (kind == "eyes" and lod >= 2):
            continue
        used = sorted({i for f in fl for i in f})
        rm = {o: k for k, o in enumerate(used)}
        me = bpy.data.meshes.new("dec")
        me.from_pydata([co[i] for i in used], [], [[rm[i] for i in f] for f in fl])
        ob = bpy.data.objects.new("dec", me)
        bpy.context.scene.collection.objects.link(ob)
        tris = sum(len(f) - 2 for f in fl)
        goal = target if kind == "body" else (target * 0.06)
        ratio = min(1.0, goal / max(tris, 1))
        if ratio < 1.0:
            m = ob.modifiers.new("dec", "DECIMATE")
            m.ratio = ratio
            m.use_collapse_triangulate = True
        dg = bpy.context.evaluated_depsgraph_get()
        me2 = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
        # Map back onto the high-res surface.
        src_tris = []
        for f in fl:
            for t in range(1, len(f) - 1):
                src_tris.append((f[0], f[t], f[t + 1]))
        bvh = BVHTree.FromPolygons([co[i] for i in range(len(co))], src_tris)
        off = len(out_co)
        for v in me2.vertices:
            p = v.co.copy()
            out_co.append(p)
            out_eye.append(kind == "eyes")
            hit = bvh.find_nearest(p)
            tri = src_tris[hit[2]] if hit[2] is not None else src_tris[0]
            a, b, c = (co[i] for i in tri)
            # Weights: barycentric blend of the triangle corners.
            bw = _bary(hit[0] if hit[0] is not None else p, a, b, c)
            acc = {}
            for wgt, i in zip(bw, tri):
                for bn, x in weights[i].items():
                    acc[bn] = acc.get(bn, 0.0) + x * wgt
            top = sorted(acc.items(), key=lambda kv: -kv[1])[:4]
            tot = sum(x for _, x in top) or 1.0
            out_w.append({bn: x / tot for bn, x in top if x > 0.0})
            for k, kp in keyco.items():
                out_k[k].append(barycentric_transform(p, a, b, c, kp[tri[0]], kp[tri[1]], kp[tri[2]]))
        for poly in me2.polygons:
            out_f.append([off + i for i in poly.vertices])
        bpy.data.objects.remove(ob)
        bpy.data.meshes.remove(me)
        bpy.data.meshes.remove(me2)
    return out_co, out_f, out_w, out_k, out_eye


def _bary(p, a, b, c):
    v0, v1, v2 = b - a, c - a, p - a
    d00, d01, d11 = v0.dot(v0), v0.dot(v1), v1.dot(v1)
    d20, d21 = v2.dot(v0), v2.dot(v1)
    den = d00 * d11 - d01 * d01
    if abs(den) < 1e-14:
        return (1.0, 0.0, 0.0)
    v = (d11 * d20 - d01 * d21) / den
    w = (d00 * d21 - d01 * d20) / den
    u = 1.0 - v - w
    s = [max(0.0, u), max(0.0, v), max(0.0, w)]
    t = sum(s) or 1.0
    return tuple(x / t for x in s)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = {}
    k = 0
    while k < len(argv):
        if argv[k].startswith("--") and k + 1 < len(argv):
            args[argv[k][2:]] = argv[k + 1]
            k += 2
        else:
            k += 1
    src = args.get("src", os.environ.get("GENESIS_CHAR_SRC", DEFAULT_SRC))
    out = os.path.abspath(args.get("out", os.path.join(HERE, "..", "..", "assets", "licensed", "characters")))
    only = [s for s in args.get("only", "").split(",") if s]
    os.makedirs(out, exist_ok=True)
    rig_path = os.path.join(out, "villager_rig.json")
    rig = {"ref": "adult_m", "source": "licensed", "variants": {}, "aliases": ALIASES}
    if only and os.path.exists(rig_path):
        rig = json.load(open(rig_path, encoding="utf-8"))
    report = {}
    t0 = time.time()
    for variant, (pack, folder, outfits) in BODIES.items():
        if only and variant not in only:
            continue
        d = os.path.join(src, pack, folder)
        blends = sorted(f for f in os.listdir(d) if f.endswith(".blend")) if os.path.isdir(d) else []
        if not blends:
            print("skip %s: no .blend in %s" % (variant, d))
            continue
        info, rep = process(variant, os.path.join(d, blends[0]), outfits, out)
        rig["variants"][variant] = info
        report.update(rep)
        print("  %s %s" % (variant, rep))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    F.save_png(os.path.join(out, "villager_faces.png"), overlay=True)
    with open(rig_path, "w", encoding="utf-8") as fh:
        json.dump(rig, fh, indent=1, sort_keys=True)
    with open(os.path.join(out, "build_report.json"), "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=1, sort_keys=True)
    print("licensed villagers built in %.1fs -> %s" % (time.time() - t0, out))


main()
