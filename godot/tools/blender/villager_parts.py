"""Shared accessories, modelled on the reference skeleton (adult_m) and bound
rigidly to one bone each: hair, beards, hats and glasses to Head; hand tools
to RightProp; carried goods and the baby bundle to Chest.
"""

import math

from mathutils import Matrix, Vector

import villager_lib as L
from villager_lib import (SKIN, HAIR, HAT, HAT2, METAL, WOOD, STRAW, LINEN, STONE, DARKWOOD, BREAD, RED, GREEN,
                          ORANGE, BABYFACE, Part, Geo, loft, ellipsoid, lathe, box)
import villager_bodies as B

P = B.VARIANTS[B.REF][0]
HB = Vector((0, 0, P["head"]))
HC = HB + B.HEAD_C
R = B.HEAD_R
HEAD = {"HeadAcc": 1.0}
RPROP = {"RightProp": 1.0}
CHEST = {"Chest": 1.0}


def hdir(phi, theta):
    """Direction on the head: phi = azimuth (0 front, +90 the character's left), theta = elevation (deg)."""
    p, t = math.radians(phi), math.radians(theta)
    return Vector((math.cos(t) * math.sin(p), -math.cos(t) * math.cos(p), math.sin(t)))


def on_head(phi, theta, off):
    d = hdir(phi, theta)
    return HC + Vector((d.x * (R.x + off), d.y * (R.y + off), d.z * (R.z + off)))


def _interp(keys, x):
    keys = sorted(keys)
    if x <= keys[0][0]:
        return keys[0][1]
    for (x0, y0), (x1, y1) in zip(keys, keys[1:]):
        if x <= x1:
            t = (x - x0) / (x1 - x0)
            t = t * t * (3 - 2 * t)
            return y0 + (y1 - y0) * t
    return keys[-1][1]


def _noise(phi, theta, seed):
    a = math.radians(phi)
    b = math.radians(theta)
    return (math.sin(a * 5 + seed) * math.sin(b * 4 + seed * 1.7) + 0.6 * math.sin(a * 9 + b * 7 + seed * 2.3)) / 1.6


def shell(hairline, rows=6, cols=16, off=0.014, extra=None, noise=0.0, seed=1.0, fringe=0.0):
    """Cap over the head from the crown down to hairline(phi) (elevation in degrees)."""
    g = Geo()

    def o_at(phi, th):
        o = off + (extra(phi, th) if extra else 0.0)
        if noise:
            o += noise * (0.5 + 0.5 * _noise(phi, th, seed))
        return o

    pole = g.add_v(on_head(0, 90, o_at(0, 90)))
    grid = []
    for i in range(1, rows + 1):
        row = []
        for j in range(cols):
            phi = -180.0 + 360.0 * j / cols
            hl = hairline(abs(phi))
            if fringe and i == rows:
                hl += fringe * math.sin(math.radians(phi) * 11 + seed)
            th = 90.0 - (90.0 - hl) * i / rows
            row.append(g.add_v(on_head(phi, th, o_at(phi, th))))
        grid.append(row)
    for j in range(cols):
        j2 = (j + 1) % cols
        g.add_f((pole, grid[0][j2], grid[0][j]))
    for i in range(rows - 1):
        for j in range(cols):
            j2 = (j + 1) % cols
            g.add_f((grid[i][j], grid[i][j2], grid[i + 1][j2], grid[i + 1][j]))
    return g


def hl_keys(keys):
    return lambda phi: _interp(keys, phi)


def chain(points, radius, segs=6, rings=4, squash=1.0):
    """Beads along a path (braids, curls in a row)."""
    g = Geo()
    for k, p in enumerate(points):
        r = radius(k) if callable(radius) else radius
        g.merge(ellipsoid(p, (r, r * squash, r * 1.15), segs=segs, rings=rings))
    return g


def curls(hairline, n, size, off, seed=3.0, max_theta=90.0):
    g = Geo()
    ga = math.pi * (3 - math.sqrt(5))
    for i in range(n * 3):
        z = 1 - (i + 0.5) / (n * 3)
        th = math.degrees(math.asin(z))
        phi = math.degrees((i * ga) % (2 * math.pi)) - 180.0
        if th < hairline(abs(phi)) + 6 or th > max_theta:
            continue
        s = size * (0.85 + 0.3 * (0.5 + 0.5 * math.sin(i * 12.9898 + seed)))
        g.merge(ellipsoid(on_head(phi, th, off), (s, s, s), segs=6, rings=4))
        if len(g.v) > n * 30:
            break
    return g


# --- hair ---------------------------------------------------------------------------------

SHORT = hl_keys([(0, 26), (40, 22), (62, 2), (80, -6), (95, 10), (120, -18), (180, -38)])
BOB = hl_keys([(0, 20), (35, 14), (60, -18), (90, -34), (180, -48)])
PULLED = hl_keys([(0, 33), (40, 26), (65, 6), (90, 8), (120, -14), (180, -36)])
HIGH = hl_keys([(0, 36), (40, 30), (70, 14), (95, 14), (130, -6), (180, -28)])



def _key(v):
    return (round(v.x, 5), round(v.y, 5), round(v.z, 5))


def locks(hl, q, rows=2, cols=18, over=6.0, off0=0.017, off1=0.03, width=0.07, seed=1.0, lift=0.0,
          drape=0.0, drift=7.0, part_phi=None):
    """Layered strand cards (locks) over the scalp: each a tapering ribbon from a
    root near the crown down past the hairline, its UV running root (v 0) to tip
    (v 1) over the strand texture. Returns a Part with per-vertex UVs."""
    g = Geo()
    uv = {}
    if q >= 1:
        cols = max(8, cols * 2 // 3)
        rows = max(1, rows - 1)
    segs = 5 if q == 0 else 3
    rnd = lambda k: (math.sin(k * 12.9898 + seed * 78.233) * 43758.5453) % 1.0
    n = 0
    for r in range(rows):
        th_root = 84.0 - r * (60.0 / max(rows, 1)) * 0.55
        for j in range(cols):
            n += 1
            phi = -180.0 + 360.0 * (j + 0.5 * (r % 2) + 0.35 * (rnd(n) - 0.5)) / cols
            if part_phi is not None and abs(phi - part_phi) < 6:
                phi += 6 * (1 if phi >= part_phi else -1)
            end = hl(abs(phi)) - over * (0.6 + 0.8 * rnd(n + 7))
            sway = drift * (1 if phi >= (part_phi or 0.0) else -1) * (0.5 + rnd(n + 3))
            pts = []
            for k in range(segs + 1):
                t = k / segs
                th = th_root + (end - th_root) * t
                pts.append(on_head(phi + sway * t, th, off0 + (off1 - off0) * t + lift * t * t))
            if drape > 0.0 and abs(phi) > 95:
                last = pts[-1]
                outward = Vector((last.x - HC.x, last.y - HC.y, 0)).normalized()
                for k in range(1, 4):
                    pts.append(last + Vector((0, 0, -drape * k / 3)) + outward * 0.012 * k)
            w0 = width * (0.8 + 0.4 * rnd(n + 11))
            rows_v = []
            m = len(pts)
            for k, p in enumerate(pts):
                t = k / (m - 1)
                tan = (pts[min(m - 1, k + 1)] - pts[max(0, k - 1)]).normalized()
                nrm = (p - HC).normalized()
                side = nrm.cross(tan).normalized()
                hw = w0 * 0.5 * (1.0 - 0.45 * t)
                a = g.add_v(p - side * hw)
                b = g.add_v(p + side * hw)
                # glTF flips V on export: store 1 - v so the game sees v = 0 at the root.
                uv[_key(g.v[a])] = (0.0, 1.0 - t)
                uv[_key(g.v[b])] = (1.0, 1.0 - t)
                rows_v.append((a, b))
            for k in range(m - 1):
                a0, b0 = rows_v[k]
                a1, b1 = rows_v[k + 1]
                g.add_f((a0, b0, b1, a1))
    return Part("locks", g, HAIR, HEAD, subdiv=0, recalc=False, uv=lambda cen, v, uv=uv: uv.get(_key(v), (0.5, 0.5)))


def hair_short(q, messy=0.0, seed=1.0):
    g = shell(SHORT, rows=6 if q == 0 else 4, cols=16 if q == 0 else 10, off=0.016,
              extra=lambda p, t: 0.012 * max(0.0, math.sin(math.radians(t))), noise=0.012 + messy, seed=seed, fringe=4.0 + messy * 200)
    return [Part("hair", g, HAIR, HEAD, subdiv=0, solidify=0.012),
            locks(SHORT, q, rows=2, cols=20, over=5.0 + messy * 300, seed=seed, lift=messy * 0.8, part_phi=25.0)]


def hair_bob(q, seed=2.0):
    g = shell(BOB, rows=7 if q == 0 else 4, cols=18 if q == 0 else 10, off=0.018,
              extra=lambda p, t: 0.03 * max(0.0, -math.sin(math.radians(t))) + 0.008, noise=0.016, seed=seed, fringe=5.0)
    return [Part("hair", g, HAIR, HEAD, subdiv=0, solidify=0.014),
            locks(BOB, q, rows=3, cols=22, over=7.0, off0=0.02, off1=0.04, width=0.075, seed=seed, part_phi=-20.0)]


def hair_pulled(q, seed=3.0, hl=PULLED):
    g = shell(hl, rows=6 if q == 0 else 4, cols=16 if q == 0 else 10, off=0.012, noise=0.006, seed=seed, fringe=2.0)
    return [Part("hair", g, HAIR, HEAD, subdiv=0, solidify=0.012),
            locks(hl, q, rows=2, cols=22, over=2.0, off0=0.014, off1=0.02, width=0.06, seed=seed, drift=4.0, part_phi=0.0)]


def hair_long(q):
    parts = hair_bob(q, seed=4.0)
    parts.append(locks(BOB, q, rows=1, cols=16, over=4.0, off0=0.03, off1=0.05, width=0.08, seed=9.0, drape=0.26, part_phi=-20.0))
    # Drape down the back.
    path = [on_head(180, -10, 0.02), on_head(180, -40, 0.03), HC + Vector((0, R.y * 0.9, -0.24)),
            HC + Vector((0, R.y * 0.8 + 0.02, -0.36))]
    frames = [(Vector((1, 0, 0)), Vector((0, 1, 0)))] * 4
    rings = [(path[0], 0.115, 0.04), (path[1], 0.125, 0.045), (path[2], 0.12, 0.04), (path[3], 0.09, 0.025)]
    g = loft(rings, 8 if q == 0 else 6, frames=frames)
    parts.append(Part("drape", g, HAIR, HEAD, subdiv=1 if q == 0 else 0))
    return parts


def hair_bun(q, low=False):
    parts = hair_pulled(q, hl=PULLED if not low else hl_keys([(0, 30), (40, 24), (65, 4), (90, 6), (120, -18), (180, -42)]))
    c = on_head(180, -18, 0.035) if low else on_head(180, 38, 0.04)
    parts.append(Part("bun", ellipsoid(c, (0.06, 0.052, 0.055), segs=8, rings=6), HAIR, HEAD, subdiv=1 if q == 0 else 0))
    return parts


def hair_ponytail(q, high=False):
    parts = hair_pulled(q, hl=HIGH if high else PULLED)
    t0 = on_head(180, 42 if high else 5, 0.02)
    pts = [t0, t0 + Vector((0, 0.06, -0.06)), t0 + Vector((0, 0.075, -0.15)), t0 + Vector((0, 0.065, -0.24))]
    g = loft([(pts[0], 0.032, 0.032), (pts[1], 0.042, 0.04), (pts[2], 0.036, 0.034), (pts[3], 0.014, 0.014)], 7 if q == 0 else 5)
    parts.append(Part("tail", g, HAIR, HEAD, subdiv=1 if q == 0 else 0))
    parts.append(Part("tie", ellipsoid(t0 + Vector((0, 0.012, -0.012)), (0.026, 0.02, 0.026), segs=6, rings=4), HAT2, HEAD, subdiv=0))
    return parts


def hair_braids(q, two=True, ribbon=True):
    parts = hair_pulled(q, seed=5.0)
    sides = (1, -1) if two else (1,)
    for sx in sides:
        start = on_head(sx * 105, -10, 0.02)
        pts = []
        n = 7 if q == 0 else 4
        for k in range(n):
            t = k / (n - 1)
            pts.append(start + Vector((sx * 0.02 * t, -0.07 * t, -0.28 * t)))
        parts.append(Part("braid", chain(pts, lambda k: 0.03 - 0.008 * k / n), HAIR, HEAD, subdiv=0))
        if ribbon:
            e = pts[-1] + Vector((0, 0, -0.01))
            parts.append(Part("ribbon", ellipsoid(e, (0.03, 0.012, 0.02), segs=6, rings=4), RED, HEAD, subdiv=0))
    return parts


def hair_crown(q):
    parts = hair_pulled(q, seed=6.0)
    pts = []
    n = 16 if q == 0 else 10
    for k in range(n):
        phi = -180 + 360 * k / n
        pts.append(on_head(phi, 34 + 8 * math.cos(math.radians(phi)), 0.03))
    parts.append(Part("crown", chain(pts, 0.026, squash=0.8), HAIR, HEAD, subdiv=0))
    return parts


def hair_curly(q, size=0.032, off=0.03, hl=SHORT, n=40, seed=7.0):
    parts = [Part("hair", shell(hl, rows=5 if q == 0 else 4, cols=14 if q == 0 else 10, off=off * 0.6, noise=0.01, seed=seed),
                  HAIR, HEAD, subdiv=1 if q == 0 else 0, solidify=0.012)]
    if q == 0:
        parts.append(Part("curls", curls(hl, n, size, off * 0.75, seed=seed), HAIR, HEAD, subdiv=0))
    return parts


def hair_side(q):
    keys = hl_keys([(0, 90), (55, 90), (70, 8), (100, -4), (140, -26), (180, -34)])
    top = hl_keys([(0, 90), (55, 90), (70, 32), (110, 28), (180, 22)])
    g = Geo()
    cols = 14 if q == 0 else 9
    rows = 3
    idx = []
    for i in range(rows + 1):
        row = []
        for j in range(cols + 1):
            phi = 65 + (360 - 130) * j / cols
            pa = phi if phi <= 180 else 360 - phi
            t0, t1 = top(pa), keys(pa)
            th = t0 + (t1 - t0) * i / rows
            row.append(g.add_v(on_head(phi, th, 0.016 + 0.006 * math.sin(i * 1.3 + j))))
        idx.append(row)
    for i in range(rows):
        for j in range(cols):
            g.add_f((idx[i][j], idx[i][j + 1], idx[i + 1][j + 1], idx[i + 1][j]))
    return [Part("hair", g, HAIR, HEAD, subdiv=1 if q == 0 else 0, solidify=0.014, recalc=False)]


HAIR_STYLES = {
    "short": lambda q: hair_short(q),
    "messy": lambda q: hair_short(q, messy=0.018, seed=3.3),
    "swept": lambda q: hair_pulled(q, seed=8.0, hl=hl_keys([(0, 38), (40, 30), (62, 4), (80, -4), (95, 10), (120, -18), (180, -38)])),
    "bob": lambda q: hair_bob(q),
    "long": lambda q: hair_long(q),
    "bun": lambda q: hair_bun(q),
    "low_bun": lambda q: hair_bun(q, low=True),
    "ponytail": lambda q: hair_ponytail(q),
    "high_ponytail": lambda q: hair_ponytail(q, high=True),
    "braids": lambda q: hair_braids(q),
    "braid": lambda q: hair_braids(q, two=False, ribbon=False),
    "crown": lambda q: hair_crown(q),
    "curly": lambda q: hair_curly(q),
    "puffy": lambda q: hair_curly(q, size=0.04, off=0.05, hl=BOB, n=48, seed=9.0),
    "side": lambda q: hair_side(q),
}


# --- beards and face accessories -------------------------------------------------------------

def beard(q, kind):
    parts = []
    if kind in ("full", "short", "stubble"):
        off = {"full": 0.03, "short": 0.012, "stubble": 0.003}[kind]
        cols = 12 if q == 0 else 8
        rows = 4 if q == 0 else 3
        g = Geo()
        idx = []
        top = hl_keys([(0, -36), (20, -30), (40, -16), (70, -4), (95, 6)])
        for i in range(rows + 1):
            row = []
            for j in range(cols + 1):
                phi = -95 + 190 * j / cols
                t0 = top(abs(phi))
                t1 = -72 if kind == "full" else -62
                th = t0 + (t1 - t0) * i / rows
                o = off * (0.35 + 0.65 * i / rows) + (0.025 * (i / rows) ** 2 if kind == "full" else 0.0)
                row.append(g.add_v(on_head(phi, th, o)))
            idx.append(row)
        for i in range(rows):
            for j in range(cols):
                g.add_f((idx[i][j], idx[i + 1][j], idx[i + 1][j + 1], idx[i][j + 1]))
        parts.append(Part("beard", g, HAIR, HEAD, subdiv=1 if q == 0 else 0, solidify=0.01, recalc=False))
    if kind in ("full", "short", "moustache", "long_moustache"):
        pts = []
        droop = kind == "long_moustache"
        n = 7
        for k in range(n):
            t = -1 + 2 * k / (n - 1)
            phi = t * (30 if droop else 24)
            th = -21.5 - (abs(t) ** 2) * (16 if droop else 6)
            pts.append(on_head(phi, th, 0.012 + 0.006 * (1 - abs(t))))
        r = (lambda k: 0.015 + 0.007 * (1 - abs(-1 + 2 * k / (n - 1)))) if kind != "short" else 0.011
        parts.append(Part("moustache", chain(pts, r, squash=0.8), HAIR, HEAD, subdiv=0))
    return parts


def glasses(q):
    g = Geo()
    for sx in (1, -1):
        c = HC + Vector((sx * 0.046, -R.y - 0.014, -0.012))
        ring = []
        n = 10
        for k in range(n):
            a = 2 * math.pi * k / n
            ring.append((c + Vector((math.cos(a) * 0.03, 0, math.sin(a) * 0.027)), 0.0045, 0.0045))
        ring.append(ring[0])
        g.merge(loft(ring, 4, cap0=False, cap1=False))
        arm = [(c + Vector((sx * 0.03, 0, 0.005)), 0.004, 0.004), (c + Vector((sx * 0.075, 0.1, 0.008)), 0.004, 0.004)]
        g.merge(loft(arm, 4))
    bridge = [(HC + Vector((-0.016, -R.y - 0.016, -0.006)), 0.004, 0.004), (HC + Vector((0.016, -R.y - 0.016, -0.006)), 0.004, 0.004)]
    g.merge(loft(bridge, 4))
    return [Part("glasses", g, METAL, HEAD, subdiv=0)]


BEARDS = {
    "full": lambda q: beard(q, "full"),
    "short": lambda q: beard(q, "short"),
    "stubble": lambda q: beard(q, "stubble"),
    "moustache": lambda q: beard(q, "moustache"),
    "long_moustache": lambda q: beard(q, "long_moustache"),
    "glasses": glasses,
}


# --- hats -------------------------------------------------------------------------------------

def _tilt(g, deg, pivot=None):
    pivot = pivot or HC
    m = Matrix.Translation(pivot) @ Matrix.Rotation(math.radians(deg), 4, "X") @ Matrix.Translation(-pivot)
    return g.transform(m)


def hat_straw(q):
    zb = HC.z + 0.075
    segs = 18 if q == 0 else 12
    brim = lathe([(zb - 0.035, 0.27), (zb - 0.012, 0.22), (zb, 0.15), (zb + 0.004, 0.128)], segs,
                 shape=lambda i, a: 1.0 + (0.03 * math.sin(a * 5) if i == 0 else 0.0))
    crown = lathe([(zb - 0.005, 0.138), (zb + 0.06, 0.13), (zb + 0.1, 0.112), (zb + 0.118, 0.06)], segs, cap_top=True)
    for g in (brim, crown):
        _tilt(g, -8)

    def z(c, n):
        return HAT2 if (c - HC).z < 0.105 and abs((c - HC).z - 0.095) < 0.02 and (c.x ** 2 + (c.y - HC.y) ** 2) < 0.15 ** 2 else HAT
    return [Part("brim", brim, HAT, HEAD, subdiv=1 if q == 0 else 0, solidify=0.01, recalc=False),
            Part("crown", crown, z, HEAD, subdiv=0)]


def hat_cap(q):
    keys = hl_keys([(0, 22), (60, 12), (100, 4), (180, -8)])
    g = shell(keys, rows=4, cols=16 if q == 0 else 10, off=0.026, extra=lambda p, t: 0.02 * max(0.0, math.sin(math.radians(t)) - 0.5), noise=0.0)
    parts = [Part("cap", g, HAT, HEAD, subdiv=1 if q == 0 else 0, solidify=0.01)]
    vis = Geo()
    idx = []
    for i in range(2):
        row = []
        for j in range(7):
            phi = -40 + 80 * j / 6
            base = on_head(phi, 22, 0.03)
            d = hdir(phi, 0)
            row.append(vis.add_v(base + Vector((d.x, d.y, 0)) * (0.06 * i) + Vector((0, 0, -0.012 * i))))
        idx.append(row)
    for j in range(6):
        vis.add_f((idx[0][j], idx[0][j + 1], idx[1][j + 1], idx[1][j]))
    parts.append(Part("visor", vis, HAT2, HEAD, subdiv=0, solidify=0.008, recalc=False))
    return parts


def hat_hood(q):
    keys = hl_keys([(0, 42), (40, 30), (58, -30), (80, -62), (180, -64)])
    g = shell(keys, rows=6 if q == 0 else 4, cols=18 if q == 0 else 10, off=0.035,
              extra=lambda p, t: 0.02 * max(0.0, -math.sin(math.radians(t))) * min(1.0, abs(p) / 90.0) + (0.03 if abs(p) > 150 and t > 20 else 0.0))
    parts = [Part("hood", g, HAT, HEAD, subdiv=1 if q == 0 else 0, solidify=0.012)]
    col = lathe([(HB.z - 0.045, 0.2), (HB.z - 0.01, 0.165), (HB.z + 0.03, 0.12)], 14 if q == 0 else 10, squash=0.85)
    parts.append(Part("cowl", col, HAT, {"HeadAcc": 0.35, "Neck": 0.65}, subdiv=0, solidify=0.01, recalc=False))
    return parts


def hat_scarf(q):
    keys = hl_keys([(0, 34), (40, 26), (62, -6), (90, -30), (180, -52)])
    g = shell(keys, rows=6 if q == 0 else 4, cols=16 if q == 0 else 10, off=0.026,
              extra=lambda p, t: 0.012 * max(0.0, -math.sin(math.radians(t))), noise=0.004, seed=2.0)
    parts = [Part("scarf", g, HAT, HEAD, subdiv=1 if q == 0 else 0, solidify=0.01)]
    k = on_head(180, -34, 0.045)
    parts.append(Part("knot", ellipsoid(k, (0.035, 0.03, 0.03), segs=6, rings=4), HAT, HEAD, subdiv=0))
    tail = loft([(k + Vector((0, 0.01, -0.01)), 0.03, 0.008), (k + Vector((0.01, 0.03, -0.1)), 0.036, 0.007),
                 (k + Vector((0.015, 0.035, -0.15)), 0.004, 0.004)], 6, frames=[(Vector((1, 0, 0)), Vector((0, 1, 0)))] * 3)
    parts.append(Part("tail", tail, HAT, HEAD, subdiv=0))
    return parts


def hat_wrap(q):
    g = ellipsoid(HC + Vector((0, 0.012, 0.06)), (R.x + 0.035, R.y + 0.04, R.z * 0.82), segs=14 if q == 0 else 10, rings=8 if q == 0 else 6,
                  fn=lambda d: (1.0 + 0.05 * math.sin(math.atan2(d.y, d.x) * 2 + d.z * 6)) if d.z > -0.2 else 0.9)
    # Keep the forehead and face clear.
    g.v = [v if not (v.y < HC.y - 0.06 and v.z < HC.z + 0.05) else Vector((v.x, v.y, max(v.z, HC.z + 0.05))) for v in g.v]
    return [Part("wrap", g, HAT, HEAD, subdiv=1 if q == 0 else 0)]


def hat_coif(q):
    keys = hl_keys([(0, 40), (40, 32), (62, -10), (85, -42), (180, -42)])
    g = shell(keys, rows=5 if q == 0 else 4, cols=16 if q == 0 else 10, off=0.02,
              extra=lambda p, t: 0.02 if abs(p) > 120 else 0.0)
    return [Part("coif", g, HAT, HEAD, subdiv=1 if q == 0 else 0, solidify=0.008)]


def hat_toque(q):
    z0 = HC.z + 0.06
    segs = 14 if q == 0 else 10
    band = lathe([(z0 - 0.01, 0.142), (z0 + 0.04, 0.142)], segs)
    body = lathe([(z0 + 0.035, 0.14), (z0 + 0.14, 0.158), (z0 + 0.2, 0.17)], segs)
    top = ellipsoid(Vector((0, HC.y, z0 + 0.215)), (0.18, 0.18, 0.07), segs=segs, rings=6)
    for g in (band, body, top):
        _tilt(g, -6)
    return [Part("band", band, HAT2, HEAD, subdiv=0, recalc=False), Part("body", body, HAT, HEAD, subdiv=0, recalc=False),
            Part("top", top, HAT, HEAD, subdiv=1 if q == 0 else 0)]


def hat_headband(q):
    n = 20 if q == 0 else 12
    pts = []
    for k in range(n + 1):
        phi = -180 + 360 * k / n
        pts.append((on_head(phi, 36 + 10 * math.cos(math.radians(phi)), 0.05), 0.012, 0.016))
    g = loft(pts, 5, cap0=False, cap1=False)
    return [Part("band", g, HAT, HEAD, subdiv=0)]


HATS = {
    "straw": hat_straw,
    "cap": hat_cap,
    "hood": hat_hood,
    "scarf": hat_scarf,
    "wrap": hat_wrap,
    "coif": hat_coif,
    "toque": hat_toque,
    "headband": hat_headband,
}


# --- props ------------------------------------------------------------------------------------

def _prop_matrix():
    """Grip space -> armature space for RightProp (x: bone X, y: along the hand, z: bone Z = thumb side)."""
    pts = L.rig_points(P)
    h, t, _ = pts["RightProp"]
    y = (t - h).normalized()
    z_ref = Vector((0, -1, 0))
    x = y.cross(z_ref).normalized()
    z = x.cross(y).normalized()
    m = Matrix((x, y, z)).transposed().to_4x4()
    m.translation = h
    return m


def _grip(g):
    return g.transform(_prop_matrix())


def _handle(y0, y1, r=0.017, segs=6):
    """Handle along +y (toward the fingers): tools point where the fingers point."""
    return loft([((0, y0, 0), r, r), ((0, y1, 0), r, r)], segs)


def prop_hoe():
    g = _handle(-0.3, 1.05)
    blade = box((0, 1.04, -0.07), (0.06, 0.008, 0.075))
    return [Part("handle", _grip(g), WOOD, RPROP, subdiv=0), Part("blade", _grip(blade), METAL, RPROP, subdiv=0)]


def prop_axe():
    g = _handle(-0.08, 0.66, r=0.018)
    # Wedge: thick at the eye, sharp edge toward -z (the leading side of a downswing).
    head = loft([((0, 0.6, 0.025), 0.022, 0.045), ((0, 0.6, -0.04), 0.013, 0.058), ((0, 0.6, -0.11), 0.004, 0.085)], 4,
                frames=[(Vector((1, 0, 0)), Vector((0, 1, 0)))] * 3)
    return [Part("handle", _grip(g), WOOD, RPROP, subdiv=0), Part("head", _grip(head), METAL, RPROP, subdiv=0)]


def prop_pick():
    g = _handle(-0.08, 0.7, r=0.018)
    head = loft([((0, 0.64, -0.2), 0.008, 0.008), ((0, 0.67, -0.1), 0.02, 0.022), ((0, 0.685, 0.0), 0.026, 0.028),
                 ((0, 0.67, 0.1), 0.02, 0.022), ((0, 0.64, 0.2), 0.008, 0.008)], 6)
    return [Part("handle", _grip(g), WOOD, RPROP, subdiv=0), Part("head", _grip(head), METAL, RPROP, subdiv=0)]


def prop_hammer():
    g = _handle(-0.05, 0.27, r=0.014)
    head = box((0, 0.26, -0.015), (0.026, 0.026, 0.06))
    return [Part("handle", _grip(g), WOOD, RPROP, subdiv=0), Part("head", _grip(head), METAL, RPROP, subdiv=0)]


def prop_cane():
    g = loft([((0, 0.92, 0.0), 0.014, 0.014), ((0, -0.03, 0.0), 0.016, 0.016), ((0, -0.07, 0.03), 0.017, 0.017),
              ((0, -0.06, 0.08), 0.016, 0.016)], 6)
    return [Part("cane", _grip(g), DARKWOOD, RPROP, subdiv=0)]


def prop_bread():
    g = ellipsoid((0.0, 0.03, 0.02), (0.045, 0.04, 0.075), segs=8, rings=5)
    return [Part("bread", _grip(g), BREAD, RPROP, subdiv=0)]


def prop_basket():
    g = lathe([(-0.2, 0.09), (-0.14, 0.13), (-0.06, 0.15)], 10, cap_bottom=True)
    g.v = [Vector((v.x, -v.z, v.y)) for v in g.v]
    pts = []
    for k in range(9):
        a = math.pi * k / 8
        pts.append(((math.cos(a) * 0.14, 0.06 - math.sin(a) * 0.08, 0), 0.008, 0.008))
    handle = loft(pts, 4)
    fruit = Geo()
    for c in (((0.04, 0.07, 0.03), (-0.05, 0.08, -0.02), (0.0, 0.075, -0.06))):
        fruit.merge(ellipsoid(c, (0.04, 0.04, 0.04), segs=6, rings=4))
    return [Part("basket", _grip(g), STRAW, RPROP, subdiv=0, recalc=False), Part("handle", _grip(handle), STRAW, RPROP, subdiv=0),
            Part("fruit", _grip(fruit), RED, RPROP, subdiv=0)]


def _chest_front(dy=0.0, dz=0.0):
    return Vector((0, -(P["d_chest"] + P["chest_fwd"]) - 0.17 + dy, P["chest"] + 0.0 + dz))


def prop_crate():
    c = _chest_front(-0.02, -0.06)
    g = box(c, (0.19, 0.14, 0.13))
    bands = Geo()
    for dz in (-0.08, 0.08):
        bands.merge(box(c + Vector((0, 0, dz)), (0.195, 0.145, 0.018)))
    goods = Geo()
    for k in range(3):
        goods.merge(ellipsoid(c + Vector((-0.1 + 0.1 * k, 0.0, 0.14)), (0.045, 0.045, 0.04), segs=6, rings=4))
    return [Part("crate", g, WOOD, CHEST, subdiv=0, smooth=False), Part("bands", bands, DARKWOOD, CHEST, subdiv=0, smooth=False),
            Part("goods", goods, ORANGE, CHEST, subdiv=0)]


def prop_sack():
    c = _chest_front(-0.03, -0.04)
    g = ellipsoid(c, (0.16, 0.12, 0.17), segs=10, rings=6, fn=lambda d: 1.0 - 0.15 * max(0.0, d.z) ** 2)
    tie = ellipsoid(c + Vector((0, 0, 0.17)), (0.05, 0.04, 0.035), segs=6, rings=4)
    return [Part("sack", g, LINEN, CHEST, subdiv=1), Part("tie", tie, STRAW, CHEST, subdiv=0)]


def prop_stone():
    c = _chest_front(-0.02, -0.07)
    g = box(c, (0.16, 0.12, 0.11))
    return [Part("stone", g, STONE, CHEST, subdiv=1)]


def prop_logs():
    parts = []
    base = Vector((-P["sh_x"] + 0.04, 0.0, P["shoulder"] + 0.075))
    for k, (dx, dz) in enumerate(((0.0, 0.0), (0.075, 0.025), (0.035, 0.085))):
        c = base + Vector((dx, 0.0, dz))
        g = loft([(c + Vector((0, -0.6, 0)), 0.045, 0.045), (c + Vector((0, 0.6, 0)), 0.042, 0.042)], 7)
        parts.append(Part("log%d" % k, g, WOOD, CHEST, subdiv=0))
        for e in (-0.6, 0.6):
            parts.append(Part("end%d" % k, ellipsoid(c + Vector((0, e, 0)), (0.04, 0.006, 0.04), segs=7, rings=3), STRAW, CHEST, subdiv=0))
    return parts


def prop_sack_shoulder():
    c = Vector((-P["sh_x"] + 0.02, 0.02, P["shoulder"] + 0.1))
    g = ellipsoid(c, (0.13, 0.2, 0.11), segs=10, rings=6)
    return [Part("sack", g, LINEN, CHEST, subdiv=1)]


def prop_baby():
    # Swaddled baby cradled on the left forearm, head toward the left elbow.
    c = _chest_front(0.05, -0.1) + Vector((0.03, 0, 0))
    body = ellipsoid(c, (0.15, 0.085, 0.085), segs=10, rings=6)
    head_c = c + Vector((0.15, -0.01, 0.045))
    head = ellipsoid(head_c, (0.065, 0.062, 0.065), segs=10, rings=7)

    def uv(cen, v):
        if cen.y < head_c.y - 0.02:
            return (0.5 + (v.x - head_c.x) / 0.13, 0.5 + (v.z - head_c.z) / 0.13)
        return None
    hood = ellipsoid(head_c + Vector((0.012, 0.01, 0.01)), (0.075, 0.07, 0.075), segs=10, rings=6)
    hood.f = [f for f in hood.f if sum(hood.v[i].y for i in f) / len(f) > head_c.y - 0.03]
    return [Part("bundle", body, LINEN, CHEST, subdiv=1), Part("head", head, BABYFACE, CHEST, subdiv=0, uv=uv),
            Part("hood", hood, LINEN, CHEST, subdiv=0, recalc=False)]


PROPS = {
    "hoe": prop_hoe, "axe": prop_axe, "pick": prop_pick, "hammer": prop_hammer, "cane": prop_cane,
    "bread": prop_bread, "basket": prop_basket,
    "crate": prop_crate, "sack": prop_sack, "stone": prop_stone, "logs": prop_logs, "sack_shoulder": prop_sack_shoulder,
    "baby": prop_baby,
}
