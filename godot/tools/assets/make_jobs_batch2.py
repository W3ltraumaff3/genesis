"""Write Flux jobs for portraits, icons, menu/loading art and event cards."""
import json, pathlib
J = pathlib.Path(r"C:/PythonProjekte/flux3-klein/jobs")
PS = ("Warm painted storybook illustration in the style of a lush fantasy village game, soft painterly brushwork with gentle realistic proportions, golden-hour rim light. "
      "Head-and-shoulders portrait of a {d} centered in frame facing the camera at a slight three-quarter angle, shoulders cropped at the bottom edge, "
      "against a plain soft warm cream-beige blurred background. No text, no frame, no border.")
P = {
"child_f": ["girl about 7 years old with fair skin, freckles and two brown braids tied with red ribbons, wearing a cream linen smock with a green bodice",
 "girl about 9 years old with dark brown skin, round cheeks and curly black hair held by a yellow headband, wearing a rust-orange tunic",
 "girl about 6 years old with olive skin, short wavy chestnut hair and gap-toothed smile, wearing a blue wool dress with a white collar",
 "girl about 10 years old with light tan skin, straight black hair in a high ponytail, wearing a mustard-yellow linen dress and a small flower in her hair",
 "girl about 8 years old with pale skin, wavy red hair and green eyes, wearing a moss-green hooded cape over a cream shirt",
 "girl about 11 years old with medium brown skin, long braided dark hair, wearing a plum wool dress with an apron"],
"child_m": ["boy about 8 years old with fair skin, messy blond hair and a smudge of dirt on his cheek, wearing a brown linen shirt with rolled sleeves",
 "boy about 10 years old with dark brown skin, short black curly hair, wearing a green vest over a cream shirt",
 "boy about 7 years old with olive skin, shaggy dark brown hair and big brown eyes, wearing a rust-red tunic",
 "boy about 11 years old with light tan skin, straight black hair and a straw hat tipped back, wearing a blue linen shirt",
 "boy about 9 years old with pale freckled skin, ginger hair, wearing a grey wool jerkin over a white shirt",
 "boy about 6 years old with medium brown skin, tiny curls and a cheerful grin, wearing an ochre smock"],
"adult_f": ["woman about 30 years old with fair skin, auburn hair in a loose bun and a cream linen headscarf, wearing a blue dress with a laced bodice and white apron",
 "woman about 35 years old with dark brown skin, black hair in a wrapped golden-yellow headcloth, wearing a deep green dress and an apron",
 "woman about 28 years old with olive skin, long wavy black hair braided over one shoulder, wearing a terracotta-red bodice over a white blouse",
 "woman about 40 years old with light tan skin, short grey-streaked brown hair, wearing a brown wool dress with rolled sleeves and flour on her forearm",
 "woman about 32 years old with pale skin, blond braids pinned up in a crown, wearing a sage-green dress with embroidered trim",
 "woman about 38 years old with medium brown skin, thick curly hair under a plum headscarf, wearing a mustard apron over a cream dress"],
"adult_m": ["man about 35 years old with fair skin, short brown beard and a battered straw hat, wearing a cream linen shirt, brown vest and rolled sleeves",
 "man about 40 years old with dark brown skin, short black hair and a trimmed beard, wearing a blue wool tunic and a leather apron",
 "man about 30 years old with olive skin, tousled dark hair and stubble, wearing a rust-red jerkin over a white shirt",
 "man about 45 years old with light tan skin, broad face, black hair tied back, thick moustache, wearing a green hooded tunic",
 "man about 33 years old with pale freckled skin, ginger hair and beard, wearing a grey-brown wool coat with a wooden toggle collar",
 "man about 38 years old with medium brown skin, shaved head and warm smile, wearing a sleeveless brown leather vest over a cream shirt"],
"elder_f": ["elderly woman about 70 years old with fair wrinkled skin, white hair in a low bun and a lavender shawl, kind pale blue eyes, wearing a grey dress",
 "elderly woman about 75 years old with dark brown wrinkled skin, short white curly hair and round spectacles, wearing a deep red shawl over a cream blouse",
 "elderly woman about 68 years old with olive skin, silver hair under a cream cap, laugh lines, wearing a sage-green shawl",
 "elderly woman about 80 years old with light tan skin, thin white braid, bright dark eyes, wearing a brown woolen cloak with a wooden brooch",
 "elderly woman about 72 years old with pale rosy skin, fluffy white hair and a blue headscarf, wearing a mustard wool wrap",
 "elderly woman about 77 years old with medium brown skin, white hair pulled back, strong cheekbones, wearing a plum shawl"],
"elder_m": ["elderly man about 70 years old with fair weathered skin, white bushy beard and bald head, twinkling blue eyes, wearing a brown wool coat",
 "elderly man about 75 years old with dark brown wrinkled skin, short white hair and white stubble, wearing a green vest over a cream shirt",
 "elderly man about 80 years old with olive skin, long white moustache and a flat grey cap, wearing a blue tunic",
 "elderly man about 68 years old with light tan skin, grey hair swept back, thick eyebrows, wearing a rust-brown hooded cloak",
 "elderly man about 72 years old with pale ruddy skin, curly white hair and a full white beard, wearing a grey wool robe with a rope belt",
 "elderly man about 78 years old with medium brown skin, bald with white side hair, kind smile, wearing a patched ochre jerkin"],
}
jobs = []
for g, ds in P.items():
    for i, d in enumerate(ds, 1):
        jobs.append(dict(name=f"portrait_{g}_{i}", prompt=PS.format(d=d), seeds=[7 + i], width=512, height=512))
IS = ("Painted storybook game icon of {d}, a single object centered and filling most of the frame, seen from a slightly raised three-quarter angle, warm painterly style with rich colors and soft golden light "
      "matching a lush medieval fantasy village, clean readable silhouette, set against a plain pure white background with no shadow on the ground, no text, no border.")
I = {
"road_dirt": "a short curved stretch of packed brown dirt road with wheel ruts and small tufts of grass at the edges",
"cottage": "a small cozy cottage with cream plaster walls, dark timber framing, a terracotta tile roof, a small chimney with a wisp of smoke and flower boxes under the window",
"farm_field": "a small square plot of golden wheat with a wooden fence and a little scarecrow",
"woodcutter": "a woodcutter's lodge, a small timber hut with a steep mossy roof, a stack of split logs and an axe stuck in a chopping block",
"well": "a round stone village well with a little wooden roof, a rope and a wooden bucket",
"storehouse": "a long wooden storehouse barn with a terracotta roof and open double doors showing sacks and crates inside",
"shrine": "a small stone wayside shrine with a peaked roof, a glowing golden candle and a few blue flowers at its base",
"quarry": "a rocky quarry face with grey and tan stone blocks, a pickaxe and a small wooden crane",
"workshop": "a craftsman's workshop, a timber building with a terracotta roof, an anvil, a workbench with tools and a hanging blank sign",
"mill_bakery": "a stone mill and bakery with a wooden waterwheel, a terracotta roof and warm glowing oven opening with loaves of bread beside it",
"market": "a market stall with a red and cream striped awning and crates of apples, cabbages and bread",
"tavern": "a two-storey tavern with half-timbered walls, a terracotta roof, glowing warm windows, a hanging blank wooden sign and a barrel at the door",
"healer": "a healer's hut with a thatched roof, hanging bundles of herbs, a herb garden and a small stone mortar",
"house": "a larger two-storey village house with cream plaster, dark timber framing, a terracotta roof and two chimneys",
"townhouse": "a tall three-storey townhouse with half-timbered upper floors, a terracotta tile roof, balcony flower boxes and a stone ground floor",
"school": "a village schoolhouse with a small bell tower, terracotta roof, and a little bench with an open book outside",
"chapel": "a stone chapel with a bell tower topped by a golden cross, a glowing golden arched window and a terracotta roof",
"town_hall": "a grand town hall with stone ground floor, half-timbered upper floor, a clock tower, blue banners and a wide stone stair",
"road_paved": "a short curved stretch of cobblestone paved road in warm grey and tan stones with small moss tufts at the edges",
"garden": "a small tidy kitchen garden with raised wooden beds of cabbages, carrots and flowers and a tiny wooden fence",
"fountain": "a round stone fountain with a central pillar, tiered basin and sparkling water, with flowers around its base",
"lantern": "a wooden post with an iron bracket holding a glowing warm lantern",
"bench": "a rustic wooden park bench with a back rest, with a few flowers beside it",
"flower_bed": "a round bed of lavender, white daisies and yellow flowers edged by small stones",
"food": "a woven wicker basket filled with bread loaves, red apples, carrots and a wedge of cheese",
"wood": "a neat stack of cut logs with golden ends, tied with a rope, with an axe leaning on it",
"stone": "a pile of rough grey-tan hewn stone blocks with a mallet and chisel",
"tools": "a hammer, a saw and a pickaxe crossed on a small wooden board",
"coins": "a small heap of shiny golden coins spilling out of a little brown leather pouch",
"faith": "a softly glowing golden orb of light with a gentle radiance and a few floating sparkles above two cupped hands",
}
for k, d in I.items():
    jobs.append(dict(name=f"icon_{k}", prompt=IS.format(d=d), seeds=[3], width=512, height=512))
AS = ("Warm painted storybook illustration in the style of a lush fantasy village game, rich saturated colors, golden-hour light, terracotta tile roofs, cream plaster, dark timber, flowers, painterly realism, no text, no letters, no banners with writing. ")
art = [("art_menu", "Wide panoramic view of a green valley village at golden hour: in the foreground wildflowers of purple lavender and white daisies and boulders; in the midground a cobbled square with market stalls, half-timbered cottages with terracotta roofs and smoking chimneys, a stone chapel with a bell tower on a hill terrace; a wheat field with wooden fence on the left; a stone arched bridge over a clear river with a watermill on the right; in the background rolling green hills, a waterfall, soft mist and a distant castle under a pink and orange sunset sky with glowing clouds. The left third of the frame is calmer with soft hills and sky.", 1792, 768),
       ("art_loading", "Painted view of a winding dirt path leading toward a small village with terracotta roofs and a chapel tower nestled between green hills at sunrise, a lone traveler with a walking stick and a pack seen from behind on the path in the foreground, wildflowers along the path, soft pink and gold sky, long gentle light.", 1792, 768)]
for n, d, w, h in art:
    jobs.append(dict(name=n, prompt=AS + d, seeds=[1], width=w, height=h))
cards = {"arrival": "a family of settlers with a loaded wooden handcart, a mother, a father, two children and a dog arriving along a dirt road toward a small village at golden hour, hopeful faces",
"wedding": "a village wedding outside a stone chapel, a bride in a cream dress with a flower crown and a groom in a green vest, villagers throwing flower petals, ribbons and bunting",
"birth": "a candlelit cottage room with a tired smiling mother in a wooden bed holding a newborn baby wrapped in a cream blanket, a midwife and a father at her side, warm golden light from a window",
"funeral": "a quiet hillside graveyard at dusk with villagers in dark muted clothes gathered around a simple wooden coffin under an old oak tree, soft blue and amber light, candles and white flowers",
"feud": "two village men in heated argument across a wooden fence in a dirt lane, pointing fingers, neighbors watching from doorways, a tipped-over basket of vegetables, tense warm evening light",
"festival": "a village harvest festival on the cobbled square at dusk with colorful bunting, glowing lanterns, dancing villagers, a long table of food, musicians with a fiddle and drum",
"tierup": "a small village growing into a town at sunrise, a new stone town hall and cobbled streets with a golden shaft of light breaking through the clouds over the rooftops, villagers cheering",
"harvest": "villagers harvesting golden wheat in a sunlit field, men and women with scythes and sheaves, a loaded hay cart pulled by an ox, baskets of pumpkins and apples in the foreground",
"petition": "a worried villager in a brown tunic with hat in hands kneeling humbly before a glowing golden light on a hillside shrine at dusk, other villagers praying behind, candles and wildflowers"}
for k, d in cards.items():
    jobs.append(dict(name=f"card_{k}", prompt=AS + "Scene: " + d + ".", seeds=[1], width=1024, height=640))
json.dump(jobs, open(J / "genesis_batch2.json", "w"), indent=1)
print(len(jobs))
