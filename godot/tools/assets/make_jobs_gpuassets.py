"""Write Flux jobs for the GPU queue items T1 (era textures), I1/I2 (icons), C1 (event cards), A1 (loading art), P1 (portraits).
Usage: make_jobs_gpuassets.py <jobs_dir>      writes gq_<item>[_n].json"""
import json, pathlib, re, sys
J = pathlib.Path(sys.argv[1])

# ---- T1 textures
TS = ("Painterly-realistic texture swatch for a storybook city-builder game, {view}, evenly lit with soft diffuse light, no shadows, no vignette, "
      "no objects, no text, uniform detail density filling the entire square frame edge to edge, warm painterly palette. ")
TOP = "viewed straight down from directly above in orthographic view"
FRONT = "a flat wall surface viewed straight on from the front in orthographic view"
T = {
 "brick": (FRONT, "Red-brown clay brick wall in running bond with slightly irregular bricks of varied warm red, orange and brown tones, pale cream mortar lines, a few darker burnt bricks and faint weathering."),
 "dressed_stone": (FRONT, "Neatly cut ashlar sandstone blocks in regular courses, pale warm grey and cream stone with fine chisel marks, thin mortar joints, subtle weathering."),
 "slate_roof": (TOP, "Overlapping dark blue-grey slate roof tiles in neat horizontal rows, rectangular slates with slight variation in tone, a few lighter weathered slates."),
 "copper_patina": (TOP, "Standing-seam copper roofing sheets with vertical raised seams, weathered green verdigris patina blending into patches of brown copper, soft turquoise and teal tones."),
 "cast_iron": (FRONT, "Dark cast iron panel surface with a subtle repeating pattern of raised rivets and fine ribs, charcoal black and warm brown rust tones, slightly worn."),
 "concrete": (FRONT, "Poured grey concrete wall surface with faint formwork panel lines, tiny pores and subtle stains, even mid-grey tones with slight warm variation."),
 "glass_curtain_wall": (FRONT, "A modern glass curtain wall facade with a regular grid of thin dark aluminium mullions and blue-green tinted reflective glass panes showing soft sky reflections."),
 "office_windows": (FRONT, "A modern office building facade with a regular grid of horizontal ribbon windows in dark blue glass, separated by light grey concrete spandrel bands."),
 "apartment_facade": (FRONT, "An early twentieth century apartment building facade of cream plaster with a regular grid of tall rectangular windows with white frames and small iron balconies, warm ivory tones."),
 "steel_panel": (FRONT, "Painted steel industrial cladding panels with vertical corrugation, bolted seams, slightly worn pale grey-blue paint with a few rust streaks."),
 "asphalt": (TOP, "Dark grey asphalt road surface with fine aggregate speckle, tiny cracks and subtle wear, charcoal and warm grey tones."),
 "sidewalk_paving": (TOP, "Light grey concrete paving slabs laid in a regular grid with thin dark joints, slightly worn with faint stains."),
 "rail_ballast": (TOP, "Coarse grey crushed stone railway ballast with angular gravel pieces in many shades of grey and brown, dense and even."),
}
json.dump([{"name": f"tex_{k}", "prompt": TS.format(view=v[0]) + v[1], "seeds": [1], "width": 1024, "height": 1024} for k, v in T.items()], open(J / "gq_T1.json", "w"), indent=1)

# ---- icons
IS = ("Painted storybook game icon, an isolated cut-out object: {d}. The object floats alone on a plain pure white background, no scenery, no landscape, no sky, no trees and no ground behind it, "
      "no shadow, centered and filling most of the frame, seen from a slightly raised three-quarter angle, warm painterly style with rich colors and soft golden light, clean readable silhouette, no text, no border.")
I1 = {
"wagon": "a sturdy wooden settler wagon with a cream canvas cover, two large spoked wheels and a few crates and sacks on its bed",
"stockpile": "an open pile area with stacked logs, stone blocks, sacks and crates on a small wooden pallet platform",
"tent": "a canvas settler tent in cream and brown with a peaked top, wooden poles, open flap and a small bedroll",
"campfire": "a small campfire of crossed logs inside a ring of stones with bright orange flames and a hanging cooking pot",
"cemetery": "a small walled graveyard plot with a few weathered stone headstones, a little wrought-iron gate and a flowering shrub",
"bridge": "a short arched stone bridge with low parapet walls, seen as a small cut-out slab with a strip of water beneath",
"rowhouse": "a narrow three-storey brick rowhouse with a slate roof, tall sash windows, a stoop with steps and a chimney, early modern city style",
"guild_hall": "a grand guild hall with a stone ground floor, timber upper floors with carved gables, a golden emblem banner without text and a wide entrance",
"library": "a stately library building of pale stone with tall arched windows, a small dome and a stack of books on the steps",
"aqueduct": "a short section of a tall arched stone aqueduct with a channel of flowing water on top",
"clay_pit": "a shallow pit of orange-brown clay with a wooden wheelbarrow, a shovel and a few raw clay lumps",
"brickworks": "a brickworks with a tall round brick kiln chimney, stacks of red bricks drying under a wooden shed roof and a little smoke",
"iron_mine": "an iron mine entrance in a rocky hillside with timber supports, a mine cart on rails loaded with rust-red ore",
"smithy": "a blacksmith's smithy, a stone forge with a glowing orange fire, an anvil, hammers and a timber roof with a chimney",
"sand_pit": "a golden sand pit with a heap of pale sand, a wooden shovel, a sieve frame and a wheelbarrow",
"glassworks": "a glassworks building with a brick furnace glowing orange, a chimney, and shelves of blue and green glass bottles",
"sheep_farm": "a small sheep pasture with a wooden fence, three fluffy white sheep and a little wooden shelter",
"weaver": "a weaver's workshop with a large wooden loom, colorful wool yarn spools and bolts of blue and red cloth",
"tenement": "a five-storey soot-stained brick tenement building with many small windows, laundry lines, iron fire escape and several chimneys, industrial era",
"factory": "a Victorian brick factory with a sawtooth roof, a tall smoking chimney, large iron-framed windows and a loading door",
"coal_mine": "a coal mine headframe with a tall timber winding tower, a wheel, a coal cart and black coal heaps",
"steel_mill": "a steel mill with a glowing orange blast furnace tower, riveted pipes, a chimney with smoke and an ingot cart",
"rail_station": "a Victorian railway station building of brick with a glass and iron platform canopy, a clock and a small steam locomotive beside it",
"rail": "a short straight tile-shaped slab of railway track with wooden sleepers, steel rails and grey ballast, like a thick flat game tile seen at an angle",
"hospital": "a hospital building of pale brick with a central tower, many tall windows, a red cross on a white sign and a small ambulance cart",
"apartment": "a six-storey cream apartment building with rows of tall windows, small iron balconies, a flat roof with chimneys, early twentieth century style",
"power_plant": "a coal power plant with a large brick turbine hall, two tall chimneys, power pylons and glowing electric sparks",
"power_line": "a wooden utility pole with crossarms, insulators and sagging black wires, with a little glowing electric spark",
"tram_stop": "a tram stop with a small covered platform shelter, an overhead wire pole and a cream and green electric tram car",
"department_store": "a grand department store building with a big glass shopfront, striped awnings, ornate stone facade and a rooftop dome",
"fire_station": "a red brick fire station with a large arched garage door, a hose-drying tower, and a red fire engine in front",
"police_station": "a small stone police station with a blue lamp above the door, a flag and a black patrol car in front",
"highrise": "a modern twelve-storey highrise residential tower with a concrete and glass facade, balconies and a flat roof",
"office": "a modern office building of blue glass and steel with a grid of windows, a glass entrance lobby and a small rooftop garden",
"cement_works": "a cement works with a tall rotating kiln, big silos, grey conveyor belts and piles of grey cement bags",
"university": "a university building with a grand pale stone facade, a clock tower, columns, wide steps and a graduation banner without text",
"stadium": "a modern oval sports stadium with tiered stands, floodlight towers and a bright green pitch seen from above",
"road_avenue": "a short straight tile-shaped slab of a modern four-lane avenue with asphalt, white lane markings, sidewalks and small street trees, like a thick flat game tile seen at an angle",
"skyscraper": "a tall modern glass skyscraper with a stepped crown and a thin antenna, reflecting golden light",
"monorail": "a short section of an elevated concrete monorail beam on a pylon with a sleek white monorail train",
"park_plaza": "a modern city park plaza with paved paths, a round fountain, trees, benches and flower beds in a small square tile",
"founders_totem": "a tall carved wooden totem pole with painted animal faces and a glowing amber stone on a stone base, no text",
"stone_circle": "a circle of standing megalith stones with a flat altar stone in the center and soft golden glow, on a small grassy mound",
"bell_tower": "a tall medieval stone bell tower with a pointed terracotta roof, arched openings and a large bronze bell",
"clock_tower": "a tall half-timbered and stone clock tower with a big golden clock face, a steep roof and weathervane",
"cathedral": "a magnificent gothic cathedral with twin towers, flying buttresses, a rose window and warm glowing stained glass",
"observatory": "an early modern observatory with a round white domed roof with an open slit, a brass telescope and a stone drum base",
"crystal_palace": "a grand Victorian crystal palace of iron and glass with a barrel-vaulted glass roof glowing in light",
"radio_tower": "a tall steel lattice radio tower with red lights and radiating glowing signal waves on a small concrete base",
"grand_opera": "a grand opera house with a sweeping neoclassical facade, columns, a golden dome and a red carpet on wide stairs",
"sky_spire": "a futuristic soaring glass and golden spire megaproject tower, a slender needle with glowing rings, reaching into the clouds",
}
I2 = {
"bricks": "a neat stack of red-orange clay bricks with a brick trowel on top",
"iron": "a pile of dark grey iron ingots and a chunk of rust-red iron ore",
"glass": "a clear glass pane in a wooden frame next to a blue glass bottle, catching light",
"cloth": "folded bolts of blue, red and cream woven cloth with a spool of thread",
"coal": "a heap of shiny black coal lumps with a small shovel",
"steel": "a stack of polished silver-blue steel beams and a steel gear",
"electricity": "a glowing yellow-white lightning bolt inside a round glass light bulb with sparks",
"concrete": "a grey concrete block with a bag of cement and a trowel on top",
"knowledge": "an open ancient book with a glowing blue-gold light rising from its pages and a quill",
"research": "a glass flask with glowing green liquid, a brass magnifying glass and a small scroll",
"tenants": "a small cluster of three simple townsfolk figures in modern and old clothes standing together, front view, friendly",
"trade_offer": "two hands exchanging a bag of goods for golden coins above a small wooden crate, no text",
"contract": "a rolled parchment scroll with a red wax seal and a feather quill, no writing visible",
"landmark_bonus_economy": "a glowing golden emblem medallion showing a stack of coins and an upward arrow, ornate round frame",
"landmark_bonus_people": "a glowing warm pink and gold emblem medallion showing a heart with two small figures, ornate round frame",
"landmark_bonus_faith": "a glowing white and gold emblem medallion showing a radiant sun with rays and clasped hands, ornate round frame",
}


def icon_jobs(d, chunk, tag):
    items = list(d.items())
    for n in range(0, len(items), chunk):
        jobs = [dict(name=f"icon_{k}", prompt=IS.format(d=v), seeds=[21, 22], width=512, height=512) for k, v in items[n:n + chunk]]
        json.dump(jobs, open(J / f"gq_{tag}_{n // chunk}.json", "w"), indent=1)


icon_jobs(I1, 13, "I1")
icon_jobs(I2, 16, "I2")

# ---- cards
CS = ("Warm painted storybook illustration in the style of a lush fantasy village game, rich saturated colors, golden-hour light, painterly realism, no text, no letters, no banners with writing. ")
C = {
"stage_medieval": "A medieval hilltop town at sunrise with a stone town wall, terracotta roofs, a chapel tower and townsfolk cheering with raised arms in a cobbled square, golden rays through morning mist.",
"stage_early_modern": "An early modern Renaissance city street at golden hour with tall brick and timber rowhouses with slate roofs, glass windows, a stone aqueduct in the distance, merchants and scholars in doublets and long dresses celebrating in a lively square.",
"stage_industrial": "A bustling industrial age city at dusk with brick factories, tall smoking chimneys, a steam locomotive crossing a viaduct, gas street lamps lighting a cobbled street, workers in flat caps and aprons cheering, warm orange light through smoky haze.",
"stage_electric": "An early twentieth century electric city at evening with the first electric street lamps glowing warm yellow, a tram on rails with overhead wires, power poles, tall cream apartment buildings, a crowd in period coats and hats looking up at a lit-up street in awe.",
"stage_modern": "A modern metropolis at golden hour with glass and concrete skyscrapers, an elevated monorail, a green park plaza with a fountain, busy people in contemporary clothes on wide avenues, warm sunset light reflecting on glass towers.",
"landmark_done": "A huge finished stone landmark monument unveiled in the center of a town square, townsfolk gathered in a joyful crowd with raised hands, confetti and golden light beams, scaffolding falling away.",
"landmark_choice": "Three glowing golden pedestals in front of a newly finished grand monument, one showing coins, one a heart, one a radiant sun, a mayor figure in a long coat standing between them deciding, solemn warm light.",
"research_done": "A candlelit study room of an old scholar and a young apprentice leaning over a desk with an open book, brass instruments and a glowing glass flask, a sudden bright blue-gold light of discovery, shelves of books around.",
"prayer_answered": "A villager kneeling with clasped hands before a small shrine as a warm golden beam of divine light breaks through clouds and lands on the shrine, glowing sparkles, surprised and joyful neighbors in the background.",
"life_goal": "A smiling villager standing proudly on a hilltop at sunrise, holding up a finished handmade object, with their family hugging around them and the village spread out in the valley behind.",
"cross_town_wedding": "A wedding celebration where two groups of villagers in differently colored clothes, one in blue and one in green, meet on a wooden bridge over a river, a bride and groom holding hands in the center, petals flying, two little town skylines on opposite banks.",
"trade_caravan": "A caravan of two loaded wooden wagons with canvas covers pulled by oxen along a dirt road toward a village gate, traders walking with crates and sacks, a rolling landscape and a warm sunset sky.",
"valley_crisis": "A dramatic scene over a valley village with dark storm clouds, heavy rain and a flooding river rising against stone houses, villagers carrying sandbags and children to higher ground, a thin ray of hope light breaking through.",
"great_work": "A colossal glowing spire megaproject rising at the center of a valley city, surrounded by cranes, scaffolding, workers and a vast crowd in awe, golden sunset light, towering over old rooftops.",
"book_of_the_valley": "A huge ancient open book resting on a stone pedestal on a hill above a vast valley city spanning from medieval cottages to modern towers, golden light flowing from its pages, a quiet dusk sky.",
}
json.dump([dict(name=f"card_{k}", prompt=CS + v, seeds=[31, 32], width=1024, height=640) for k, v in C.items()], open(J / "gq_C1.json", "w"), indent=1)

# ---- loading art
A = {
"early_modern": "Wide panoramic painted view of a prosperous early modern walled city in a green valley at sunrise with brick and timber houses with slate roofs, a stone aqueduct, a domed observatory, sailing boats on a river and a soft pink and gold sky.",
"industrial": "Wide panoramic painted view of an industrial age city in a river valley at dusk, brick factories with tall smoking chimneys, a steam train crossing a viaduct, a glass palace, gas lamps glowing, warm orange sky through smoky haze.",
"electric": "Wide panoramic painted view of an electric age city at evening, rows of cream apartment buildings, a tall radio tower, trams with overhead wires, power plants, the first electric street lights glowing warm yellow under a deep blue and orange sky.",
"modern": "Wide panoramic painted view of a modern megacity in a valley at golden hour, glass skyscrapers, an elevated monorail, green park plazas, a slender glowing spire at the center, old village rooftops visible in the foreground, a soft pink and gold sky.",
}
json.dump([dict(name=f"art_loading_{k}", prompt=CS + v, seeds=[41, 42], width=1792, height=768) for k, v in A.items()], open(J / "gq_A1.json", "w"), indent=1)

# ---- portraits: reuse the person descriptions of make_jobs_batch2.py, swap the clothes
PS = ("Warm painted storybook illustration in the style of a lush fantasy village game, soft painterly brushwork with gentle realistic proportions, golden-hour rim light. "
      "Head-and-shoulders portrait of a {d} centered in frame facing the camera at a slight three-quarter angle, shoulders cropped at the bottom edge, "
      "against a plain soft warm cream-beige blurred background. No text, no frame, no border.")
src = pathlib.Path(__file__).parent / "make_jobs_batch2.py"
code = src.read_text().split("jobs = []")[0].replace('J = pathlib.Path(r"C:/PythonProjekte/flux3-klein/jobs")', "J = None")
ns = {}
exec(code, ns)
base = ns["P"]
CL = {
"early_modern": {"f": "wearing a {c} long dress with a fitted bodice, white lace collar and a white cap", "m": "wearing a {c} doublet with a white ruffled collar and a wide-brimmed felt hat", "cf": "wearing a {c} dress with a white lace collar", "cm": "wearing a {c} doublet over a white shirt and a small cap"},
"industrial": {"f": "wearing a {c} high-necked Victorian dress with a cinched waist and a small bonnet", "m": "wearing a {c} waistcoat, white shirt, dark frock coat and a bowler hat", "cf": "wearing a {c} pinafore dress with a white collar and hair ribbon", "cm": "wearing a {c} flat cap, waistcoat and rolled shirt sleeves"},
"modern": {"f": "wearing a {c} casual modern blouse and cardigan", "m": "wearing a {c} modern button-up shirt and jacket", "cf": "wearing a {c} modern hoodie", "cm": "wearing a {c} modern t-shirt and zip jacket"},
}
COL = ["blue", "green", "mustard-yellow", "rust-red", "plum", "teal"]
KIND = {"child_f": "cf", "child_m": "cm", "adult_f": "f", "adult_m": "m", "elder_f": "f", "elder_m": "m"}
for era, cl in CL.items():
    jobs = []
    for g, ds in base.items():
        for i, d in enumerate(ds, 1):
            desc = re.split(r",? wearing ", d)[0] + ", " + cl[KIND[g]].format(c=COL[(i - 1) % 6])
            jobs.append(dict(name=f"portrait_{era}_{g}_{i}", prompt=PS.format(d=desc), seeds=[7 + i], width=512, height=512))
    json.dump(jobs, open(J / f"gq_P1_{era}.json", "w"), indent=1)
print("ok")
