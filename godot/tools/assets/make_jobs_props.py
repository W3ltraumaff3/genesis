"""Write Flux jobs: studio shots of props for Pixal3D."""
import json, pathlib
J = pathlib.Path(r"C:/PythonProjekte/flux3-klein/jobs")
S = ("Studio photograph of a single {d}, centered, shown in a three-quarter view from slightly above so the top and two sides are visible, "
     "soft even lighting with only a faint contact shadow, plain light-gray seamless background, the object is the only thing in the image, "
     "no text, no markings, no people. The object is made of hand-crafted rustic medieval materials in warm earthy colors with realistic wear.")
P = {
"barrel": "wooden oak barrel about 90 centimeters tall with three dark iron hoops and slightly bulging sides, blank wooden lid",
"crate": "rustic wooden crate about 60 centimeters wide made of weathered pine planks with a cross brace on the front and rope handles on the sides",
"hand_cart": "two-wheeled wooden hand cart about 1.8 meters long with a plank bed, two large spoked wooden wheels and two long pulling handles, empty",
"market_stall": "wooden market stall about 2.5 meters wide with four posts, a counter table and a red and cream striped canvas awning, with a few wooden crates of apples and cabbages on the counter",
"haystack": "round haystack about 2 meters tall made of golden straw with a rounded conical top, tidy and compact",
"bench": "simple wooden bench about 1.5 meters long with a plank seat, a plank back rest and four sturdy legs made of weathered oak",
"lantern_post": "wooden post about 2.5 meters tall with an iron bracket at the top holding a glass lantern with a warm candle glow, small iron hook",
"fence": "straight segment of rustic wooden fence about 2 meters long with two thick posts and two horizontal rails of weathered wood",
"bucket": "old wooden well bucket about 35 centimeters tall made of staves with two iron hoops and a rope handle, empty",
"wheelbarrow": "wooden wheelbarrow about 1.4 meters long with a single iron-rimmed wooden wheel, a plank tray and two wooden handles, empty",
}
jobs = [dict(name=f"prop_{k}", prompt=S.format(d=d), seeds=[1, 2], width=1024, height=1024) for k, d in P.items()]
json.dump(jobs, open(J / "genesis_props.json", "w"), indent=1)
print(len(jobs))
