"""Body variants: proportions, outfits and the skinned body meshes.

Heads and hands are modelled at one "unit" size for every variant (so hair,
hats and props fit everyone); the game scales the Head and Hand bones per
variant (HEAD_SCALE / HAND_SCALE below, mirrored in villager_catalog.gd).
"""

import math

from mathutils import Vector

import villager_lib as L
from villager_lib import (SKIN, TOP, FOREARM, ACCENT, BOTTOM, SHIN, SHOES, BELT, APRON, APRON_BIB,
                          METAL, SOLE, Part, loft, ellipsoid, lathe, box, Geo)

# --- proportions -------------------------------------------------------------------------

ADULT_M = dict(
    hip=0.84, spine=0.97, chest=1.12, neck=1.37, head=1.42, shoulder=1.34, sh_x=0.19,
    upper=0.27, lower=0.235, leg_x=0.092, knee=0.45, ankle=0.085, foot=0.17, belt=0.965,
    w_crotch=0.10, w_hip=0.168, d_hip=0.115, w_waist=0.163, d_waist=0.114, w_belly=0.17, d_belly=0.122,
    belly_fwd=0.008, w_chest=0.188, d_chest=0.124, chest_fwd=0.01, w_upper=0.193, d_upper=0.112,
    w_sh=0.17, d_sh=0.09, r_neck=0.056,
    r_sh=0.064, r_arm=0.057, r_elbow=0.049, r_fore=0.049, r_wrist=0.04,
    r_thigh=0.088, r_knee=0.068, r_calf=0.07, r_ankle=0.05,
    shin=0.30, tunic_hem=0.60, skirt_hem=0.07, hem_r=0.27, robe_hem=0.06,
)

ADULT_F = dict(
    hip=0.80, spine=0.93, chest=1.08, neck=1.32, head=1.365, shoulder=1.29, sh_x=0.165,
    upper=0.255, lower=0.222, leg_x=0.086, knee=0.43, ankle=0.082, foot=0.155, belt=0.95,
    w_crotch=0.10, w_hip=0.182, d_hip=0.124, w_waist=0.142, d_waist=0.104, w_belly=0.148, d_belly=0.108,
    belly_fwd=0.004, w_chest=0.163, d_chest=0.122, chest_fwd=0.022, w_upper=0.168, d_upper=0.108,
    w_sh=0.152, d_sh=0.086, r_neck=0.05,
    r_sh=0.055, r_arm=0.05, r_elbow=0.043, r_fore=0.043, r_wrist=0.035,
    r_thigh=0.082, r_knee=0.062, r_calf=0.064, r_ankle=0.046,
    shin=0.28, tunic_hem=0.58, skirt_hem=0.10, hem_r=0.28, robe_hem=0.06,
)


def _scaled(P, k, **over):
    Q = dict(P)
    for key in ("hip", "spine", "chest", "neck", "head", "shoulder", "upper", "lower", "knee", "ankle", "belt",
                "shin", "tunic_hem", "skirt_hem", "robe_hem"):
        Q[key] = P[key] * k
    Q.update(over)
    return Q


ELDER_M = _scaled(ADULT_M, 0.975, w_belly=0.185, d_belly=0.142, belly_fwd=0.03, w_waist=0.175, d_waist=0.128,
                  w_sh=0.162, w_upper=0.186, w_chest=0.184, d_chest=0.126, r_arm=0.054, r_fore=0.047)
ELDER_F = _scaled(ADULT_F, 0.97, w_waist=0.16, d_waist=0.118, w_belly=0.165, d_belly=0.126, belly_fwd=0.014,
                  w_hip=0.188, chest_fwd=0.024, w_sh=0.148)

CHILD_M = dict(
    hip=0.52, spine=0.60, chest=0.69, neck=0.84, head=0.872, shoulder=0.815, sh_x=0.125,
    upper=0.17, lower=0.15, leg_x=0.064, knee=0.29, ankle=0.06, foot=0.12, belt=0.60,
    w_crotch=0.075, w_hip=0.12, d_hip=0.085, w_waist=0.118, d_waist=0.088, w_belly=0.122, d_belly=0.092,
    belly_fwd=0.01, w_chest=0.124, d_chest=0.088, chest_fwd=0.004, w_upper=0.128, d_upper=0.082,
    w_sh=0.118, d_sh=0.07, r_neck=0.042,
    r_sh=0.045, r_arm=0.04, r_elbow=0.035, r_fore=0.035, r_wrist=0.03,
    r_thigh=0.06, r_knee=0.048, r_calf=0.048, r_ankle=0.038,
    shin=0.19, tunic_hem=0.39, skirt_hem=0.17, hem_r=0.19, robe_hem=0.05,
)
CHILD_F = dict(CHILD_M, sh_x=0.118, w_sh=0.112, w_hip=0.124, w_waist=0.112, d_waist=0.084, skirt_hem=0.19, hem_r=0.2)

BABY = dict(
    hip=0.34, spine=0.40, chest=0.46, neck=0.56, head=0.585, shoulder=0.545, sh_x=0.09,
    upper=0.11, lower=0.10, leg_x=0.05, knee=0.19, ankle=0.045, foot=0.085, belt=0.41,
    w_crotch=0.06, w_hip=0.095, d_hip=0.075, w_waist=0.102, d_waist=0.082, w_belly=0.11, d_belly=0.09,
    belly_fwd=0.014, w_chest=0.1, d_chest=0.078, chest_fwd=0.004, w_upper=0.1, d_upper=0.07,
    w_sh=0.09, d_sh=0.06, r_neck=0.034,
    r_sh=0.036, r_arm=0.033, r_elbow=0.03, r_fore=0.03, r_wrist=0.026,
    r_thigh=0.048, r_knee=0.04, r_calf=0.04, r_ankle=0.032,
    shin=0.12, tunic_hem=0.2, skirt_hem=0.2, hem_r=0.15, robe_hem=0.04,
)

# variant -> (proportions, [outfits], head bone scale, hand bone scale)
VARIANTS = {
    "adult_m": (ADULT_M, ["tunic", "robe"], 1.0, 1.0),
    "adult_f": (ADULT_F, ["dress", "robe"], 0.97, 0.9),
    "elder_m": (ELDER_M, ["tunic", "robe"], 1.0, 1.0),
    "elder_f": (ELDER_F, ["dress", "robe"], 0.97, 0.9),
    "child_m": (CHILD_M, ["tunic"], 0.86, 0.72),
    "child_f": (CHILD_F, ["dress"], 0.86, 0.7),
    "baby": (BABY, ["smock"], 0.74, 0.55),
}
# The reference skeleton: animations and shared parts are authored on it.
REF = "adult_m"

# Unit head (relative to the Head bone head).
HEAD_C = Vector((0.0, -0.006, 0.128))
HEAD_R = Vector((0.13, 0.132, 0.148))
FACE_SPAN = 0.30   # metres of head covered by one face-atlas cell (square)


def head_centre(P):
    return Vector((0, 0, P["head"])) + HEAD_C


def _q(q, hi, mid, lo):
    return (hi, mid, lo)[q]


# --- weights ------------------------------------------------------------------------------

def _w_torso(P, segs):
    bones = ["Hips", "Spine", "Chest", "Neck", "Head", "LeftShoulder", "RightShoulder", "LeftUpperLeg", "RightUpperLeg"]
    bias = {"LeftUpperLeg": 1.7, "RightUpperLeg": 1.7, "Head": 1.25, "LeftShoulder": 1.15, "RightShoulder": 1.15}

    def fn(p):
        b = bones if p.z < P["chest"] else [x for x in bones if "Leg" not in x]
        return L.distance_weights(p, b, segs, bias=bias)
    return fn


def _w_skirt(P, top_z, bottom_z, leg=0.6):
    """Skirts/hems: hips plus the leg on the same side. The front drapes over the
    thighs and, below the knee, hangs from the shins (sitting, kneeling,
    striding); the back stays with the hips."""

    def fn(p):
        t = max(0.0, min(1.0, (top_z - p.z) / max(top_z - bottom_z, 0.01)))
        front = max(0.0, min(1.0, -p.y / 0.12))
        lw = min(0.95, leg * (0.7 + 0.6 * front) * t * t * (3 - 2 * t))
        s = max(0.0, min(1.0, 0.5 + p.x / 0.12))
        shin = 0.0
        if bottom_z < P["knee"]:
            kt = max(0.0, min(1.0, (P["knee"] + 0.05 - p.z) / 0.15))
            shin = kt * (0.25 + 0.6 * front)
        out = {"Hips": 1.0 - lw}
        if lw > 0.0:
            for side, k in (("Left", s), ("Right", 1.0 - s)):
                k = 0.1 + 0.8 * k
                if k * lw > 0.005:
                    out[side + "UpperLeg"] = k * lw * (1.0 - shin)
                    if shin > 0.0:
                        out[side + "LowerLeg"] = k * lw * shin
        tot = sum(out.values())
        return {b: w / tot for b, w in out.items()}
    return fn


# --- parts --------------------------------------------------------------------------------

def torso_part(P, outfit, segs, q, shawl=False):
    hip, belt, chest, sh, neck, head = P["hip"], P["belt"], P["chest"], P["shoulder"], P["neck"], P["head"]
    ex = 2.5
    rings = [
        ((0, 0.0, hip - 0.085), P["w_crotch"], P["d_hip"] * 0.7, 2.0),
        ((0, 0.008, hip - 0.04), P["w_hip"] * 0.94, P["d_hip"] * 0.96, ex),
        ((0, 0.006, hip + 0.02), P["w_hip"], P["d_hip"], ex),
        ((0, 0.0, belt), P["w_waist"], P["d_waist"], ex),
        ((0, -P["belly_fwd"], (belt + chest) * 0.5), P["w_belly"], P["d_belly"], ex),
        ((0, -P["chest_fwd"], chest + 0.02), P["w_chest"], P["d_chest"], ex),
        ((0, -P["chest_fwd"] * 0.5, chest + (sh - chest) * 0.55), P["w_upper"], P["d_upper"], ex),
        ((0, 0.004, sh - 0.012), P["w_sh"], P["d_sh"], 2.8),
        ((0, 0.006, sh + (neck - sh) * 0.55), P["w_sh"] * 0.62, P["d_sh"] * 0.85, 2.3),
        ((0, 0.004, neck + 0.004), P["r_neck"] * 1.12, P["r_neck"] * 1.05, 2.0),
        ((0, 0.0, head + 0.02), P["r_neck"], P["r_neck"] * 0.98, 2.0),
    ]
    if q >= 2:
        rings = rings[:5] + rings[6:]
    frames = [(Vector((1, 0, 0)), Vector((0, -1, 0)))] * len(rings)
    g = loft(rings, segs, cap0=True, cap1=True, frames=frames)

    def zone(c, n):
        z = c.z
        front = c.y < -0.01
        if z > neck - 0.004:
            return SKIN
        if outfit in ("tunic", "smock"):
            vz = sh - 0.075
            if front and z > vz and abs(c.x) < 0.006 + 0.04 * (z - vz) / 0.075:
                return SKIN
            if outfit == "tunic" and abs(z - belt) < 0.022:
                return BELT
            if outfit == "tunic" and z > belt:
                opening = front and abs(c.x) < 0.04 + 0.05 * max(0.0, (z - belt) / (sh - belt))
                return TOP if opening else ACCENT
            return TOP
        if outfit == "robe":
            if front and z > sh - 0.055 and abs(c.x) < 0.05:
                return SKIN
            if abs(z - belt) < 0.016:
                return BELT
            if front and abs(c.x) < 0.048 and z < sh - 0.01:
                return ACCENT
            return TOP
        # dress
        if front and z > sh - 0.06 and abs(c.x) < 0.085:
            return SKIN
        if abs(z - belt) < 0.014:
            return BELT
        if z < belt:
            return BOTTOM
        if shawl:
            if z > chest - 0.01 and not (front and abs(c.x) < 0.03 + 0.25 * max(0.0, z - (chest - 0.01))):
                return ACCENT
            return TOP
        bust = chest + (sh - chest) * 0.25
        if z < bust:
            return ACCENT
        return TOP

    return Part("torso", g, zone, None, subdiv=1, lod_subdiv=[0, 0])


def head_parts(P, q, segs):
    hb = Vector((0, 0, P["head"]))
    hc = hb + HEAD_C
    r = HEAD_R

    def shape(d):
        k = 1.0
        if d.z < -0.15:
            # Narrower jaw toward a soft round chin.
            k *= 1.0 - 0.16 * min(1.0, (-d.z - 0.15) / 0.8) * (0.6 + 0.4 * abs(d.x))
        if d.y < -0.3 and d.z < 0.1:
            k *= 1.0 + 0.04 * min(1.0, (-d.y - 0.3) / 0.7)   # full cheeks
        if d.z > 0.5:
            k *= 1.0 + 0.03 * (d.z - 0.5)                 # rounder crown
        return k

    rows = _q(q, 8, 8, 6)
    hs = _q(q, segs, segs, max(8, segs - 2))
    g = ellipsoid(hc, r, segs=hs, rings=rows, fn=shape)

    def uv(cen, v):
        if cen.y < hc.y - 0.04 and cen.z > hc.z - 0.2:
            return (0.5 + v.x / FACE_SPAN, 0.5 + (v.z - hc.z) / FACE_SPAN)
        return None

    parts = [Part("head", g, SKIN, {"Head": 1.0}, subdiv=1, uv=uv, lod_subdiv=[0, 0])]
    if q < 2:
        nose = ellipsoid(hc + Vector((0, -r.y * 0.985, -0.036)), (0.022, 0.021, 0.025), segs=6, rings=4)
        parts.append(Part("nose", nose, SKIN, {"Head": 1.0}, subdiv=1, lod_subdiv=[0, 0]))
        for sx in (1, -1):
            ear = ellipsoid(hc + Vector((sx * r.x * 0.96, 0.008, -0.014)), (0.018, 0.031, 0.038), segs=6, rings=4)
            parts.append(Part("ear", ear, SKIN, {"Head": 1.0}, subdiv=1 if q == 0 else 0, lod_subdiv=[0, 0]))
    return parts


def arm_parts(P, segs, q, sleeve="long"):
    out = []
    pts = L.rig_points(P)
    sg = L.bone_segments(P)
    for side, pre in ((1, "Left"), (-1, "Right")):
        ua = pts[pre + "UpperArm"][0]
        d = L.arm_dir(side)
        la = pts[pre + "LowerArm"][0]
        hd = pts[pre + "Hand"][0]
        up = P["upper"]
        rings = [
            (ua - d * 0.035 + Vector((-side * 0.01, 0, 0.0)), P["r_sh"] * 0.6, P["r_sh"] * 0.6),
            (ua - d * 0.005, P["r_sh"], P["r_sh"] * 0.98),
            (ua + d * (up * 0.3), P["r_arm"] * 1.04, P["r_arm"]),
            (ua + d * (up * 0.72), P["r_arm"] * 0.95, P["r_arm"] * 0.92),
            (la, P["r_elbow"], P["r_elbow"]),
            (la + d * (P["lower"] * 0.4), P["r_fore"] * 1.03, P["r_fore"]),
            (hd - d * 0.035, P["r_wrist"] * 1.25, P["r_wrist"] * 1.22),
            (hd - d * 0.012, P["r_wrist"] * 1.2, P["r_wrist"] * 1.18),
            (hd + d * 0.004, P["r_wrist"] * 0.85, P["r_wrist"] * 0.85),
        ]
        if q >= 2:
            rings = [rings[0], rings[1], rings[3], rings[4], rings[6], rings[8]]
        g = loft(rings, segs)
        elbow_s = up + 0.02

        def zone(c, n, ua=ua, d=d, elbow_s=elbow_s):
            s = (c - ua).dot(d)
            return TOP if s < elbow_s else FOREARM

        bones = [pre + "Shoulder", pre + "UpperArm", pre + "LowerArm", pre + "Hand"]
        out.append(Part("arm" + pre, g, zone, lambda p, b=bones: L.distance_weights(p, b, sg, bias={b[0]: 1.3}),
                        subdiv=0, lod_subdiv=[0, 0]))
        out.extend(hand_parts(P, side, pre, hd, d, sg, q))
    return out


def hand_parts(P, side, pre, hd, d, sg, q):
    # Unit-size mitten hand with a thumb; palms face the body in the rest pose.
    u = Vector((0, 1, 0))
    w = d.cross(u).normalized()
    if w.x * side > 0:
        w = -w
    fr = lambda: (u, w)
    rings = [
        (hd - d * 0.006, 0.034, 0.025),
        (hd + d * 0.035, 0.054, 0.031),
        (hd + d * 0.08, 0.057, 0.029),
        (hd + d * 0.115, 0.05, 0.025),
        (hd + d * 0.14, 0.03, 0.018),
    ]
    if q >= 1:
        rings = [rings[0], rings[1], rings[3], rings[4]]
    g = loft(rings, 6, frames=[fr() for _ in rings])
    bones = [pre + "LowerArm", pre + "Hand"]
    parts = [Part("hand" + pre, g, SKIN, lambda p, b=bones: L.distance_weights(p, b, sg, bias={b[0]: 2.2}),
                  subdiv=1, lod_subdiv=[0, 0])]
    if q < 2:
        base = hd + d * 0.035 - u * 0.036 + w * 0.006
        tip = base + d * 0.04 - u * 0.035
        t = loft([(base, 0.019, 0.019), (base + (tip - base) * 0.5, 0.018, 0.017), (tip, 0.013, 0.013)], 6)
        parts.append(Part("thumb" + pre, t, SKIN, {pre + "Hand": 1.0}, subdiv=1 if q == 0 else 0, lod_subdiv=[0, 0]))
    return parts


def leg_parts(P, segs, q, outfit):
    out = []
    pts = L.rig_points(P)
    sg = L.bone_segments(P)
    for side, pre in ((1, "Left"), (-1, "Right")):
        hip = pts[pre + "UpperLeg"][0]
        knee = pts[pre + "LowerLeg"][0]
        ankle = pts[pre + "Foot"][0]
        rings = [
            (hip + Vector((-side * 0.01, 0, 0.06)), P["r_thigh"] * 0.85, P["r_thigh"] * 0.85),
            (hip + Vector((0, 0, 0.0)), P["r_thigh"] * 1.02, P["r_thigh"] * 1.02),
            (hip + (knee - hip) * 0.45, P["r_thigh"] * 0.95, P["r_thigh"] * 0.95),
            (knee + Vector((0, 0, 0.02)), P["r_knee"], P["r_knee"]),
            (knee + (ankle - knee) * 0.3, P["r_calf"], P["r_calf"] * 1.03),
            (knee + (ankle - knee) * 0.72, P["r_ankle"] * 1.18, P["r_ankle"] * 1.15),
            (ankle + Vector((0, 0, 0.012)), P["r_ankle"], P["r_ankle"]),
        ]
        if q >= 2:
            rings = [rings[0], rings[1], rings[3], rings[4], rings[6]]
        g = loft(rings, segs)
        shin = P["shin"]

        def zone(c, n, shin=shin):
            return BOTTOM if c.z > shin else SHIN

        bones = ["Hips", pre + "UpperLeg", pre + "LowerLeg", pre + "Foot"]
        out.append(Part("leg" + pre, g, zone, lambda p, b=bones: L.distance_weights(p, b, sg, bias={"Hips": 2.2, b[3]: 1.4}),
                        subdiv=0, lod_subdiv=[0, 0]))
        # Boot: heel to toe, flat sole.
        f = P["foot"]
        lx = side * P["leg_x"]
        ah = P["ankle"]
        k = f / 0.17
        rings = [
            ((lx, 0.045 * k, ah * 0.55), 0.04 * k, 0.04 * k),
            ((lx, 0.02 * k, ah * 0.78), 0.052 * k, 0.055 * k),
            ((lx, -0.04 * k, ah * 0.62), 0.056 * k, 0.05 * k),
            ((lx, -0.1 * k, ah * 0.46), 0.056 * k, 0.04 * k),
            ((lx, -0.15 * k, ah * 0.38), 0.047 * k, 0.032 * k),
            ((lx, -0.172 * k, ah * 0.36), 0.026 * k, 0.02 * k),
        ]
        if q >= 2:
            rings = [rings[0], rings[1], rings[3], rings[5]]
        boot = loft(rings, _q(q, 8, 6, 6))
        # Flatten the sole onto the ground.
        for i, v in enumerate(boot.v):
            if v.z < 0.006:
                boot.v[i] = Vector((v.x, v.y, 0.004 + (v.z - 0.006) * 0.1))
        bb = [pre + "LowerLeg", pre + "Foot", pre + "Toes"]

        def bzone(c, n):
            return SOLE if n.z < -0.6 else SHOES

        out.append(Part("boot" + pre, boot, bzone, lambda p, b=bb: L.distance_weights(p, b, sg, bias={b[0]: 1.6}),
                        subdiv=0, lod_subdiv=[0, 0]))
    return out


def skirt_part(P, kind, segs, q):
    """Dress skirt, robe, tunic hem or smock (lathe around the hips)."""
    hip, belt = P["hip"], P["belt"]
    if kind == "dress":
        hem = P["skirt_hem"]
        hr = P["hem_r"]
        top_r = P["w_waist"] * 1.05
        prof = [(hem, hr), (hem + 0.04, hr * 0.97), ((hip + hem) * 0.5, (P["w_hip"] * 1.12 + hr) * 0.5),
                (hip - 0.03, P["w_hip"] * 1.1), (belt - 0.005, top_r)]
        squash, zone, leg = 0.8, BOTTOM, 0.62
    elif kind == "robe":
        hem = P["robe_hem"]
        hr = P["hem_r"] * 0.95
        top_r = P["w_waist"] * 1.06
        prof = [(hem, hr), (hem + 0.05, hr * 0.97), ((hip + hem) * 0.5, (P["w_hip"] * 1.12 + hr) * 0.5),
                (hip - 0.03, P["w_hip"] * 1.1), (belt - 0.005, top_r)]
        squash, zone, leg = 0.82, None, 0.6
    elif kind == "smock":
        hem = P["tunic_hem"]
        hr = P["w_hip"] * 1.35
        top_r = P["w_belly"] * 1.06
        prof = [(hem, hr), (hem + 0.03, hr * 0.98), (hip, P["w_hip"] * 1.18), ((hip + P["chest"]) * 0.5, top_r)]
        squash, zone, leg = 0.85, TOP, 0.5
    else:  # tunic hem below the belt
        hem = P["tunic_hem"]
        hr = P["w_hip"] * 1.22
        top_r = P["w_waist"] * 1.06
        prof = [(hem, hr), (hem + 0.03, hr * 0.98), (hip - 0.02, P["w_hip"] * 1.12), (belt - 0.01, top_r)]
        squash, zone, leg = 0.84, TOP, 0.55

    def folds(i, a):
        if i <= 1:
            return 1.0 + 0.035 * math.sin(a * 7.0)
        return 1.0

    g = lathe(prof, segs, squash=squash, shape=folds)

    if kind == "robe":
        def zone(c, n):
            if c.y < -0.02 and abs(c.x) < 0.05:
                return ACCENT
            return TOP
    return Part("skirt_" + kind, g, zone, _w_skirt(P, belt, hem, leg), subdiv=0, lod_subdiv=[0, 0], recalc=False)


def belt_parts(P, outfit, segs, q):
    if outfit not in ("tunic", "robe"):
        return []
    belt = P["belt"]
    r = P["w_waist"] * (1.07 if outfit == "tunic" else 1.08)
    h = 0.022 if outfit == "tunic" else 0.012
    g = lathe([(belt - h, r), (belt + h, r)], segs, squash=P["d_waist"] / P["w_waist"] * 1.02)
    sg = L.bone_segments(P)
    parts = [Part("belt", g, BELT, {"Hips": 0.7, "Spine": 0.3}, subdiv=0, lod_subdiv=[0, 0])]
    if outfit == "tunic" and q < 2:
        b = box((0.0, -P["d_waist"] * 1.08, belt), (0.022, 0.006, 0.02))
        parts.append(Part("buckle", b, METAL, {"Hips": 0.7, "Spine": 0.3}, subdiv=0))
    if outfit == "robe" and q < 2:
        # Rope ends hanging at the front.
        for sx in (-0.025, 0.02):
            c0 = Vector((sx, -P["d_waist"] * 1.1, belt))
            rope = loft([(c0, 0.008, 0.008), (c0 + Vector((sx * 0.3, -0.01, -0.12)), 0.008, 0.008),
                         (c0 + Vector((sx * 0.5, -0.015, -0.2)), 0.012, 0.012)], 5)
            parts.append(Part("rope", rope, BELT, _w_skirt(P, belt, belt - 0.3, 0.3), subdiv=0))
    return parts


def apron_parts(P, outfit, q):
    """Waist apron (zone APRON) and bib (APRON_BIB); the shader collapses them when unused."""
    belt, hip, chest, sh = P["belt"], P["hip"], P["chest"], P["shoulder"]
    if outfit == "dress":
        bottom = P["skirt_hem"] + 0.12
        squash = 0.8
        prof = [(P["skirt_hem"], P["hem_r"]), ((hip + P["skirt_hem"]) * 0.5, (P["w_hip"] * 1.12 + P["hem_r"]) * 0.5),
                (hip - 0.03, P["w_hip"] * 1.1), (belt, P["w_waist"] * 1.05)]
    elif outfit == "tunic":
        bottom = max(P["knee"] + 0.02, P["tunic_hem"] - 0.12)
        squash = 0.84
        prof = [(P["tunic_hem"], P["w_hip"] * 1.22), (hip - 0.02, P["w_hip"] * 1.12), (belt, P["w_waist"] * 1.06)]
    else:
        return []
    g = Geo()
    cols = 7 if q == 0 else 5
    rows = 6 if q == 0 else 3
    span = math.radians(62)
    idx = []
    for i in range(rows + 1):
        z = belt - (belt - bottom) * i / rows
        r = _lerp_prof(z, prof)
        off = 0.014 + 0.012 * i / rows
        row = []
        for j in range(cols + 1):
            a = -math.pi / 2 - span + 2 * span * j / cols
            row.append(g.add_v((math.cos(a) * (r + off), math.sin(a) * (r * squash + off), z)))
        idx.append(row)
    for i in range(rows):
        for j in range(cols):
            g.add_f((idx[i][j], idx[i + 1][j], idx[i + 1][j + 1], idx[i][j + 1]))
    parts = [Part("apron", g, APRON, _w_skirt(P, belt, bottom, 0.55), subdiv=1 if q == 0 else 0, lod_subdiv=[0, 0], recalc=False)]
    # Bib up the chest, following the torso front.
    sg = L.bone_segments(P)
    bib = Geo()
    brows = 4 if q == 0 else 2
    bidx = []
    top = chest + (sh - chest) * 0.55
    for i in range(brows + 1):
        z = belt + (top - belt) * i / brows
        t = (z - belt) / (top - belt)
        w = 0.075 + 0.01 * t
        depth = _lerp_prof(z, [(belt, P["d_waist"]), ((belt + chest) * 0.5, P["d_belly"] + P["belly_fwd"]),
                               (chest + 0.02, P["d_chest"] + P["chest_fwd"]), (top, P["d_upper"] + P["chest_fwd"] * 0.5)])
        row = []
        for j in range(3):
            x = -w + w * j
            row.append(bib.add_v((x, -depth - 0.012 + 0.012 * abs(x) / w * 0.5, z)))
        bidx.append(row)
    for i in range(brows):
        for j in range(2):
            bib.add_f((bidx[i][j], bidx[i][j + 1], bidx[i + 1][j + 1], bidx[i + 1][j]))
    parts.append(Part("bib", bib, APRON_BIB, lambda p: L.distance_weights(p, ["Hips", "Spine", "Chest"], sg),
                      subdiv=1 if q == 0 else 0, lod_subdiv=[0, 0], recalc=False))
    return parts


def _lerp_prof(z, prof):
    prof = sorted(prof)
    if z <= prof[0][0]:
        return prof[0][1]
    for (z0, r0), (z1, r1) in zip(prof, prof[1:]):
        if z <= z1:
            t = (z - z0) / max(z1 - z0, 1e-6)
            return r0 + (r1 - r0) * t
    return prof[-1][1]


def body_parts(variant, outfit, q):
    P = VARIANTS[variant][0]
    sg = L.bone_segments(P)
    tsegs = _q(q, 10, 10, 8)
    lsegs = _q(q, 8, 7, 5)
    shawl = variant == "elder_f" and outfit == "dress"
    torso = torso_part(P, outfit, tsegs, q, shawl=shawl)
    torso.weights = _w_torso(P, sg)
    parts = [torso]
    parts += head_parts(P, q, _q(q, 10, 10, 8))
    parts += arm_parts(P, lsegs, q)
    parts += leg_parts(P, lsegs, q, outfit)
    parts.append(skirt_part(P, outfit, _q(q, 16, 12, 10), q))
    parts += belt_parts(P, outfit, tsegs, q)
    parts += apron_parts(P, outfit, q)
    return parts
