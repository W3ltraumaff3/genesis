"""Second pass: simplified, solid-volume prop shots for Pixal3D (thin gaps and loose parts broke the first meshes),
plus the tileable leaf/foliage texture for tree canopies."""
import json, pathlib
J = pathlib.Path(r"C:/PythonProjekte/flux3-klein/jobs")
S = ("Studio photograph of a single {d}, centered, three-quarter view from slightly above, soft even lighting with only a faint contact shadow, "
     "plain light-gray seamless background, the object is the only thing in the image, no text, no markings, no people. Simple solid chunky form with closed surfaces, "
     "tight-fitting parts with no gaps and no thin loose pieces, smooth hand-crafted rustic wood in warm brown tones.")
P = {
"crate2": "closed solid wooden storage crate about 60 centimeters wide with a flat lid, made of thick tightly joined planks with a plain frame",
"bucket2": "solid chunky wooden bucket about 35 centimeters tall with thick walls, two wide iron bands and a short fixed iron handle lying flat against the rim, filled to the brim with water",
"hand_cart2": "small solid wooden hand cart about 1.5 meters long with a closed plank box body, two thick solid wooden wheels and two thick short handles",
"haystack2": "compact smooth golden haystack about 1.5 meters tall in the shape of a rounded beehive, thickly packed straw with a smooth surface and a flat base",
"market_stall2": "small solid wooden market stall about 2 meters wide with a thick closed wooden counter block, two thick posts and a solid brown wooden gabled roof panel",
}
jobs = [dict(name=f"prop_{k}", prompt=S.format(d=d), seeds=[1, 2], width=1024, height=1024) for k, d in P.items()]
jobs.append(dict(name="tex_leaves", seeds=[1, 2], width=1024, height=1024, prompt=(
    "Painterly-realistic texture of dense overlapping broadleaf tree foliage seen straight on, evenly lit with soft diffuse light, no shadows, no sky gaps, no branches, "
    "many oak leaves in warm yellow-green, fresh green and deep green with soft golden highlights, uniform detail density filling the entire square frame edge to edge, "
    "no text, storybook game style.")))
json.dump(jobs, open(J / "genesis_props2.json", "w"), indent=1)
print(len(jobs))
