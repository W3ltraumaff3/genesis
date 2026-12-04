"""Post-process Flux outputs of the GPU queue (icons, cards, loading art, portraits) and build contact sheets.
Usage:
  postprocess_gpuassets.py cand  <flux_out_dir> <sheet.jpg> [prefix]         candidate sheet of every <name>_s<seed>.png (labelled)
  postprocess_gpuassets.py build <flux_out_dir> <assets_dir> [name=seed ...]  write final assets; default seed = lowest available
Names: icon_<id>, card_<id>, art_loading_<era>, portrait_<era>_<group>_<n>."""
import sys, pathlib, shutil, re
import numpy as np
from PIL import Image, ImageFilter, ImageDraw
from collections import deque
from scipy import ndimage


def remove_white(im):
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
    canvas = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    canvas.paste(im.crop((x0, y0, x1, y1)), (s // 2 - (x1 - x0) // 2, s // 2 - (y1 - y0) // 2))
    return canvas


def files(src, prefix=""):
    out = {}
    for f in sorted(src.glob("*_s*.png")):
        name, seed = f.name[:-4].rsplit("_s", 1)
        if name.startswith(prefix): out.setdefault(name, {})[int(seed)] = f
    return out


def cand(src, sheet, prefix=""):
    items = [(n, s, f) for n, d in files(src, prefix).items() for s, f in sorted(d.items())]
    cell = 256 if not items or Image.open(items[0][2]).width <= 512 else 384
    cols = 8 if cell == 256 else 5
    rows = (len(items) + cols - 1) // cols
    sh = Image.new("RGB", (cols * cell, rows * (cell + 14)), (110, 140, 120))
    d = ImageDraw.Draw(sh)
    for i, (n, s, f) in enumerate(items):
        im = Image.open(f).convert("RGB"); im.thumbnail((cell, cell))
        x, y = (i % cols) * cell, (i // cols) * (cell + 14)
        sh.paste(im, (x, y + 14)); d.text((x + 2, y + 1), f"{n} s{s}", fill=(255, 255, 255))
    sh.save(sheet, quality=85); print(len(items), "candidates", sheet)


def build(src, dst, picks):
    for name, d in files(src).items():
        base = 7 + int(name.rsplit('_', 1)[1]) if name.startswith('portrait_') else min(d)
        seed = picks.get(name, base if base in d else min(d))
        im = Image.open(d[seed])
        if name.startswith("portrait_"):
            era, rest = re.match(r"portrait_(early_modern|industrial|modern)_(.*)", name).groups()
            o = dst / "portraits" / era; o.mkdir(parents=True, exist_ok=True)
            im.convert("RGB").resize((512, 512), Image.LANCZOS).save(o / (rest + ".png"), optimize=True)
            cap = dst / "captions" / "portraits"
        elif name.startswith("icon_"):
            o = dst / "icons"; o.mkdir(parents=True, exist_ok=True)
            crop_square(remove_white(im)).resize((256, 256), Image.LANCZOS).save(o / (name[5:] + ".png"), optimize=True)
            cap = dst / "captions" / "icons"
        elif name.startswith("card_"):
            o = dst / "art" / "cards"; o.mkdir(parents=True, exist_ok=True)
            im.convert("RGB").save(o / (name[5:] + ".png"), optimize=True)
            cap = dst / "captions" / "cards"
        else:
            o = dst / "art"; o.mkdir(parents=True, exist_ok=True)
            im.convert("RGB").save(o / (name[4:] + ".png"), optimize=True)
            cap = dst / "captions" / "art"
        cap.mkdir(parents=True, exist_ok=True)
        shutil.copy(d[seed].with_suffix(".txt"), cap / d[seed].with_suffix(".txt").name)
    print("built")


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "cand":
        cand(pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3]), sys.argv[4] if len(sys.argv) > 4 else "")
    else:
        build(pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3]), {a.split("=")[0]: int(a.split("=")[1]) for a in sys.argv[4:]})
