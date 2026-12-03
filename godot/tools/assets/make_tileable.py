"""Make Flux textures seamless (offset + cross-blend), derive normal/roughness, write 2x2 preview.
Usage: make_tileable.py <src_dir> <out_root> [name ...]   (src files tex_<name>_s1.png)"""
import sys, pathlib, numpy as np
from PIL import Image, ImageFilter
src, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
names = sys.argv[3:] or sorted({p.name[4:-7] for p in src.glob("tex_*_s*.png")})

def seamless(a):
    """Blend image with its half-offset copy using a mask that is 1 in the centre and 0 at the borders (borders of the
    offset copy are interior, so seams vanish)."""
    h, w, _ = a.shape
    off = np.roll(a, (h // 2, w // 2), axis=(0, 1))
    y = np.linspace(-1, 1, h)[:, None]; x = np.linspace(-1, 1, w)[None, :]
    m = (1 - np.maximum(np.abs(y), np.abs(x)) ** 2)  # 1 center, 0 at edge
    m = np.clip(m, 0, 1)[..., None] ** 0.7
    # original is seamless-free at centre; offset copy has its seam in the middle cross -> use original there
    # original image edges (seam when tiled) are at mask 0 -> take offset copy (continuous there)
    return a * m + off * (1 - m)

for n in names:
    f = next(src.glob(f"tex_{n}_s*.png"))
    a = np.asarray(Image.open(f).convert("RGB").resize((1024, 1024), Image.LANCZOS)).astype(np.float32)
    # remove low-frequency lighting drift
    blur = np.asarray(Image.fromarray(a.astype(np.uint8)).filter(ImageFilter.GaussianBlur(80))).astype(np.float32)
    a = np.clip(a - blur + blur.mean(axis=(0, 1)), 0, 255)
    s = np.clip(seamless(a), 0, 255).astype(np.uint8)
    d = out / n; d.mkdir(parents=True, exist_ok=True)
    Image.fromarray(s).save(d / "albedo.png", optimize=True)
    lum = (s[..., 0] * .299 + s[..., 1] * .587 + s[..., 2] * .114) / 255.0
    hm = np.asarray(Image.fromarray((lum * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))).astype(np.float32) / 255
    gx = (np.roll(hm, -1, 1) - np.roll(hm, 1, 1)) * 0.5
    gy = (np.roll(hm, -1, 0) - np.roll(hm, 1, 0)) * 0.5
    k = 6.0
    nx, ny, nz = -gx * k, -gy * k, np.ones_like(gx)
    l = np.sqrt(nx**2 + ny**2 + nz**2)
    nm = np.stack([nx / l, ny / l, nz / l], -1) * .5 + .5
    Image.fromarray((nm * 255).astype(np.uint8)).save(d / "normal.png", optimize=True)
    rough = np.clip(0.95 - (lum - lum.mean()) * 0.5, 0.55, 1.0)
    Image.fromarray((rough * 255).astype(np.uint8)).save(d / "roughness.png", optimize=True)
    prev = Image.new("RGB", (1024, 1024)); t = Image.fromarray(s).resize((512, 512))
    for i in range(2):
        for j in range(2): prev.paste(t, (i * 512, j * 512))
    pd = out.parent / "_previews"; pd.mkdir(exist_ok=True); prev.save(pd / f"{n}_2x2.jpg", quality=85)
    print("ok", n)
