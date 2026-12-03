"""Redo the icons that came out as scenes with background (second pass)."""
import json, pathlib, importlib.util
J = pathlib.Path(r"C:/PythonProjekte/flux3-klein/jobs")
IS = ("Painted storybook game icon, an isolated cut-out object: {d}. The object floats alone on a plain pure white background, no scenery, no landscape, no sky, no trees and no ground behind it, "
      "no shadow, centered and filling most of the frame, seen from a slightly raised three-quarter angle, warm painterly style with rich colors and soft golden light, clean readable silhouette, no text, no border.")
I = {
"road_dirt": "a short straight tile-shaped slab of packed brown dirt road with wheel ruts and small grass tufts on its edges, like a thick flat game tile seen at an angle",
"road_paved": "a short straight tile-shaped slab of warm grey and tan cobblestone paving with small moss tufts on its edges, like a thick flat game tile seen at an angle",
"well": "a round stone village well with a small wooden roof, a rope and a wooden bucket",
"workshop": "a small craftsman's workshop building, timber walls and a terracotta roof, an anvil and a workbench with tools beside it",
"town_hall": "a grand town hall building with stone ground floor, half-timbered upper floor, a clock tower, blue banners and a wide stone stair",
"tools": "a hammer, a saw and a pickaxe lying crossed together",
"faith": "a softly glowing golden orb of light with sparkles, floating alone",
"food": "a woven wicker basket filled with bread loaves, red apples, carrots and a wedge of cheese, handle folded down",
"quarry": "a block of rough grey and tan stone with a pickaxe leaning against it and a few loose stones",
"school": "a small village schoolhouse building with a little bell tower and terracotta roof",
}
jobs = [dict(name=f"icon_{k}", prompt=IS.format(d=d), seeds=[11, 12], width=512, height=512) for k, d in I.items()]
json.dump(jobs, open(J / "genesis_icons2.json", "w"), indent=1)
print(len(jobs))
