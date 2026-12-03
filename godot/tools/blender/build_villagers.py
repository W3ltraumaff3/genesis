"""Builds the villager kit and exports it for Godot.

Run headless from the repository root:

  blender -b --python godot/tools/blender/build_villagers.py -- [out_dir]

out_dir defaults to godot/assets/models/characters. Produces:
  villager_<variant>.glb   skeleton "Rig_<variant>" + body meshes <variant>_<outfit>_lod0..2
  villager_parts.glb       reference skeleton + hair_*, beard_*, hat_*, prop_* meshes (lod0/lod1)
  villager_anims.glb       reference skeleton + every animation (villager_anims.ANIMS)
  villager_faces.png       face atlas (villager_faces.py)
  villager_rig.json        per-variant proportions the game needs (hip height, bone scales)
Everything is generated from code; the output is deterministic.
"""

import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402

import villager_lib as L  # noqa: E402
import villager_bodies as B  # noqa: E402
import villager_parts as PT  # noqa: E402
import villager_anims as A  # noqa: E402
import villager_faces as F  # noqa: E402
import villager_btg as BTG  # noqa: E402
import villager_hair_tex as HT  # noqa: E402


def tris(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = os.path.abspath(argv[0]) if argv else os.path.abspath(os.path.join(HERE, "..", "..", "assets", "models", "characters"))
    os.makedirs(out, exist_ok=True)
    t0 = time.time()
    L.clear_scene()
    scratch = L.new_collection("Scratch")
    report = {"variants": {}, "parts": {}, "anims": {}}

    # Bodies, one GLB per variant.
    for var, (P, outfits, head_s, hand_s) in B.VARIANTS.items():
        col = L.new_collection("V_" + var)
        arm = L.make_armature("Rig_" + var, P, col)
        objs = [arm]
        segs = L.bone_segments(P)
        for outfit in outfits:
            for lod in range(3):
                name = "%s_%s_lod%d" % (var, outfit, lod)
                ob = L.build_mesh_object(name, B.body_parts(var, outfit, lod), segs, col, scratch, lod=lod, armature=arm)
                if not var.startswith(("child", "baby")):
                    keys = BTG.add_build_keys(ob, P, "FEMALE" if var.endswith("_f") else "MALE", scratch)
                    report.setdefault("shape_keys", {})[name] = keys
                objs.append(ob)
                report["variants"].setdefault(var, {})[name] = tris(ob)
        L.export_glb(os.path.join(out, "villager_%s.glb" % var), objs)

    # Shared parts on the reference skeleton.
    P = B.VARIANTS[B.REF][0]
    segs = L.bone_segments(P)
    col = L.new_collection("Parts")
    arm = L.make_armature("Rig_parts", P, col)
    objs = [arm]
    groups = [("hair", PT.HAIR_STYLES, 2), ("beard", PT.BEARDS, 2), ("hat", PT.HATS, 2)]
    for prefix, table, lods in groups:
        for key, fn in table.items():
            for lod in range(lods):
                name = "%s_%s_lod%d" % (prefix, key, lod)
                ob = L.build_mesh_object(name, fn(lod), segs, col, scratch, lod=lod, ao=False, armature=arm)
                objs.append(ob)
                report["parts"][name] = tris(ob)
    for key, fn in PT.PROPS.items():
        name = "prop_%s" % key
        ob = L.build_mesh_object(name, fn(), segs, col, scratch, lod=0, ao=False, armature=arm)
        objs.append(ob)
        report["parts"][name] = tris(ob)
    L.export_glb(os.path.join(out, "villager_parts.glb"), objs)

    # Animations on the reference skeleton.
    col = L.new_collection("Anims")
    arm = L.make_armature("Rig", P, col)
    A.P_HIP = P["hip"]
    A.P_SHIN = P["knee"] - P["ankle"]
    bpy.context.scene.render.fps = A.FPS
    bpy.context.scene.render.fps_base = 1.0
    actions = A.bake(arm)
    for act in actions:
        report["anims"][act.name] = int(act.frame_range[1] - act.frame_range[0])
    L.export_glb(os.path.join(out, "villager_anims.glb"), [arm], animations=True)

    F.save_png(os.path.join(out, "villager_faces.png"))
    HT.save_png(os.path.join(out, "villager_hair.png"))

    rig = {"ref": B.REF, "fps": A.FPS, "variants": {}}
    for var, (Pv, outfits, head_s, hand_s) in B.VARIANTS.items():
        rig["variants"][var] = {
            "hip": round(Pv["hip"], 4), "height": round(Pv["head"] + 0.275 * head_s, 4),
            "head_scale": head_s, "hand_scale": hand_s, "outfits": outfits,
        }
    rig["anims"] = {name: {"seconds": secs, "loop": loops} for name, (fn, secs, loops) in A.ANIMS.items()}
    with open(os.path.join(out, "villager_rig.json"), "w", encoding="utf-8") as fh:
        json.dump(rig, fh, indent=1, sort_keys=True)
    with open(os.path.join(HERE, "build_report.json"), "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=1, sort_keys=True)
    print("villager kit built in %.1fs -> %s" % (time.time() - t0, out))
    for var, d in report["variants"].items():
        print("  ", var, d)


main()
