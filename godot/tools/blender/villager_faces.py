"""Paints the villager face atlas (eyes, brows, mouth, cheeks) with numpy.

4x4 cells: faces 0..7 with open eyes, 8..15 the same faces with closed eyes
(blinking, sleeping, praying). A cell maps FACE_SPAN metres of the head front
(see villager_bodies.py): u = 0.5 + x / span, v = 0.5 - z / span (image rows
top-down, z relative to the head centre).
"""

import math

import numpy as np

CELL = 256
GRID = 4
SPAN = 0.30

# face id -> features
FACES = [
    dict(name="woman", eye=1.15, lash=True, brow=0.7, smile=0.9, blush=0.5),
    dict(name="woman_freckled", eye=1.22, lash=True, brow=0.65, smile=1.0, blush=0.55, freckles=True),
    dict(name="man", eye=1.06, brow=1.25, smile=0.7, blush=0.25),
    dict(name="man_grin", eye=1.08, brow=1.05, smile=1.15, blush=0.3, open_mouth=True),
    dict(name="old_woman", eye=1.0, lash=True, brow=0.6, smile=0.9, blush=0.4, wrinkles=True),
    dict(name="old_man", eye=0.98, brow=1.5, smile=0.75, blush=0.3, wrinkles=True),
    dict(name="child", eye=1.32, brow=0.6, smile=1.1, blush=0.6, freckles=True, open_mouth=True),
    dict(name="baby", eye=1.36, brow=0.3, smile=0.6, blush=0.7),
]

INK = np.array([0.16, 0.09, 0.06])
BROW = np.array([0.26, 0.16, 0.1])
LIP = np.array([0.62, 0.27, 0.24])
BLUSH = np.array([0.95, 0.45, 0.42])


def _grid():
    y, x = np.mgrid[0:CELL, 0:CELL].astype(np.float64)
    # head-space metres
    hx = ((x + 0.5) / CELL - 0.5) * SPAN
    hz = (0.5 - (y + 0.5) / CELL) * SPAN
    return hx, hz


def _cov(d, px=SPAN / CELL):
    """Coverage from a signed distance (metres): 1 inside, AA edge."""
    return np.clip(0.5 - d / px, 0.0, 1.0)


def _ellipse(hx, hz, cx, cz, rx, rz):
    k = np.sqrt(((hx - cx) / rx) ** 2 + ((hz - cz) / rz) ** 2)
    return (k - 1.0) * min(rx, rz)


def _arc(hx, hz, cx, cz, r, a0, a1, w):
    """Distance to a circular arc (angles in radians, 0 = +x, counter-clockwise)."""
    dx, dz = hx - cx, hz - cz
    ang = np.arctan2(dz, dx)
    rr = np.sqrt(dx * dx + dz * dz)
    inside = np.mod(ang - a0, 2 * math.pi) <= (a1 - a0)
    d_arc = np.abs(rr - r)
    e0 = np.sqrt((hx - (cx + r * math.cos(a0))) ** 2 + (hz - (cz + r * math.sin(a0))) ** 2)
    e1 = np.sqrt((hx - (cx + r * math.cos(a1))) ** 2 + (hz - (cz + r * math.sin(a1))) ** 2)
    return np.where(inside, d_arc, np.minimum(e0, e1)) - w


def _seg(hx, hz, ax, az, bx, bz, w):
    px, pz = hx - ax, hz - az
    vx, vz = bx - ax, bz - az
    t = np.clip((px * vx + pz * vz) / (vx * vx + vz * vz), 0, 1)
    return np.sqrt((px - vx * t) ** 2 + (pz - vz * t) ** 2) - w


def _over(rgba, col, a):
    a = np.clip(a, 0, 1)[..., None]
    out_a = a + rgba[..., 3:4] * (1 - a)
    rgb = (col[None, None, :] * a + rgba[..., :3] * rgba[..., 3:4] * (1 - a)) / np.maximum(out_a, 1e-6)
    rgba[..., :3] = rgb
    rgba[..., 3:4] = out_a


def paint_face(f, closed, overlay=False):
    hx, hz = _grid()
    rgba = np.zeros((CELL, CELL, 4))
    e = f["eye"]
    ex, ez = 0.047, -0.012
    # Cheeks.
    for sx in (-1, 1):
        d = np.sqrt((hx - sx * 0.077) ** 2 + ((hz + 0.05) * 1.3) ** 2)
        _over(rgba, BLUSH, f["blush"] * 0.55 * np.clip(1 - d / 0.026, 0, 1) ** 1.5)
    if f.get("freckles"):
        for k in range(14):
            sx = -1 if k % 2 else 1
            fx = sx * (0.055 + 0.03 * ((k * 37) % 7) / 7.0)
            fz = -0.035 - 0.022 * ((k * 53) % 5) / 5.0
            _over(rgba, np.array([0.62, 0.36, 0.22]), 0.55 * _cov(np.sqrt((hx - fx) ** 2 + (hz - fz) ** 2) - 0.0022))
    if f.get("wrinkles"):
        for sx in (-1, 1):
            for k in range(2):
                a = (-0.3 + 0.35 * k) if sx > 0 else (math.pi + 0.3 - 0.35 * k)
                ax, az = sx * 0.075, ez + 0.004
                _over(rgba, BROW, 0.35 * _cov(_seg(hx, hz, ax, az, ax + 0.016 * math.cos(a), az + 0.016 * math.sin(a), 0.0012)))
            # Smile lines from the nose to the mouth corners.
            _over(rgba, BROW, 0.28 * _cov(_arc(hx, hz, sx * 0.012, -0.05, 0.03, (-0.9 if sx > 0 else math.pi - 0.2), (0.2 if sx > 0 else math.pi + 0.9), 0.0012)))
    # Eyes (painted ones only: bodies with modelled eyeballs use the overlay).
    for sx in ((-1, 1) if not overlay else ()):
        cx = sx * ex
        if closed:
            _over(rgba, INK, _cov(_arc(hx, hz, cx, ez + 0.012, 0.016 * e, math.pi * 1.15, math.pi * 1.85, 0.0022)))
            if f.get("lash"):
                lx = cx + sx * 0.016 * e * 0.9
                _over(rgba, INK, _cov(_seg(hx, hz, lx, ez + 0.004, lx + sx * 0.006, ez + 0.002, 0.0014)))
        else:
            rx, rz = 0.0105 * e, 0.0155 * e
            _over(rgba, np.array([0.98, 0.97, 0.95]), _cov(_ellipse(hx, hz, cx, ez, rx * 1.35, rz * 1.12)))
            _over(rgba, np.array([0.28, 0.18, 0.12]), _cov(_ellipse(hx, hz, cx + sx * 0.001, ez - 0.001, rx, rz)))
            _over(rgba, INK, _cov(_ellipse(hx, hz, cx + sx * 0.001, ez - 0.001, rx * 0.62, rz * 0.66)))
            _over(rgba, np.array([1.0, 1.0, 1.0]), _cov(_ellipse(hx, hz, cx - sx * 0.003 + 0.002, ez + 0.006 * e, 0.0036 * e, 0.0042 * e)))
            # Upper lid line.
            _over(rgba, INK, _cov(_arc(hx, hz, cx, ez - 0.004, rz * 1.18, 0.35, math.pi - 0.35, 0.0016 * (1.4 if f.get("lash") else 1.0))))
            if f.get("lash"):
                lx = cx + sx * rx * 1.3
                _over(rgba, INK, _cov(_seg(hx, hz, lx, ez + rz * 0.55, lx + sx * 0.007, ez + rz * 0.85, 0.0014)))
    # Brows.
    bw = 0.0019 * f["brow"] + 0.0008
    for sx in (-1, 1):
        cx = sx * 0.047
        a0, a1 = (0.55, 2.35)
        _over(rgba, BROW, _cov(_arc(hx, hz, cx, 0.012, 0.03, a0, a1, bw)))
    # Mouth.
    sm = f["smile"]
    if overlay:
        sm = 0.0
    if overlay:
        pass
    elif f.get("open_mouth") and not closed:
        m = _ellipse(hx, hz, 0.0, -0.073, 0.017 * sm, 0.009 * sm)
        cut = hz > -0.071
        d = np.where(cut, 1.0, m)
        _over(rgba, np.array([0.45, 0.12, 0.12]), _cov(d))
        _over(rgba, np.array([0.95, 0.92, 0.88]), _cov(np.where(cut | (hz < -0.0755), 1.0, m + 0.002)))
        _over(rgba, LIP, _cov(_seg(hx, hz, -0.017 * sm, -0.071, 0.017 * sm, -0.071, 0.0016)))
    else:
        _over(rgba, LIP, _cov(_arc(hx, hz, 0.0, -0.058, 0.02, math.pi * (1.5 - 0.2 * sm), math.pi * (1.5 + 0.2 * sm), 0.0021)))
    # Fade out toward the cell border (no bleeding into neighbours).
    edge = np.minimum(np.minimum(hx + SPAN / 2, SPAN / 2 - hx), np.minimum(hz + SPAN / 2, SPAN / 2 - hz))
    rgba[..., 3] *= np.clip(edge / 0.02, 0, 1)
    return rgba


def atlas(overlay=False):
    img = np.zeros((CELL * GRID, CELL * GRID, 4))
    for closed in (False, True):
        for i, f in enumerate(FACES):
            k = i + (8 if closed else 0)
            r, c = divmod(k, GRID)
            img[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL] = paint_face(f, closed, overlay)
    return img


def save_png(path, overlay=False):
    import bpy
    data = atlas(overlay)
    h, w = data.shape[:2]
    im = bpy.data.images.new("face_atlas", w, h, alpha=True)
    # Blender images are bottom-up.
    im.pixels.foreach_set(np.flipud(data).astype(np.float32).ravel())
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)
