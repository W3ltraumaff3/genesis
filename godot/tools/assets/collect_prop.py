"""Copy a finished Pixal3D prop into godot/assets/models/<prop>/ (GLB, caption, small input jpg, one preview).
Usage: collect_prop.py <src_asset_name e.g. genesis_barrel> <prop_name e.g. barrel>"""
import sys, shutil, pathlib
from PIL import Image
SRC = pathlib.Path(r"C:/PythonProjekte/The Retreat/SourceArt/Meshes/Pixal3D")
DST = pathlib.Path(__file__).resolve().parents[2] / "assets" / "models"
a, name = sys.argv[1], sys.argv[2]
d = DST / name; d.mkdir(parents=True, exist_ok=True)
s = SRC / a
shutil.copy(s / f"SM_{a}.glb", d / f"{name}.glb")
shutil.copy(s / f"{a}_caption.txt", d / "caption.txt")
Image.open(s / f"{a}_input.png").convert("RGB").resize((512, 512)).save(d / "source.jpg", quality=85)
Image.open(s / "previews" / f"SM_{a}_view1.png").convert("RGB").resize((512, 512)).save(d / "preview.jpg", quality=85)
print("collected", name, round((d / f"{name}.glb").stat().st_size / 1e6, 1), "MB")
