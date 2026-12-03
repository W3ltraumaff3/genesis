"""Post-process batch2: portraits (512 png), icons (white bg removed, 256 RGBA), art (jpg-optimised png), cards.
Usage: postprocess_batch2.py <flux_out_dir> <godot_assets_dir> [names...]   (names = job names to (re)process; default all)"""
import sys, pathlib, shutil
import numpy as np
from PIL import Image, ImageFilter
from collections import deque

src, dst = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
only = set(sys.argv[3:])


def remove_white(im):
    """Flood-fill from the border over near-white pixels, feather the alpha edge."""
    a = np.asarray(im.convert("RGB")).astype(np.int16)
    h, w, _ = a.shape
    near = (a.min(axis=2) > 232) & ((a.max(axis=2) - a.min(axis=2)) < 22)
    bg = np.zeros((h, w), bool)
    dq = deque()
    for x in range(w):
        for y in (0, h - 1):
            if near[y, x] and not bg[y, x]: bg[y, x] = True; dq.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if near[y, x] and not bg[y, x]: bg[y, x] = True; dq.append((y, x))
    while dq:
        y, x = dq.popleft()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < h and 0 <= nx < w and near[ny, nx] and not bg[ny, nx]:
                bg[ny, nx] = True; dq.append((ny, nx))
    # enclosed white holes (basket handle, well opening): drop near-white components over 250 px
    from scipy import ndimage
    lab, n = ndimage.label(near & ~bg)
    if n:
        sizes = ndimage.sum(near & ~bg, lab, range(1, n + 1))
        for i, sz in enumerate(sizes, 1):
            if sz > 250: bg |= lab == i
    alpha = Image.fromarray(((~bg) * 255).astype(np.uint8)).filter(ImageFilter.MinFilter(5)).filter(ImageFilter.GaussianBlur(1.0))
    out = im.convert("RGBA"); out.putalpha(alpha)
    return out


def crop_square(im):
    bbox = im.getchannel("A").point(lambda v: 255 if v > 20 else 0).getbbox()
    if not bbox: return im
    x0, y0, x1, y1 = bbox
    s = int(max(x1 - x0, y1 - y0) * 1.08)
    cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
    canvas = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    canvas.paste(im.crop((x0, y0, x1, y1)), (s // 2 - (x1 - x0) // 2, s // 2 - (y1 - y0) // 2))
    return canvas


for f in sorted(src.glob("*_s*.png")):
    name = f.name.rsplit("_s", 1)[0]
    if only and name not in only: continue
    im = Image.open(f)
    if name.startswith("portrait_"):
        d = dst / "portraits"; d.mkdir(parents=True, exist_ok=True)
        im.convert("RGB").resize((512, 512), Image.LANCZOS).save(d / (name[9:] + ".png"), optimize=True)
        cap = dst / "captions" / "portraits"
    elif name.startswith("icon_"):
        d = dst / "icons"; d.mkdir(parents=True, exist_ok=True)
        crop_square(remove_white(im)).resize((256, 256), Image.LANCZOS).save(d / (name[5:] + ".png"), optimize=True)
        cap = dst / "captions" / "icons"
    elif name.startswith("card_"):
        d = dst / "art" / "cards"; d.mkdir(parents=True, exist_ok=True)
        im.convert("RGB").save(d / (name[5:] + ".png"), optimize=True)
        cap = dst / "captions" / "cards"
    else:
        d = dst / "art"; d.mkdir(parents=True, exist_ok=True)
        im.convert("RGB").save(d / (name[4:] + ".png"), optimize=True)
        cap = dst / "captions" / "art"
    cap.mkdir(parents=True, exist_ok=True)
    shutil.copy(f.with_suffix(".txt"), cap / f.with_suffix(".txt").name)
    print("ok", name)
