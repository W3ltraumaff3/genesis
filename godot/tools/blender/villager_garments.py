"""Clothing geometry fitted to a scanned body (build_licensed_villagers.py).

A garment is a shell made from the body faces of a region: smoothed so the
anatomy turns into cloth, pushed out to a minimum distance from the skin,
cut with planes for clean straight hems (bisect, not jagged face borders),
holes cut the same way (neck openings, vest fronts), given a thick rolled
rim at every hem, skinned by blending the weights of the body triangle
under each vertex. Body faces fully under an opaque garment are removed.
"""

import math

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


class Body:
    """High-res body: positions, faces, per-vertex weights, normals and a BVH."""

    def __init__(self, co, faces, weights):
        self.co = co
        self.faces = faces
        self.weights = weights
        self.tris = []
        for f in faces:
            for t in range(1, len(f) - 1):
                self.tris.append((f[0], f[t], f[t + 1]))
        self.bvh = BVHTree.FromPolygons(co, self.tris)
        n = [Vector() for _ in co]
        for a, b, c in self.tris:
            fn = (co[b] - co[a]).cross(co[c] - co[a])
            for i in (a, b, c):
                n[i] += fn
        self.normals = [v.normalized() if v.length > 1e-12 else Vector((0, 0, 1)) for v in n]

    def g(self, i, *bones):
        w = self.weights[i]
        return sum(w.get(b, 0.0) for b in bones)

    def weights_at(self, p):
        loc, nrm, ti, d = self.bvh.find_nearest(p)
        if ti is None:
            return {"Hips": 1.0}
        a, b, c = self.tris[ti]
        bw = _bary(loc, self.co[a], self.co[b], self.co[c])
        acc = {}
        for k, i in zip(bw, (a, b, c)):
            for bn, x in self.weights[i].items():
                acc[bn] = acc.get(bn, 0.0) + x * k
        top = sorted(acc.items(), key=lambda kv: -kv[1])[:4]
        tot = sum(x for _, x in top) or 1.0
        return {bn: x / tot for bn, x in top if x > 0.0}


def _bary(p, a, b, c):
    v0, v1, v2 = b - a, c - a, p - a
    d00, d01, d11 = v0.dot(v0), v0.dot(v1), v1.dot(v1)
    d20, d21 = v2.dot(v0), v2.dot(v1)
    den = d00 * d11 - d01 * d01
    if abs(den) < 1e-14:
        return (1.0, 0.0, 0.0)
    v = (d11 * d20 - d01 * d21) / den
    w = (d00 * d21 - d01 * d20) / den
    s = [max(0.0, 1.0 - v - w), max(0.0, v), max(0.0, w)]
    t = sum(s) or 1.0
    return tuple(x / t for x in s)


class Garment:
    """region(i) -> bool on body vertex indices; planes: [(point, normal)] (the
    normal side is cut away); holes: [(planes, predicate(centre))] cut out."""

    def __init__(self, name, zone, region, offset, planes=(), holes=(), smooth=6, rim=0.006, opaque=True,
                 extra=None, flatten=None, builder=None):
        self.builder = builder      # fn(body) -> (verts, faces, weights) for non-shell garments
        self.name = name
        self.zone = zone
        self.region = region
        self.offset = offset
        self.planes = list(planes)
        self.holes = list(holes)
        self.smooth = smooth
        self.rim = rim
        self.opaque = opaque
        self.extra = extra          # fn(p) -> extra outward offset (volume, folds)
        self.flatten = flatten      # fn(p) -> p (soles)

    def covers(self, body, i, margin=0.025):
        if not self.region(i):
            return False
        p = body.co[i]
        for c, n in self.planes:
            if (p - c).dot(n) > -margin:
                return False
        for planes, pred in self.holes:
            if pred(p):
                return False
        return True


def build(body, gar):
    """Returns (verts, faces, weights) of the garment shell."""
    if gar.builder is not None:
        return gar.builder(body)
    sel = [f for f in body.faces if all(gar.region(i) for i in f)]
    if not sel:
        return [], [], []
    used = sorted({i for f in sel for i in f})
    rm = {o: k for k, o in enumerate(used)}
    bm = bmesh.new()
    vs = [bm.verts.new(body.co[i]) for i in used]
    for f in sel:
        try:
            bm.faces.new([vs[rm[i]] for i in f])
        except ValueError:
            pass
    bm.verts.ensure_lookup_table()
    # Cloth, not anatomy: Laplacian smoothing (borders stay put; they get cut anyway).
    for _ in range(gar.smooth):
        new = {}
        for v in bm.verts:
            if v.is_boundary or not v.link_edges:
                continue
            avg = sum((e.other_vert(v).co for e in v.link_edges), Vector()) / len(v.link_edges)
            new[v] = v.co.lerp(avg, 0.55)
        for v, p in new.items():
            v.co = p
    # Stand off the skin.
    for v in bm.verts:
        loc, nrm, ti, d = body.bvh.find_nearest(v.co)
        if loc is None:
            continue
        n = nrm
        if ti is not None:
            a, b, c = body.tris[ti]
            n = (body.normals[a] + body.normals[b] + body.normals[c]).normalized()
        off = gar.offset + (gar.extra(v.co) if gar.extra else 0.0)
        h = (v.co - loc).dot(n)
        if h < off:
            v.co = v.co + n * (off - h)
        if gar.flatten:
            v.co = gar.flatten(v.co)
    # Clean hems.
    for c, n in gar.planes:
        geom = list(bm.verts) + list(bm.edges) + list(bm.faces)
        bmesh.ops.bisect_plane(bm, geom=geom, plane_co=c, plane_no=n, clear_outer=True)
    for planes, pred in gar.holes:
        for c, n in planes:
            geom = list(bm.verts) + list(bm.edges) + list(bm.faces)
            bmesh.ops.bisect_plane(bm, geom=geom, plane_co=c, plane_no=n)
        dead = [f for f in bm.faces if pred(f.calc_center_median())]
        bmesh.ops.delete(bm, geom=dead, context="FACES")
    # Drop slivers and loose bits left by the cuts.
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    # Thick rolled rim at every hem.
    if gar.rim > 0.0:
        bm.normal_update()
        edges = [e for e in bm.edges if e.is_boundary]
        if edges:
            res = bmesh.ops.extrude_edge_only(bm, edges=edges)
            new_verts = [x for x in res["geom"] if isinstance(x, bmesh.types.BMVert)]
            for v in new_verts:
                loc, nrm, ti, d = body.bvh.find_nearest(v.co)
                if loc is not None:
                    v.co = v.co + (loc - v.co).normalized() * min(gar.rim, (loc - v.co).length * 0.8)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.verts.index_update()
    verts = [v.co.copy() for v in bm.verts]
    faces = [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    weights = [body.weights_at(p) for p in verts]
    return verts, faces, weights


def plane(point, normal):
    return (Vector(point), Vector(normal).normalized())


def outfit_garments(body, P, J, outfit):
    """Garments for an outfit: list of (Garment, zone). Zones from villager_lib."""
    import villager_lib as Lb
    cy = P["cy"]
    neck_z = J["Neck"][0].z
    head_ok = lambda i: body.g(i, "Head", "HeadAcc", "Neck") < 0.4 and body.co[i].z < neck_z + 0.02
    hands = lambda i: body.g(i, "LeftHand", "RightHand") > 0.3
    feet = lambda i: body.g(i, "LeftFoot", "RightFoot", "LeftToes", "RightToes") > 0.2
    legs = lambda i: body.g(i, "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg") > 0.5
    torso = lambda i: body.g(i, "Hips", "Spine", "Chest", "LeftShoulder", "RightShoulder", "Neck") > 0.25 or \
        body.g(i, "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm") > 0.25
    out = []
    wrists = []
    for s in ("L", "R"):
        hd = J["Hand_" + s][0]
        d = (hd - J["ForeArm_" + s][0]).normalized()
        wrists.append(plane(hd - d * 0.035, d))
    neck_cut = plane((0, cy, P["neck"] - 0.012), (0, 0, 1))
    # Shirt / blouse: torso and sleeves down to the wrist.
    shirt_bottom = P["hip"] - (0.1 if outfit != "dress" else 0.02)
    shirt_region = lambda i: head_ok(i) and not hands(i) and not feet(i) and torso(i) and body.co[i].z > shirt_bottom - 0.08
    holes = []
    if outfit == "dress":
        z0 = P["shoulder"] - 0.07
        holes.append(([plane((0.085, cy, 0), (1, 0, 0)), plane((-0.085, cy, 0), (-1, 0, 0)), plane((0, cy, z0), (0, 0, -1))],
                      lambda c, z0=z0: c.y < cy - 0.01 and abs(c.x) < 0.085 and c.z > z0))
    else:
        z0 = P["shoulder"] - 0.075
        k = 0.5
        holes.append(([plane((0.0, cy, z0), (1, 0, -k)), plane((0.0, cy, z0), (-1, 0, -k))],
                      lambda c, z0=z0, k=k: c.y < cy - 0.01 and c.z > z0 and abs(c.x) < (c.z - z0) * k + 0.002))
    out.append((Garment("shirt", Lb.TOP, shirt_region, 0.008, planes=[neck_cut, plane((0, cy, shirt_bottom), (0, 0, -1))] + wrists,
                        holes=holes, smooth=6, rim=0.005,
                        extra=lambda p: 0.006 * max(0.0, math.sin(p.z * 40.0 + p.x * 9.0)) * (1.0 if p.z < P["chest"] else 0.3)),
                Lb.TOP))
    arm_x = lambda s: J["Arm_" + s][0].x
    vest_planes = [plane((arm_x("L") - 0.012, cy, 0), (1, 0, 0)), plane((arm_x("R") + 0.012, cy, 0), (-1, 0, 0))]
    if outfit == "tunic":
        # Sleeveless jerkin over the shirt, open at the front.
        a = 0.04
        k = 0.06 / max(P["shoulder"] - P["belt"], 0.1)
        b0 = P["belt"]
        vest_region = lambda i: head_ok(i) and torso(i) and body.g(i, "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm") < 0.5 \
            and body.co[i].z > b0 - 0.2
        out.append((Garment("vest", Lb.ACCENT, vest_region, 0.017,
                            planes=[plane((0, cy, P["neck"] - 0.03), (0, 0, 1)), plane((0, cy, b0 - 0.13), (0, 0, -1))] + vest_planes,
                            holes=[([plane((a, cy, b0), (1, 0, -k)), plane((-a, cy, b0), (-1, 0, -k))],
                                    lambda c: c.y < cy - 0.01 and abs(c.x) < a + k * max(0.0, c.z - b0))],
                            smooth=8, rim=0.006, opaque=False), Lb.ACCENT))
    if outfit == "dress":
        bod_region = lambda i: head_ok(i) and torso(i) and body.g(i, "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm") < 0.5
        out.append((Garment("bodice", Lb.ACCENT, bod_region, 0.014,
                            planes=[plane((0, cy, P["chest"] + 0.035), (0, 0, 1)), plane((0, cy, P["belt"] - 0.05), (0, 0, -1))] + vest_planes,
                            smooth=8, rim=0.005, opaque=False), Lb.ACCENT))
    if outfit in ("tunic", "robe"):
        # Trousers from the waist to the boot tops.
        tr_region = lambda i: (legs(i) or body.g(i, "Hips") > 0.3) and not feet(i) and body.co[i].z < P["belt"] + 0.03
        out.append((Garment("trousers", Lb.BOTTOM, tr_region, 0.009,
                            planes=[plane((0, cy, P["belt"] - 0.01), (0, 0, 1)), plane((0, cy, P["shin"] - 0.02), (0, 0, -1))],
                            smooth=6, rim=0.004,
                            extra=lambda p: 0.005 * max(0.0, math.sin(p.z * 55.0)) * (1.0 if p.z < P["knee"] + 0.1 else 0.4)), Lb.BOTTOM))
    # Boots: modelled (lofted) over the sculpted feet, from the boot top to the toe.
    boot_top = P["shin"] if outfit != "dress" else P["ankle"] + 0.1
    boot_region = lambda i: (feet(i) or (legs(i) and body.co[i].z < boot_top + 0.02))
    out.append((Garment("boots", Lb.SHOES, boot_region, 0.0, planes=[plane((0, cy, boot_top), (0, 0, 1))],
                        builder=lambda b, J=J, top=boot_top: boots(b, J, top)), Lb.SHOES))
    return out


def shawl_garment(body, P, J):
    """Elders' shawl over shoulders and back (zone SHAWL, collapsible)."""
    import villager_lib as Lb
    cy = P["cy"]
    neck_z = J["Neck"][0].z
    region = lambda i: body.g(i, "Head", "HeadAcc") < 0.3 and body.co[i].z < neck_z + 0.03 and body.co[i].z > P["belt"] and \
        body.g(i, "Chest", "Spine", "LeftShoulder", "RightShoulder", "Neck", "LeftUpperArm", "RightUpperArm") > 0.4
    elbows = []
    for s in ("L", "R"):
        e = J["ForeArm_" + s][0]
        sh = J["Arm_" + s][0]
        d = (e - sh).normalized()
        elbows.append(plane(sh + (e - sh) * 0.55, d))
    # Lower at the back (a triangle down the spine), higher in front.
    tilt = plane((0, cy, P["chest"] - 0.02), (0, -0.55, -1))
    return Garment("shawl", Lb.SHAWL, region, 0.024, planes=[plane((0, cy, P["neck"] - 0.005), (0, 0, 1)), tilt] + elbows,
                   holes=[([plane((0.06, cy, 0), (1, 0, 0)), plane((-0.06, cy, 0), (-1, 0, 0))],
                           lambda c: c.y < cy - 0.02 and abs(c.x) < 0.06 and c.z > P["chest"] + 0.02)],
                   smooth=10, rim=0.008, opaque=False, extra=lambda p: 0.004 * max(0.0, math.sin(p.x * 60.0)))


def boots(body, J, top):
    """Two boots lofted around each foot and lower shin (cuffed top, flat sole)."""
    import villager_lib as Lb
    verts, faces = [], []
    for s in ("L", "R"):
        side = "Left" if s == "L" else "Right"
        fi = [i for i in range(len(body.co)) if body.g(i, side + "Foot", side + "Toes") > 0.3]
        if not fi:
            continue
        xs = [body.co[i].x for i in fi]
        ys = [body.co[i].y for i in fi]
        zs = [body.co[i].z for i in fi]
        fx = (min(xs) + max(xs)) * 0.5
        hw = (max(xs) - min(xs)) * 0.5 + 0.012
        heel, toe = max(ys) + 0.012, min(ys) - 0.014
        fh = max(zs) - min(zs)

        def leg_ring(z):
            pts = [body.co[i] for i in range(len(body.co)) if abs(body.co[i].z - z) < 0.012 and
                   body.g(i, side + "LowerLeg", side + "Foot") > 0.5]
            if not pts:
                return Vector((fx, (heel + toe) * 0.5, z)), 0.05
            c = sum(pts, Vector()) / len(pts)
            r = max(max(abs(p.x - c.x) for p in pts), max(abs(p.y - c.y) for p in pts))
            return Vector((c.x, c.y, z)), r
        ankle = J["Foot_" + s][0]
        c_top, r_top = leg_ring(top)
        c_mid, r_mid = leg_ring((top + ankle.z) * 0.5)
        rings = [
            (c_top + Vector((0, 0, 0.012)), r_top + 0.02, r_top + 0.02),
            (c_top, r_top + 0.022, r_top + 0.022),
            (c_top - Vector((0, 0, 0.02)), r_top + 0.012, r_top + 0.012),
            (c_mid, r_mid + 0.012, r_mid + 0.012),
            (Vector((fx, heel - 0.05, ankle.z)), hw * 1.02, max(fh * 0.55, 0.05)),
            (Vector((fx, (heel + toe) * 0.5 - 0.02, min(zs) + fh * 0.38)), hw * 1.05, fh * 0.42 + 0.01),
            (Vector((fx, toe + 0.05, min(zs) + fh * 0.3)), hw * 0.98, fh * 0.32 + 0.008),
            (Vector((fx, toe + 0.012, min(zs) + fh * 0.26)), hw * 0.62, fh * 0.22),
        ]
        frames = []
        for k in range(len(rings)):
            a = rings[max(0, k - 1)][0]
            b = rings[min(len(rings) - 1, k + 1)][0]
            t = (b - a).normalized()
            u = Vector((1, 0, 0))
            w = t.cross(u).normalized()
            frames.append((u, w))
        g = Lb.loft(rings, 10, cap0=False, cap1=True, frames=frames)
        off = len(verts)
        for v in g.v:
            verts.append(Vector((v.x, v.y, max(v.z, 0.004))))
        faces.extend([[off + i for i in f] for f in g.f])
    # Consistent outward normals.
    bm = bmesh.new()
    vs = [bm.verts.new(v) for v in verts]
    for f in faces:
        try:
            bm.faces.new([vs[i] for i in f])
        except ValueError:
            pass
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.verts.index_update()
    verts = [v.co.copy() for v in bm.verts]
    faces = [[v.index for v in f.verts] for f in bm.faces]
    bm.free()
    return verts, faces, [body.weights_at(p) for p in verts]
