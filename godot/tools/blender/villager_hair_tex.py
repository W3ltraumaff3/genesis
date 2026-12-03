"""Strand texture for hair locks (cards): white strands with alpha, tinted in
the shader. u runs across a lock, v from the root (0) to the tip (1)."""

import math

import numpy as np

W, H = 256, 256


def strands():
    v, u = np.mgrid[0:H, 0:W].astype(np.float64)
    u = (u + 0.5) / W
    v = (v + 0.5) / H
    rng = np.random.default_rng(7)
    # Lock outline: full width at the root, tapering to a ragged tip.
    width = 1.0 - 0.55 * v ** 1.6
    edge = np.abs(u - 0.5) * 2.0
    tip_noise = np.zeros_like(u)
    for k in range(6):
        f = 6 + k * 5
        tip_noise += np.sin(u * f * math.pi * 2 + rng.uniform(0, 6.28)) / (k + 1)
    tip = 0.82 + 0.1 * tip_noise / 2.4
    a = np.clip((width - edge) / 0.12, 0, 1) * np.clip((tip - v) / 0.05, 0, 1)
    # Strand gaps near the edges and tip.
    gaps = np.zeros_like(u)
    for k in range(9):
        f = 14 + k * 7
        gaps += np.sin(u * f * math.pi * 2 + rng.uniform(0, 6.28) + v * (k % 3)) / (k + 1)
    gaps = gaps / 2.8
    a *= np.clip(1.0 - np.clip(edge + v * 0.6 - 0.55, 0, 1) * (0.6 + 0.6 * gaps), 0, 1)
    # Brightness: streaks along the strands, darker at the root, a soft sheen band.
    streak = np.zeros_like(u)
    for k in range(7):
        f = 9 + k * 11
        streak += np.sin(u * f * math.pi * 2 + rng.uniform(0, 6.28)) / (k + 1.5)
    shade = 0.82 + 0.13 * streak / 2.0
    shade *= 0.78 + 0.22 * np.clip(v / 0.25, 0, 1)
    shade += 0.12 * np.exp(-((v - 0.3) / 0.08) ** 2)
    img = np.zeros((H, W, 4))
    img[..., 0] = img[..., 1] = img[..., 2] = np.clip(shade, 0, 1)
    img[..., 3] = np.clip(a, 0, 1)
    return img


def save_png(path):
    import bpy
    data = strands()
    im = bpy.data.images.new("hair_strands", W, H, alpha=True)
    im.pixels.foreach_set(np.flipud(data).astype(np.float32).ravel())
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)
