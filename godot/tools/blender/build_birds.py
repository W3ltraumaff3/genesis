"""Builds the ambient bird kit (five species, two LODs each) for Godot.

Run headless from the repository root:

  blender -b --python godot/tools/blender/build_birds.py -- [out_dir]

out_dir defaults to godot/assets/models/birds. Produces birds.glb with the
static meshes <species>_lod0 and <species>_lod1 (no skeleton: the wings bend
in the vertex shader, godot/src/view/creatures/bird.gdshader). Everything is
generated from code; the output is deterministic.

Coordinates are Blender's: Z up, the bird faces +Y, its right wing is +X. The
glTF exporter turns that into Godot's Y up with the bird facing -Z. The origin
is the body centre; wing hinges sit at |x| = shoulder_x (shoulder) and
shoulder_x + wrist (wrist). Keep SHOULDER/WRIST/SPAN/STAND in sync with
godot/src/view/creatures/bird_species.gd (test_view_birds checks the mesh).

Vertex data: UV0 = (zone (+32 on the far mesh), 1 - ambient occlusion). Zones index the species
palette in the shader (see ZONES below); the glTF exporter flips V, so Godot
reads UV.y = occlusion.
"""

import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

import villager_lib as L  # noqa: E402

# --- zones (UV.x), keep in sync with bird.gdshader -------------------------------------
# The far mesh adds LOD_ZONE_OFFSET to every zone, so one material can tell
# the two meshes apart.
LOD_ZONE_OFFSET = 32
BACK, BELLY, CROWN, FACE, THROAT, BREAST, BEAK, EYE, COVERTS, FLIGHT, TAIL, LEGS, FLANK, NECK, SPECULUM, RUMP = range(16)

# --- species ------------------------------------------------------------------------------
# body: rings (y, z, half width, half height) from tail to beak tip.
# wing: stations (s from shoulder, y leading edge, y trailing edge, z) out to the
# hand; fingers (separated primaries) or a pointed tip finish it.
SPECIES = {
    "crow": {
        "body": [(-0.115, 0.010, 0.016, 0.012), (-0.080, 0.004, 0.038, 0.034), (-0.030, 0.000, 0.055, 0.050),
                 (0.020, 0.004, 0.060, 0.054), (0.065, 0.014, 0.054, 0.050), (0.100, 0.028, 0.040, 0.040),
                 (0.125, 0.038, 0.036, 0.038), (0.155, 0.040, 0.035, 0.034), (0.180, 0.034, 0.024, 0.024),
                 (0.205, 0.028, 0.013, 0.015), (0.235, 0.022, 0.006, 0.007), (0.252, 0.018, 0.0015, 0.002)],
        "body_lod1": [0, 2, 3, 5, 7, 9, 11],
        "neck_y": 0.09, "head_y": 0.11, "beak_y": 0.183, "breast_y": 0.03, "vent_y": -0.06, "collar": None,
        "eye": (0.158, 0.046, 0.0055),
        "shoulder": (0.040, 0.030), "wrist": 0.175,
        "wing": [(0.000, 0.080, -0.040, 0.030), (0.060, 0.092, -0.080, 0.031), (0.130, 0.098, -0.092, 0.032),
                 (0.175, 0.098, -0.090, 0.032), (0.230, 0.088, -0.080, 0.030), (0.275, 0.076, -0.066, 0.028),
                 (0.310, 0.066, -0.054, 0.027)],
        "wing_lod1": [0, 2, 3, 6],
        "fingers": {"n": 5, "root": 0.280, "tip": 0.412, "fall": 0.030, "y": (0.060, -0.045), "w": 0.032},
        "tail": {"y": -0.085, "z": 0.018, "w0": 0.030, "len": 0.180, "w1": 0.066, "shape": "round"},
        "legs": {"x": 0.018, "y": 0.004, "z": -0.035, "foot": -0.105, "toe": 0.034},
        "length": 0.47,
    },
    "swallow": {
        "body": [(-0.045, 0.004, 0.006, 0.005), (-0.030, 0.002, 0.014, 0.012), (-0.005, 0.000, 0.019, 0.017),
                 (0.020, 0.003, 0.019, 0.017), (0.038, 0.008, 0.015, 0.015), (0.050, 0.010, 0.014, 0.0145),
                 (0.064, 0.010, 0.012, 0.012), (0.073, 0.008, 0.006, 0.006), (0.080, 0.007, 0.0015, 0.0015)],
        "body_lod1": [0, 2, 3, 5, 7, 8],
        "neck_y": 0.032, "head_y": 0.040, "beak_y": 0.071, "breast_y": 0.015, "vent_y": -0.025, "collar": None,
        "eye": (0.060, 0.014, 0.0028),
        "shoulder": (0.013, 0.008), "wrist": 0.050,
        "wing": [(0.000, 0.030, 0.000, 0.008), (0.030, 0.034, -0.010, 0.008), (0.050, 0.034, -0.012, 0.008),
                 (0.080, 0.022, -0.020, 0.007), (0.110, 0.004, -0.030, 0.006), (0.135, -0.018, -0.040, 0.005),
                 (0.153, -0.042, -0.048, 0.004)],
        "wing_lod1": [0, 2, 4, 6],
        "fingers": None,
        "tail": {"y": -0.035, "z": 0.004, "w0": 0.009, "len": 0.036, "w1": 0.030, "shape": "fork", "streamer": 0.100},
        "legs": None,
        "length": 0.18,
    },
    "buzzard": {
        "body": [(-0.130, 0.012, 0.020, 0.015), (-0.090, 0.005, 0.050, 0.044), (-0.035, 0.000, 0.070, 0.062),
                 (0.025, 0.005, 0.075, 0.066), (0.075, 0.016, 0.066, 0.060), (0.115, 0.032, 0.050, 0.048),
                 (0.145, 0.042, 0.046, 0.045), (0.175, 0.042, 0.041, 0.040), (0.198, 0.034, 0.024, 0.024),
                 (0.214, 0.026, 0.012, 0.016), (0.224, 0.014, 0.004, 0.006)],
        "body_lod1": [0, 2, 3, 5, 7, 8, 10],
        "neck_y": 0.105, "head_y": 0.130, "beak_y": 0.200, "breast_y": 0.040, "vent_y": -0.070, "collar": None,
        "eye": (0.180, 0.050, 0.0070),
        "shoulder": (0.050, 0.035), "wrist": 0.240,
        "wing": [(0.000, 0.100, -0.060, 0.035), (0.080, 0.120, -0.130, 0.038), (0.180, 0.125, -0.140, 0.040),
                 (0.240, 0.125, -0.135, 0.040), (0.320, 0.115, -0.120, 0.038), (0.380, 0.105, -0.100, 0.036),
                 (0.420, 0.096, -0.086, 0.035)],
        "wing_lod1": [0, 2, 3, 6],
        "fingers": {"n": 6, "root": 0.385, "tip": 0.550, "fall": 0.040, "y": (0.088, -0.072), "w": 0.038},
        "tail": {"y": -0.100, "z": 0.020, "w0": 0.040, "len": 0.190, "w1": 0.100, "shape": "round"},
        "legs": None,
        "length": 0.54,
    },
    "duck": {
        "body": [(-0.200, 0.025, 0.020, 0.014), (-0.150, 0.015, 0.060, 0.045), (-0.070, 0.000, 0.090, 0.068),
                 (0.020, 0.000, 0.095, 0.072), (0.090, 0.012, 0.080, 0.066), (0.140, 0.040, 0.045, 0.045),
                 (0.170, 0.085, 0.032, 0.034), (0.190, 0.120, 0.034, 0.038), (0.225, 0.130, 0.034, 0.036),
                 (0.250, 0.120, 0.025, 0.022), (0.275, 0.108, 0.022, 0.010), (0.300, 0.100, 0.019, 0.007),
                 (0.310, 0.097, 0.010, 0.004)],
        "body_lod1": [0, 2, 3, 5, 7, 8, 10, 12],
        "neck_y": 0.130, "head_y": 0.180, "beak_y": 0.252, "breast_y": 0.060, "vent_y": -0.120, "collar": (0.146, 0.162),
        "eye": (0.228, 0.140, 0.0060),
        "shoulder": (0.070, 0.040), "wrist": 0.150,
        "wing": [(0.000, 0.090, -0.020, 0.040), (0.070, 0.100, -0.050, 0.040), (0.150, 0.100, -0.060, 0.040),
                 (0.220, 0.085, -0.055, 0.038), (0.290, 0.060, -0.045, 0.035), (0.340, 0.030, -0.030, 0.032),
                 (0.375, 0.002, -0.012, 0.030)],
        "wing_lod1": [0, 2, 4, 6],
        "fingers": None,
        "speculum": True,
        "tail": {"y": -0.170, "z": 0.030, "w0": 0.030, "len": 0.075, "w1": 0.012, "shape": "point", "lift": 0.02},
        "legs": None,
        "length": 0.58,
    },
    "sparrow": {
        "body": [(-0.040, 0.006, 0.008, 0.007), (-0.025, 0.002, 0.018, 0.017), (0.000, 0.000, 0.024, 0.023),
                 (0.020, 0.004, 0.024, 0.022), (0.036, 0.012, 0.019, 0.019), (0.048, 0.018, 0.018, 0.019),
                 (0.062, 0.018, 0.016, 0.016), (0.072, 0.014, 0.008, 0.009), (0.083, 0.011, 0.0015, 0.002)],
        "body_lod1": [0, 2, 3, 5, 7, 8],
        "neck_y": 0.030, "head_y": 0.040, "beak_y": 0.070, "breast_y": 0.012, "vent_y": -0.020, "collar": None,
        "eye": (0.060, 0.022, 0.0028),
        "shoulder": (0.016, 0.012), "wrist": 0.045,
        "wing": [(0.000, 0.030, -0.012, 0.012), (0.025, 0.034, -0.026, 0.012), (0.045, 0.034, -0.028, 0.012),
                 (0.070, 0.028, -0.024, 0.011), (0.090, 0.016, -0.016, 0.010), (0.101, 0.002, -0.006, 0.009)],
        "wing_lod1": [0, 2, 4, 5],
        "fingers": None,
        "tail": {"y": -0.030, "z": 0.008, "w0": 0.010, "len": 0.050, "w1": 0.018, "shape": "notch"},
        "legs": {"x": 0.008, "y": 0.004, "z": -0.015, "foot": -0.045, "toe": 0.014},
        "length": 0.15,
    },
}


def body_zone(sp, c, n):
    y, up = c.y, n.z
    if y >= sp["beak_y"]:
        return BEAK
    col = sp.get("collar")
    if col and col[0] <= y <= col[1]:
        return THROAT
    if y >= sp["head_y"]:
        if up > 0.45:
            return CROWN
        if up < -0.35:
            return THROAT if not col else FACE
        return FACE
    if y >= sp["neck_y"]:
        if up > 0.15:
            return NECK
        return BREAST if up < -0.25 else (NECK if col else FACE)
    if up > 0.35:
        return BACK
    if up < -0.3:
        if y > sp["breast_y"]:
            return BREAST
        return BELLY if y > sp["vent_y"] else RUMP
    return BREAST if y > sp["breast_y"] + 0.4 * (sp["neck_y"] - sp["breast_y"]) else FLANK


class Mesh:
    """Polygon soup with a zone per face and smooth flags."""

    def __init__(self):
        self.v = []
        self.f = []
        self.zone = []
        self.smooth = []

    def add(self, geo, zone, smooth=True):
        """zone: an int, or fn(face centre, face normal) -> int."""
        o = len(self.v)
        self.v.extend(Vector(p) for p in geo.v)
        for f in geo.f:
            idx = tuple(i + o for i in f)
            self.f.append(idx)
            if callable(zone):
                pts = [self.v[i] for i in idx]
                c = sum(pts, Vector()) / len(pts)
                self.zone.append(zone(c, L._poly_normal(pts)))
            else:
                self.zone.append(zone)
            self.smooth.append(smooth)

    def add_zoned(self, geo, zones, smooth=True):
        o = len(self.v)
        self.v.extend(Vector(p) for p in geo.v)
        for f, z in zip(geo.f, zones):
            self.f.append(tuple(i + o for i in f))
            self.zone.append(z)
            self.smooth.append(smooth)


def mirror(geo):
    g = L.Geo()
    g.v = [Vector((-p.x, p.y, p.z)) for p in geo.v]
    g.f = [tuple(reversed(f)) for f in geo.f]
    return g


def body_geo(sp, lod):
    rings = sp["body"] if lod == 0 else [sp["body"][i] for i in sp["body_lod1"]]
    segs = 10 if lod == 0 else 6
    # loft: u = -X (width), w = +Z (height) for a path along +Y.
    return L.loft([((0.0, y, z), rx, rz) for (y, z, rx, rz) in rings], segs, cap0=True, cap1=True)


def wing_geo(sp, lod):
    """Right wing (x > 0): a cambered surface over the stations, upper side +Z.

    Returns (geo, zones)."""
    sx, sz = sp["shoulder"]
    wrist = sp["wrist"]
    st = sp["wing"] if lod == 0 else [sp["wing"][i] for i in sp["wing_lod1"]]
    chord = [0.0, 0.42, 1.0] if lod == 0 else [0.0, 1.0]
    span = st[-1][0]
    g = L.Geo()
    zones = []
    rows = []
    for (s, yle, yte, z) in st:
        c = yle - yte
        row = []
        for t in chord:
            hump = 0.10 * c * math.sin(math.pi * min(t / 0.85, 1.0)) * (1.0 - 0.7 * s / max(span, 1e-6))
            row.append(g.add_v((sx + s, yle - c * t, z + hump)))
        rows.append(row)
    for i in range(len(rows) - 1):
        smid = 0.5 * (st[i][0] + st[i + 1][0])
        for j in range(len(chord) - 1):
            g.add_f((rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]))
            hand = smid > wrist
            if j == 0 and len(chord) > 2:
                zones.append(FLIGHT if hand and smid > wrist + 0.35 * (span - wrist) else COVERTS)
            elif len(chord) == 2:
                zones.append(FLIGHT if hand else COVERTS)
            else:
                spec = sp.get("speculum") and 0.2 * wrist < smid < 0.95 * wrist
                zones.append(SPECULUM if spec else FLIGHT)
    # Feather tips along the trailing edge (near LOD only).
    if lod == 0:
        te = len(chord) - 1
        for i in range(len(rows) - 1):
            a, b = g.v[rows[i][te]], g.v[rows[i + 1][te]]
            for k in range(2):
                p0 = a.lerp(b, k / 2.0)
                p1 = a.lerp(b, (k + 1) / 2.0)
                tip = (p0 + p1) * 0.5 + Vector((0.0, -0.18 * (p1 - p0).length, -0.001))
                i0, i1, i2 = g.add_v(p0), g.add_v(tip), g.add_v(p1)
                g.add_f((i0, i1, i2))
                zones.append(FLIGHT)
    fing = sp.get("fingers")
    if fing:
        last = st[-1]
        if lod == 0:
            n = fing["n"]
            for k in range(n):
                f = k / (n - 1)
                yr = last[1] - (last[1] - last[2]) * (0.12 + 0.76 * f)
                ytip = fing["y"][0] + (fing["y"][1] - fing["y"][0]) * f
                stip = fing["tip"] - fing["fall"] * abs(f - 0.35) / 0.65
                root = Vector((sx + fing["root"], yr, last[3] + 0.001 * k))
                tip = Vector((sx + stip, ytip, last[3] - 0.004 + 0.001 * k))
                d = (tip - root).normalized()
                side = Vector((-d.y, d.x, 0.0)).normalized()
                w = fing["w"] * (1.0 - 0.25 * f)
                mid = root.lerp(tip, 0.6)
                q = [g.add_v(root + side * w * 0.5), g.add_v(root - side * w * 0.5),
                     g.add_v(mid - side * w * 0.42), g.add_v(mid + side * w * 0.42), g.add_v(tip)]
                # Winding for an upward normal: side points to the leading edge.
                g.add_f((q[0], q[1], q[2], q[3]))
                zones.append(FLIGHT)
                g.add_f((q[3], q[2], q[4]))
                zones.append(FLIGHT)
        else:
            a = rows[-1][0]
            b = rows[-1][-1]
            ymid = 0.5 * (fing["y"][0] + fing["y"][1])
            tip = g.add_v((sx + fing["tip"], ymid, last[3] - 0.004))
            g.add_f((a, b, tip))
            zones.append(FLIGHT)
    # Make every face point up (+Z) so FRONT_FACING means the upper side.
    for idx in range(len(g.f)):
        pts = [g.v[i] for i in g.f[idx]]
        if L._poly_normal(pts).z < 0.0:
            g.f[idx] = tuple(reversed(g.f[idx]))
    return g, zones


def tail_geo(sp, lod):
    t = sp["tail"]
    y0, z0, w0, ln, w1 = t["y"], t["z"], t["w0"], t["len"], t["w1"]
    lift = t.get("lift", 0.0)
    pts = []
    shape = t["shape"]
    if shape == "round":
        n = 7 if lod == 0 else 3
        for k in range(n + 1):
            a = math.pi * (k / n - 0.5)       # -90 .. 90 deg across the fan
            x = w1 * math.sin(a)
            y = y0 - ln * (0.82 + 0.18 * math.cos(a))
            pts.append((x, y))
    elif shape == "fork":
        sl = t["streamer"]
        pts = [(-w1, y0 - sl), (-w1 + 0.006, y0 - sl + 0.012), (-0.010, y0 - ln * 0.9), (0.0, y0 - ln * 0.8),
               (0.010, y0 - ln * 0.9), (w1 - 0.006, y0 - sl + 0.012), (w1, y0 - sl)]
        if lod > 0:
            pts = [(-w1, y0 - sl), (0.0, y0 - ln * 0.8), (w1, y0 - sl)]
    elif shape == "notch":
        pts = [(-w1, y0 - ln), (-0.4 * w1, y0 - ln * 1.02), (0.0, y0 - ln * 0.9), (0.4 * w1, y0 - ln * 1.02), (w1, y0 - ln)]
    else:   # point
        pts = [(-w1, y0 - ln * 0.8), (0.0, y0 - ln), (w1, y0 - ln * 0.8)]
    g = L.Geo()
    root = [g.add_v((-w0, y0, z0)), g.add_v((0.0, y0 + 0.01, z0 + 0.003)), g.add_v((w0, y0, z0))]
    out = [g.add_v((x, y, z0 + lift + 0.004 * (1.0 - abs(x) / max(w1, 1e-6)))) for (x, y) in pts]
    # Fan from the root centre; outline runs from -x to +x.
    g.add_f((root[0], out[0], root[1]))
    for k in range(len(out) - 1):
        g.add_f((root[1], out[k], out[k + 1]))
    g.add_f((root[1], out[-1], root[2]))
    for idx in range(len(g.f)):
        if L._poly_normal([g.v[i] for i in g.f[idx]]).z < 0.0:
            g.f[idx] = tuple(reversed(g.f[idx]))
    return g


def eye_geo(sp, side):
    y, z, r = sp["eye"]
    # The eye sits on the head surface: find the ring half width at y.
    rings = sp["body"]
    rx = rings[0][2]
    for a, b in zip(rings, rings[1:]):
        if a[0] <= y <= b[0]:
            t = (y - a[0]) / (b[0] - a[0])
            rx = a[2] + (b[2] - a[2]) * t
    return L.ellipsoid((side * (rx * 0.9), y, z), (r * 0.7, r, r), segs=6, rings=4)


def leg_geo(sp, side):
    lg = sp["legs"]
    g = L.Geo()
    x, y, z, foot, toe = side * lg["x"], lg["y"], lg["z"], lg["foot"], lg["toe"]
    w = toe * 0.12
    # Leg: a thin four-sided strut from the hip to the foot.
    top = [g.add_v((x - w, y - w, z)), g.add_v((x + w, y - w, z)), g.add_v((x + w, y + w, z)), g.add_v((x - w, y + w, z))]
    bot = [g.add_v((x - w * 0.7, y - w * 0.7, foot)), g.add_v((x + w * 0.7, y - w * 0.7, foot)),
           g.add_v((x + w * 0.7, y + w * 0.7, foot)), g.add_v((x - w * 0.7, y + w * 0.7, foot))]
    for k in range(4):
        k2 = (k + 1) % 4
        g.add_f((top[k], bot[k], bot[k2], top[k2]))
    # Toes: three forward, one back, flat triangles on the ground.
    fz = foot + 0.001
    c = g.add_v((x, y, fz + 0.002))
    for ang in (-0.45, 0.0, 0.45, math.pi):
        d = Vector((math.sin(ang), math.cos(ang), 0.0))
        s = Vector((d.y, -d.x, 0.0)) * w
        ln = toe * (0.65 if ang == math.pi else 1.0)
        a = g.add_v(Vector((x, y, fz)) + s)
        b = g.add_v(Vector((x, y, fz)) + d * ln)
        e = g.add_v(Vector((x, y, fz)) - s)
        g.add_f((c, a, b))
        g.add_f((c, b, e))
    return g


def build(name, sp, lod, col):
    m = Mesh()
    m.add(body_geo(sp, lod), lambda c, n: body_zone(sp, c, n))
    wg, wz = wing_geo(sp, lod)
    m.add_zoned(wg, wz)
    m.add_zoned(mirror(wg), wz)
    m.add(tail_geo(sp, lod), TAIL, smooth=False)
    if lod == 0:
        for side in (1.0, -1.0):
            m.add(eye_geo(sp, side), EYE)
            if sp.get("legs"):
                m.add(leg_geo(sp, side), LEGS, smooth=False)
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(p) for p in m.v], [], m.f)
    me.update()
    for poly, sm in zip(me.polygons, m.smooth):
        poly.use_smooth = sm
    obj = bpy.data.objects.new(name, me)
    col.objects.link(obj)
    ao = L.vertex_ao(me, dist=0.3 * sp["length"], strength=0.6) if lod == 0 else [1.0] * len(m.v)
    uv = me.uv_layers.new(name="UVMap")
    for poly, z in zip(me.polygons, m.zone):
        for li in poly.loop_indices:
            vi = me.loops[li].vertex_index
            # glTF flips V on export (v' = 1 - v), so store 1 - ao.
            uv.data[li].uv = (float(z) + LOD_ZONE_OFFSET * lod, 1.0 - ao[vi])
    return obj, len(me.polygons), sum(len(p.vertices) - 2 for p in me.polygons)


def metrics(sp):
    sx = sp["shoulder"][0]
    tip = sp["wing"][-1][0]
    if sp.get("fingers"):
        tip = max(tip, sp["fingers"]["tip"])
    return {"shoulder": sx, "wrist": sx + sp["wrist"], "span": sx + tip,
            "stand": -sp["legs"]["foot"] if sp.get("legs") else 0.0}


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = os.path.abspath(argv[0]) if argv else os.path.abspath(os.path.join(HERE, "..", "..", "assets", "models", "birds"))
    os.makedirs(out, exist_ok=True)
    L.clear_scene()
    col = L.new_collection("Birds")
    objs = []
    for name, sp in SPECIES.items():
        for lod in (0, 1):
            ob, _faces, tris = build("%s_lod%d" % (name, lod), sp, lod, col)
            objs.append(ob)
            print("bird %s lod%d: %d triangles" % (name, lod, tris))
        print("bird %s metrics %s" % (name, metrics(sp)))
    L.export_glb(os.path.join(out, "birds.glb"), objs)
    print("wrote", os.path.join(out, "birds.glb"))


main()
