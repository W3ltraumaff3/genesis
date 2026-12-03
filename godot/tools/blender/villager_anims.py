"""Keyframed villager animations, authored as functions of the loop phase.

Each animation returns, for a phase t in [0, 1), a pose: bone -> (x, y, z)
rotation in degrees about armature-aligned axes (+X the character's left,
+Y backward, +Z up; applied in the parent's posed frame) and an optional hip
offset in metres. Useful signs:
  limb swing forward = -X, knee bend = +X, spine/head bend forward = +X,
  turn left = +Z, lean left = +Y, left arm down from the A-pose = +Y.
Right-side values are mirrored with mirror() (y and z flip).
"""

import math

import bpy
from mathutils import Euler, Matrix, Quaternion, Vector

FPS = 30
TAU = 2 * math.pi
# Arm poses are written as if the arms hung straight down at rest (the model's
# A-pose is undone in pose_to_local); this abducts a relaxed arm a little.
ARM_DOWN = -8.0


def s(t, k=1.0, ph=0.0):
    return math.sin(TAU * (k * t + ph))


def c(t, k=1.0, ph=0.0):
    return math.cos(TAU * (k * t + ph))


def bump(t, centre, width):
    """Smooth periodic bump (1 at centre, 0 beyond +-width), wraps at 1."""
    d = abs(((t - centre + 0.5) % 1.0) - 0.5)
    if d >= width:
        return 0.0
    x = d / width
    return 0.5 * (1 + math.cos(math.pi * x))


def ease(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


def mirror(v):
    return (v[0], -v[1], -v[2])


class Pose:
    def __init__(self):
        self.r = {}
        self.hips = Vector((0, 0, 0))

    def add(self, bone, x=0.0, y=0.0, z=0.0):
        a = self.r.get(bone, (0.0, 0.0, 0.0))
        self.r[bone] = (a[0] + x, a[1] + y, a[2] + z)
        return self

    def sym(self, bone, x=0.0, y=0.0, z=0.0):
        """Same motion on both sides (bone without Left/Right prefix)."""
        self.add("Left" + bone, x, y, z)
        self.add("Right" + bone, *mirror((x, y, z)))
        return self

    def side(self, pre, bone, x=0.0, y=0.0, z=0.0):
        v = (x, y, z) if pre == "Left" else mirror((x, y, z))
        return self.add(pre + bone, *v)


# --- building blocks ---------------------------------------------------------------------------

def relaxed_arms(p, t, sway=1.0, out=0.0):
    p.sym("UpperArm", 2.0 + sway * 1.5 * s(t, 1, 0.1), ARM_DOWN - out, 0)
    p.sym("LowerArm", -12.0 - sway * 2 * s(t, 1, 0.3), 0, 0)
    p.sym("Hand", 0, 0, 0)


def breathe(p, t, k=1, amp=1.0):
    b = s(t, k)
    p.add("Chest", -1.2 * amp * b)
    p.add("Spine", 0.4 * amp * b)
    p.sym("Shoulder", 0, 0, 0)
    p.add("LeftShoulder", 0, -1.2 * amp * b, 0)
    p.add("RightShoulder", 0, 1.2 * amp * b, 0)
    p.add("Neck", 0.6 * amp * b)


def walk_legs(p, t, stride=24.0, knee=55.0, bob=0.018, sway=0.012, hip_turn=5.0, lift=1.0):
    for pre, ph in (("Left", 0.0), ("Right", 0.5)):
        tt = (t + ph) % 1.0
        p.side(pre, "UpperLeg", -stride * math.cos(TAU * tt) - 4 * bump(tt, 0.72, 0.2) * lift)
        p.side(pre, "LowerLeg", knee * lift * bump(tt, 0.74, 0.24) + 10 * bump(tt, 0.08, 0.1))
        p.side(pre, "Foot", -10 * bump(tt, 0.0, 0.1) + 22 * bump(tt, 0.56, 0.1) - 8 * bump(tt, 0.8, 0.15))
        p.side(pre, "Toes", -18 * bump(tt, 0.58, 0.08))
    p.hips += Vector((sway * s(t, 1, 0.0), 0.0, -bob * c(t, 2) - bob * 0.4))
    p.add("Hips", 0, 1.5 * s(t, 1), -hip_turn * c(t))
    p.add("Spine", 0, -0.8 * s(t, 1), hip_turn * 0.6 * c(t))
    p.add("Chest", 0, 0, hip_turn * 0.9 * c(t))


def walk_arms(p, t, amp=20.0, elbow=16.0, pre_list=("Left", "Right")):
    for pre, ph in (("Left", 0.0), ("Right", 0.5)):
        if pre not in pre_list:
            continue
        tt = (t + ph) % 1.0
        sw = math.cos(TAU * tt)
        p.side(pre, "UpperArm", amp * sw + 3, ARM_DOWN - 2, 0)
        p.side(pre, "LowerArm", -elbow - 10 * max(0.0, -sw), 0, 0)


def look(p, t, yaw=10.0, pitch=2.0, k=1):
    p.add("Head", pitch * s(t, k, 0.3), 0, yaw * s(t, k))
    p.add("Neck", 0, 0, yaw * 0.4 * s(t, k))


# --- the animations ------------------------------------------------------------------------------

def a_idle(t):
    p = Pose()
    breathe(p, t, 1)
    relaxed_arms(p, t)
    # Weight shift: hips drift over one leg, the other knee relaxes.
    w = s(t, 1, 0.0)
    p.hips += Vector((0.012 * w, 0, -0.006 * abs(w)))
    p.add("Hips", 0, 2.0 * w, 2.0 * s(t, 1, 0.25))
    p.add("Spine", 0, -1.5 * w, 0)
    p.add("Chest", 0, -0.8 * w, -1.5 * s(t, 1, 0.25))
    p.sym("UpperLeg", -1.5, 0, 0)
    p.add("LeftUpperLeg", 0, -2 * w, 0)
    p.add("RightUpperLeg", 0, -2 * w, 0)
    p.add("LeftLowerLeg", 6 * max(0.0, -w))
    p.add("RightLowerLeg", 6 * max(0.0, w))
    p.add("LeftFoot", -3 * max(0.0, -w))
    p.add("RightFoot", -3 * max(0.0, w))
    # Looks around: left, right, a little nod.
    p.add("Head", 3 * s(t, 2, 0.1), 2 * s(t, 1, 0.4), 16 * s(t, 1, 0.15) * (0.6 + 0.4 * c(t, 2)))
    p.add("Neck", 0, 0, 6 * s(t, 1, 0.15))
    return p


def a_walk(t):
    p = Pose()
    walk_legs(p, t)
    walk_arms(p, t)
    p.add("Spine", 3.5)
    p.add("Head", -2 + 1.5 * c(t, 2, 0.1), 0, 2 * s(t, 1, 0.3))
    return p


def a_run(t):
    p = Pose()
    walk_legs(p, t, stride=36, knee=95, bob=0.035, sway=0.008, hip_turn=8)
    p.hips += Vector((0, 0, -0.04))
    for pre, ph in (("Left", 0.0), ("Right", 0.5)):
        tt = (t + ph) % 1.0
        sw = math.cos(TAU * tt)
        p.side(pre, "UpperArm", 38 * sw, ARM_DOWN - 6, 0)
        p.side(pre, "LowerArm", -85 - 15 * max(0.0, -sw), 0, 0)
    p.add("Spine", 9)
    p.add("Chest", 4)
    p.add("Head", -8)
    return p


def _carry_arms(p, t, breath=1.0):
    p.sym("UpperArm", -14 + 1.0 * breath * s(t, 1), ARM_DOWN + 6, 0)
    p.sym("LowerArm", -84, 0, 0)
    p.sym("Hand", 0, 0, 0)


def a_carry_walk(t):
    p = Pose()
    walk_legs(p, t, stride=19, knee=48, bob=0.02)
    _carry_arms(p, t)
    p.add("Spine", -3.5)
    p.add("Chest", -2)
    p.add("Head", 3, 0, 0)
    return p


def a_carry_idle(t):
    p = a_idle(t)
    for b in ("LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand"):
        p.r.pop(b, None)
    _carry_arms(p, t)
    p.add("Spine", -3)
    return p


def _shoulder_arms(p, t, walk=True):
    p.add("RightUpperArm", *mirror((-48, ARM_DOWN + 4, 0)))
    p.add("RightLowerArm", -142, 0, 0)
    p.add("RightHand", *mirror((0, 0, 0)))
    p.add("Chest", 0, -3, 0)
    if walk:
        walk_arms(p, t, amp=18, pre_list=("Left",))


def a_shoulder_walk(t):
    p = Pose()
    walk_legs(p, t, stride=20, knee=50, bob=0.02)
    _shoulder_arms(p, t)
    p.add("Spine", 4)
    p.add("Head", 0, 3, 0)
    return p


def a_shoulder_idle(t):
    p = a_idle(t)
    for b in ("RightUpperArm", "RightLowerArm", "RightHand"):
        p.r.pop(b, None)
    _shoulder_arms(p, t, walk=False)
    return p


def _baby_arms(p, t, right=True):
    # Left forearm cradles the bundle, the right hand supports it.
    p.add("LeftUpperArm", -22, ARM_DOWN + 16, 18)
    p.add("LeftLowerArm", -98, 0, 0)
    p.add("LeftHand", 0, 0, 30)
    if right:
        p.add("RightUpperArm", *mirror((-28, ARM_DOWN + 18, 14)))
        p.add("RightLowerArm", -78, 0, 0)
        p.add("RightHand", *mirror((0, 0, 30)))


def a_baby_walk(t):
    p = Pose()
    walk_legs(p, t, stride=19, knee=46, bob=0.014)
    _baby_arms(p, t, right=False)
    walk_arms(p, t, amp=14, pre_list=("Right",))
    p.add("Spine", -1)
    p.add("Head", 12, 0, 6)
    return p


def a_baby_idle(t):
    p = a_idle(t)
    for b in ("LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand"):
        p.r.pop(b, None)
    _baby_arms(p, t)
    # Gentle rocking, gazing at the baby.
    p.add("Spine", 0, 2.5 * s(t, 2), 0)
    p.add("Chest", 0, 1.5 * s(t, 2), 3 * s(t, 2))
    p.r["Head"] = (16, 0, 8 + 3 * s(t, 1))
    return p


def a_cane_walk(t):
    p = Pose()
    walk_legs(p, t, stride=14, knee=36, bob=0.01, sway=0.016, hip_turn=3)
    p.add("Spine", 6)
    p.add("Chest", 4)
    p.add("Head", -6)
    # Cane in the right hand, planted together with the left foot.
    sw = math.cos(TAU * t)
    p.add("RightUpperArm", *mirror((-16 - 8 * sw, ARM_DOWN - 4, 0)))
    p.add("RightLowerArm", -38 - 6 * sw, 0, 0)
    p.add("RightHand", *mirror((-20, 0, 0)))
    p.add("RightProp", 44 + 4 * sw, 0, 0)
    walk_arms(p, t, amp=8, elbow=22, pre_list=("Left",))
    return p


def a_cane_idle(t):
    p = a_idle(t)
    for b in ("RightUpperArm", "RightLowerArm", "RightHand"):
        p.r.pop(b, None)
    p.add("RightUpperArm", *mirror((-22, ARM_DOWN - 4, 0)))
    p.add("RightLowerArm", -40, 0, 0)
    p.add("RightHand", *mirror((-20, 0, 0)))
    p.add("RightProp", 50, 0, 0)
    p.add("Spine", 4)
    return p


def a_hoe(t):
    """Raise the hoe, chop it into the soil, pull it back."""
    p = Pose()
    up = ease(t / 0.45) if t < 0.45 else 1.0 - ease((t - 0.45) / 0.12)
    pull = bump(t, 0.75, 0.2)
    p.add("Spine", 14 - 8 * up + 10 * (1 - up) + 4 * pull)
    p.add("Chest", 4 - 6 * up)
    p.add("Hips", 6)
    p.hips += Vector((0, 0.03, -0.035 + 0.012 * up))
    p.add("LeftUpperLeg", -22, 0, 0)
    p.add("LeftLowerLeg", 18)
    p.add("RightUpperLeg", 10, 0, 0)
    p.add("RightLowerLeg", 14)
    p.add("RightFoot", -8)
    arm = -50 - 70 * up + 10 * pull
    p.add("RightUpperArm", *mirror((arm, ARM_DOWN + 4, 22)))
    p.add("RightLowerArm", -40 + 14 * up, 0, 0)
    p.add("LeftUpperArm", arm + 6, ARM_DOWN + 22, 16)
    p.add("LeftLowerArm", -30 + 10 * up, 0, 0)
    p.add("Head", 10 - 6 * up)
    return p


def _swing(t, wind=0.55, strike=0.68):
    if t < wind:
        return ease(t / wind)
    if t < strike:
        return 1.0 - ease((t - wind) / (strike - wind))
    return 0.0


def a_chop(t):
    """Axe: wind up over the right shoulder, swing across into the trunk."""
    p = Pose()
    k = _swing(t)
    rec = bump(t, 0.75, 0.08)
    p.hips += Vector((0, 0.02, -0.03))
    p.add("Hips", 0, 0, -8 * k + 6 * (1 - k))
    p.add("Spine", 8 - 4 * k, 0, -14 * k + 12 * (1 - k))
    p.add("Chest", 4, 0, -12 * k + 10 * (1 - k))
    p.add("LeftUpperLeg", -16)
    p.add("LeftLowerLeg", 14)
    p.add("RightUpperLeg", 10)
    p.add("RightLowerLeg", 10)
    p.add("RightUpperArm", *mirror((-60 - 70 * k + 4 * rec, ARM_DOWN - 10 * k, 30 - 20 * k)))
    p.add("RightLowerArm", -30 - 50 * k, 0, 0)
    p.add("LeftUpperArm", -60 - 60 * k, ARM_DOWN + 20, 20)
    p.add("LeftLowerArm", -40 - 40 * k, 0, 0)
    p.add("Head", 6, 0, 10 * k)
    return p


def a_pick(t):
    """Pickaxe: high overhead swing straight down."""
    p = Pose()
    k = _swing(t, 0.5, 0.62)
    p.hips += Vector((0, 0.025, -0.035 + 0.015 * k))
    p.add("Spine", 22 - 26 * k)
    p.add("Chest", 6 - 8 * k)
    p.add("LeftUpperLeg", -18)
    p.add("LeftLowerLeg", 18)
    p.add("RightUpperLeg", 12)
    p.add("RightLowerLeg", 12)
    arm = -40 - 120 * k
    p.add("RightUpperArm", *mirror((arm, ARM_DOWN + 6, 18)))
    p.add("RightLowerArm", -20 - 40 * k, 0, 0)
    p.add("LeftUpperArm", arm + 8, ARM_DOWN + 20, 18)
    p.add("LeftLowerArm", -20 - 30 * k, 0, 0)
    p.add("Head", 12 - 14 * k)
    return p


def a_hammer(t):
    """Short hammer blows at chest height, the other hand steadies the work."""
    p = Pose()
    k = (math.sin(TAU * t) * 0.5 + 0.5) ** 1.5
    hit = bump(t, 0.75, 0.06)
    p.hips += Vector((0, 0.015, -0.03))
    p.add("Spine", 14)
    p.add("Chest", 6)
    p.sym("UpperLeg", -8)
    p.sym("LowerLeg", 12)
    p.add("RightUpperArm", *mirror((-42 - 30 * k, ARM_DOWN + 8, 10)))
    p.add("RightLowerArm", -40 - 60 * k + 8 * hit, 0, 0)
    p.add("LeftUpperArm", -38, ARM_DOWN + 22, 12)
    p.add("LeftLowerArm", -55, 0, 0)
    p.add("Head", 18 + 2 * hit)
    return p


def a_sit(t):
    p = Pose()
    breathe(p, t)
    p.hips += Vector((0, 0.08, -0.37))
    p.add("Spine", -3)
    p.sym("UpperLeg", -86, 0, -3)
    p.sym("LowerLeg", 84)
    p.sym("Foot", 2)
    p.sym("UpperArm", -26, ARM_DOWN + 12, 10)
    p.sym("LowerArm", -44)
    look(p, t, yaw=18, pitch=4)
    p.add("Head", 0, 3 * s(t, 1, 0.6), 0)
    return p


def a_sit_talk(t):
    p = a_sit(t)
    g = bump(t, 0.3, 0.18)
    p.add("RightUpperArm", *mirror((-14 * g, -12 * g, 0)))
    p.add("RightLowerArm", -40 * g)
    p.add("Head", 4 * s(t, 3), 0, -10)
    return p


def a_sleep(t):
    p = Pose()
    p.hips += Vector((0, 0.0, -P_HIP + 0.13))
    p.add("Hips", -90)
    b = s(t, 1)
    p.add("Chest", -2.5 * b)
    p.add("Spine", 2)
    p.add("LeftUpperLeg", -6, 0, -4)
    p.add("RightUpperLeg", -14, 0, 6)
    p.add("RightLowerLeg", 20)
    p.sym("Foot", 30)
    p.sym("UpperArm", 0, ARM_DOWN - 6, 0)
    p.add("RightUpperArm", *mirror((-30, 14, 0)))
    p.add("RightLowerArm", -60)
    p.add("Head", -4, 0, 24)
    p.add("Neck", -4)
    return p


def a_dead(t):
    p = Pose()
    p.hips += Vector((0, 0.0, -P_HIP + 0.13))
    p.add("Hips", -90, 0, 6)
    p.add("LeftUpperLeg", -2, -10, -6)
    p.add("RightUpperLeg", -4, 12, 6)
    p.sym("Foot", 40)
    p.add("LeftUpperArm", 0, -6, 0)
    p.add("RightUpperArm", *mirror((-10, -14, 0)))
    p.sym("LowerArm", -10)
    p.add("Head", -6, 0, 32)
    return p


def a_pray(t):
    p = Pose()
    b = s(t, 1)
    p.hips += Vector((0, 0.05, -P_SHIN + 0.04))
    p.add("Hips", -6)
    p.sym("UpperLeg", -2)
    p.sym("LowerLeg", 92)
    p.sym("Foot", 40)
    p.add("Spine", 8 + 1.5 * b)
    p.add("Chest", 4 - 1.2 * b)
    p.sym("UpperArm", -34, ARM_DOWN + 26, 14)
    p.sym("LowerArm", -108)
    p.sym("Hand", 0, 0, 10)
    p.add("Head", 24 + 3 * s(t, 1, 0.2))
    p.add("Neck", 6)
    return p


def a_talk(t):
    p = Pose()
    breathe(p, t, 2)
    relaxed_arms(p, t, sway=0.5)
    # Two gestures per loop: right hand opens out, then the left points.
    g1 = bump(t, 0.22, 0.17)
    g2 = bump(t, 0.62, 0.15)
    shrug = bump(t, 0.86, 0.07)
    p.add("RightUpperArm", *mirror((-34 * g1, -22 * g1, 20 * g1)))
    p.add("RightLowerArm", -50 * g1 - 6 * s(t, 6) * g1)
    p.add("RightHand", *mirror((0, 0, -30 * g1)))
    p.add("LeftUpperArm", -40 * g2, -10 * g2, 0)
    p.add("LeftLowerArm", -30 * g2)
    p.sym("Shoulder", 0, 0, 0)
    p.add("LeftShoulder", 0, -8 * shrug, 0)
    p.add("RightShoulder", 0, 8 * shrug, 0)
    p.sym("UpperArm", -10 * shrug, -14 * shrug, 0)
    p.sym("LowerArm", -40 * shrug)
    w = s(t, 1, 0.1)
    p.hips += Vector((0.01 * w, 0, 0))
    p.add("Hips", 0, 1.5 * w, 3 * s(t, 1))
    p.sym("UpperLeg", -1.5)
    p.add("LeftLowerLeg", 5 * max(0.0, -w))
    p.add("RightLowerLeg", 5 * max(0.0, w))
    p.add("Head", 5 * s(t, 4, 0.2) * (0.5 + g1), 4 * s(t, 1, 0.3), -8 * g1 + 10 * g2 + 4 * s(t, 1))
    p.add("Chest", 0, 0, -6 * g1 + 6 * g2)
    return p


def a_eat(t):
    p = Pose()
    breathe(p, t, 1)
    relaxed_arms(p, t, sway=0.3)
    up = ease(t / 0.18) if t < 0.5 else 1.0 - ease((t - 0.5) / 0.2)
    up = max(0.0, min(1.0, up)) if t < 0.7 else 0.0
    chew = s(t, 8) * (1.0 if 0.2 < t < 0.85 else 0.0)
    p.r.pop("RightUpperArm", None)
    p.r.pop("RightLowerArm", None)
    p.add("RightUpperArm", *mirror((-28 - 24 * up, ARM_DOWN + 6 + 14 * up, 14 + 10 * up)))
    p.add("RightLowerArm", -80 - 52 * up, 0, 0)
    p.add("RightHand", *mirror((0, 0, 20)))
    p.add("RightProp", -20, 0, 0)
    p.add("Head", -6 * up + 2.5 * chew, 0, 4 * s(t, 1))
    return p


def a_play_skip(t):
    """Children: a bouncy skip with big arm swings."""
    p = Pose()
    walk_legs(p, t, stride=32, knee=80, bob=0.0, sway=0.01, hip_turn=8)
    hop = abs(math.sin(TAU * t))
    p.hips += Vector((0, 0, 0.055 * hop - 0.02))
    walk_arms(p, t, amp=48, elbow=30)
    p.sym("UpperArm", 0, -10, 0)
    p.add("Spine", 6)
    p.add("Head", -6 + 4 * c(t, 2), 0, 8 * s(t, 1))
    return p


def a_play_jump(t):
    """Children: jump on the spot with arms flung up."""
    p = Pose()
    crouch = bump(t, 0.1, 0.12) + bump(t, 0.9, 0.12)
    air = math.sin(math.pi * max(0.0, min(1.0, (t - 0.2) / 0.6)))
    p.hips += Vector((0, 0.0, -0.08 * crouch + 0.16 * air))
    p.sym("UpperLeg", -40 * crouch - 25 * air)
    p.sym("LowerLeg", 70 * crouch + 50 * air)
    p.sym("Foot", -22 * crouch + 25 * air)
    p.add("Spine", 14 * crouch - 6 * air)
    p.sym("UpperArm", 30 * crouch - 150 * air, ARM_DOWN - 30 * air, 0)
    p.sym("LowerArm", -20 - 20 * crouch)
    p.add("Head", 10 * crouch - 12 * air)
    return p


def a_wave(t):
    p = a_idle(t)
    for b in ("RightUpperArm", "RightLowerArm", "RightHand"):
        p.r.pop(b, None)
    up = ease(t / 0.15) * (1.0 - ease((t - 0.85) / 0.15))
    p.add("RightUpperArm", *mirror((-30 * up, ARM_DOWN - (ARM_DOWN + 105) * up, 0)))
    p.add("RightLowerArm", -(15 + 50 * up), 0, 0)
    p.add("RightLowerArm", 0, -28 * s(t, 5) * up, 0)
    p.add("RightHand", *mirror((0, 0, -20 * up)))
    p.add("Head", -6 * up, 6 * up, -10 * up)
    p.add("Chest", 0, 4 * up, 0)
    return p


# Proportion-dependent constants (set from the reference skeleton before building).
P_HIP = 0.84
P_SHIN = 0.37

# name -> (function, seconds, loops)
ANIMS = {
    "idle": (a_idle, 4.0, True),
    "walk": (a_walk, 1.0, True),
    "run": (a_run, 0.62, True),
    "carry_walk": (a_carry_walk, 1.1, True),
    "carry_idle": (a_carry_idle, 4.0, True),
    "shoulder_walk": (a_shoulder_walk, 1.1, True),
    "shoulder_idle": (a_shoulder_idle, 4.0, True),
    "baby_walk": (a_baby_walk, 1.1, True),
    "baby_idle": (a_baby_idle, 4.0, True),
    "cane_walk": (a_cane_walk, 1.3, True),
    "cane_idle": (a_cane_idle, 4.0, True),
    "hoe": (a_hoe, 1.6, True),
    "chop": (a_chop, 1.25, True),
    "pick": (a_pick, 1.25, True),
    "hammer": (a_hammer, 0.7, True),
    "sit": (a_sit, 5.0, True),
    "sit_talk": (a_sit_talk, 3.0, True),
    "sleep": (a_sleep, 4.5, True),
    "dead": (a_dead, 1.0, True),
    "pray": (a_pray, 4.0, True),
    "talk": (a_talk, 3.2, True),
    "eat": (a_eat, 3.0, True),
    "play_skip": (a_play_skip, 0.6, True),
    "play_jump": (a_play_jump, 0.8, True),
    "wave": (a_wave, 2.0, False),
}


# --- baking into Blender actions ------------------------------------------------------------------

def _rest_rot(arm_obj):
    return {b.name: b.matrix_local.to_3x3() for b in arm_obj.data.bones}


def _arm_v(name):
    """Rotation that brings the A-pose arm of this bone's side straight down."""
    import villager_lib as L
    a = math.radians(L.ARM_ANGLE)
    return Matrix.Rotation(a if name.startswith("Left") else -a, 3, "Y")


ARM_CHAIN = ("UpperArm", "LowerArm", "Hand", "Prop")


def pose_to_local(arm_obj, pose, rest=None):
    rest = rest or _rest_rot(arm_obj)
    out = {}
    names = set(pose.r.keys()) | {pre + b for pre in ("Left", "Right") for b in ARM_CHAIN}
    for name in names:
        x, y, z = pose.r.get(name, (0.0, 0.0, 0.0))
        R = rest[name]
        q_arm = Euler((math.radians(x), math.radians(y), math.radians(z)), "YXZ").to_matrix()
        if name.endswith("UpperArm"):
            q_arm = q_arm @ _arm_v(name)
        elif any(name.endswith(b) for b in ARM_CHAIN):
            v = _arm_v(name)
            q_arm = v.inverted() @ q_arm @ v
        local = R.inverted() @ q_arm @ R
        out[name] = local.to_quaternion()
    hips_local = rest["Hips"].inverted() @ pose.hips
    return out, hips_local


def apply_pose(arm_obj, pose):
    rots, hips = pose_to_local(arm_obj, pose)
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = rots.get(pb.name, Quaternion())
        pb.location = hips if pb.name == "Hips" else Vector()


def bake(arm_obj, names=None):
    """Creates one action per animation on arm_obj (every frame keyed)."""
    rest = _rest_rot(arm_obj)
    if arm_obj.animation_data is None:
        arm_obj.animation_data_create()
    actions = []
    for name, (fn, secs, loops) in ANIMS.items():
        if names and name not in names:
            continue
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        arm_obj.animation_data.action = act
        n = max(2, int(round(secs * FPS)))
        prev = {}
        for f in range(n + 1):
            t = (f / n) % 1.0 if loops else min(f / n, 1.0)
            pose = fn(t if loops else f / n)
            rots, hips = pose_to_local(arm_obj, pose, rest)
            for pb in arm_obj.pose.bones:
                pb.rotation_mode = "QUATERNION"
                q = rots.get(pb.name, Quaternion())
                # Keep quaternions in one hemisphere so interpolation takes the short way.
                if pb.name in prev and prev[pb.name].dot(q) < 0:
                    q = -q
                prev[pb.name] = q
                pb.rotation_quaternion = q
                pb.keyframe_insert("rotation_quaternion", frame=f + 1)
                if pb.name == "Hips":
                    pb.location = hips
                    pb.keyframe_insert("location", frame=f + 1)
        act.frame_range = (1, n + 1)
        actions.append(act)
    arm_obj.animation_data.action = None
    return actions
