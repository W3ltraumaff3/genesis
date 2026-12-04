class_name VillagerEra
extends RefCounted
## Villagers dress for their town's era (plans/PROGRESSION_PLAN.md: medieval
## stages 1-5, early modern 6, industrial 7, electric 8, modern 9-10).
##
## The era comes from ONE helper, era_for_stage() (stage index 0..9 -> era),
## fed by the town's stage (today `Town.tier`). Elders may keep the clothes of
## the era before. dress() turns a medieval look (VillagerLook.make) into the
## era's wardrobe, by person seed and job: workers in work clothes,
## merchants and officials smarter. It only changes palette slots, hats, bags,
## the garment cut and the style flags; the meshes stay the kit's (see
## KitCharacterLibrary.body_meshes() and villager.gdshader).

const ERAS: Array[String] = ["medieval", "early_modern", "industrial", "electric", "modern"]
## Era of each stage (index == stage index, plan §2).
const STAGE_ERAS: Array[String] = ["medieval", "medieval", "medieval", "medieval", "medieval", "early_modern",
	"industrial", "electric", "modern", "modern"]
## Share of elders who still dress like the era before.
const ELDER_LAG := 0.55

## Style flags (look["style"], shader `style.x`); keep in sync with villager.gdshader.
const F_HEM_TOP := 1        ## tunic hem / short skirt in the top colour
const F_HEM_ACCENT := 2     ## ... in the accent colour (jacket, waistcoat)
const F_HEM_BOTTOM := 4     ## ... in the bottom colour (shirt tucked in)
const F_JACKET := 8         ## sleeves and torso in the accent colour, shirt only in a front V
const F_TIE := 16           ## a tie (hat2 colour) down the shirt front
const F_KNEE := 32          ## legs below the knee in the shin colour (breeches + stockings, shorts)
const F_LEGS_SHIN := 64     ## all legs in the shin colour (stockings under a short skirt)
const F_STRIPES := 128      ## horizontal stripes on the top (hat2 colour)
const F_PLAID := 256        ## checked shirt (hat2 colour)

## Hats built in code (VillagerAccessories) on top of the kit's.
const NEW_HATS: Array[String] = ["tricorn", "bonnet", "top_hat", "bowler", "fedora", "flat_cap", "cloche", "hard_hat", "beanie"]

## Jobs dressed smartly (merchants, officials, scholars); unknown jobs count as work.
const SMART: Array[String] = ["merchant", "teacher", "clerk", "official", "banker", "scholar", "librarian", "professor",
	"researcher", "engineer", "trader", "shopkeeper", "mayor", "lawyer", "manager"]
const CARE: Array[String] = ["healer", "doctor", "nurse"]

## The world the valley shows (set by ValleyPeople.setup), so the UI picks era portraits.
static var world: World
## Tools and tests: dress everyone for this era ("" = from the towns).
static var force_era := ""


## THE stage -> era mapping (stage index 0..9; beyond the table the last era).
static func era_for_stage(stage_index: int) -> String:
	return STAGE_ERAS[clampi(stage_index, 0, STAGE_ERAS.size() - 1)]


## Stage index of a town (the progression stream keeps it in `tier`).
static func stage_of(town: Town) -> int:
	return town.tier if town != null else 0


static func era_index(era: String) -> int:
	return maxi(0, ERAS.find(era))


## Era of a town; people outside any town follow the most advanced town.
static func town_era(w: World, town_id: int) -> String:
	if force_era != "":
		return force_era
	if w == null:
		return ERAS[0]
	var t: Town = w.towns.get(town_id)
	if t != null:
		return era_for_stage(stage_of(t))
	var best := 0
	for id in w.towns:
		best = maxi(best, stage_of(w.towns[id]))
	return era_for_stage(best)


## Elders may lag one era behind (deterministic by seed).
static func person_era(era: String, stage: int, appearance_seed: int) -> String:
	var i := era_index(era)
	if stage == Person.Stage.ELDER and i > 0 and float((absi(appearance_seed) / 13) % 100) < ELDER_LAG * 100.0:
		return ERAS[i - 1]
	return ERAS[i]


static func era_of(w: World, p: Person) -> String:
	return person_era(town_era(w, p.town_id), p.stage, p.appearance_seed)


## "worker", "smart", "care", "clergy", "baker" or "none".
static func job_class(profession: String) -> String:
	if profession == "":
		return "none"
	if profession == "priest":
		return "clergy"
	if profession == "baker":
		return "baker"
	if SMART.has(profession):
		return "smart"
	if CARE.has(profession):
		return "care"
	return "worker"


# --- portraits ---------------------------------------------------------------------

const PORTRAITS := "res://assets/portraits/"
## Era portrait folders to try, nearest first (P1 has no electric set: the
## industrial one is closer to the 1920s than jeans).
const PORTRAIT_FALLBACK := {
	"early_modern": ["early_modern"], "industrial": ["industrial", "early_modern"],
	"electric": ["electric", "industrial", "modern"], "modern": ["modern", "electric"],
}


## Painted portrait path for a person's group/variant in an era: the era
## folder when it has the file, else the medieval set (always present).
static func portrait_path(group: String, n: int, era: String) -> String:
	var file := "%s_%d.png" % [group, n]
	for dir in PORTRAIT_FALLBACK.get(era, []):
		var path := "%s%s/%s" % [PORTRAITS, dir, file]
		if ResourceLoader.exists(path):
			return path
	return PORTRAITS + file


## Portrait era of a person in the shown world (same rule as the 3D look).
static func portrait_era(p: Person) -> String:
	return era_of(world, p) if p != null else ERAS[0]


# --- wardrobe ----------------------------------------------------------------------

const K := {
	"white": Color("#eeeae2"), "offwhite": Color("#e2dbc8"), "cream": Color("#e6dcc2"), "linen": Color("#d9cfb8"),
	"black": Color("#26231f"), "charcoal": Color("#3a3a3e"), "grey": Color("#6e6e70"), "lightgrey": Color("#a4a4a2"),
	"navy": Color("#28334e"), "darkblue": Color("#2e3f66"), "royal": Color("#34509a"), "sky": Color("#7fa6cf"),
	"paleblue": Color("#b7c9de"), "brown": Color("#5a4030"), "darkbrown": Color("#3e2c22"), "tan": Color("#a8875e"),
	"camel": Color("#b48c5c"), "khaki": Color("#a99a72"), "buff": Color("#c8b48a"), "olive": Color("#5b6236"),
	"bottle": Color("#2c4a36"), "forest": Color("#2f5a3a"), "sage": Color("#8fa385"), "mint": Color("#9fd3b8"),
	"teal": Color("#2f6f72"), "burgundy": Color("#6a2430"), "red": Color("#b8332e"), "rust": Color("#9a4a2a"),
	"coral": Color("#e3785e"), "rose": Color("#b8737a"), "dustyrose": Color("#c99498"), "pink": Color("#e89ab4"),
	"plum": Color("#5e3050"), "lavender": Color("#a796c8"), "purple": Color("#6a4a9a"), "mustard": Color("#c49a32"),
	"gold": Color("#c9a040"), "yellow": Color("#e2c04a"), "orange": Color("#d8752e"), "hivis": Color("#d8e23a"),
	"hivisorange": Color("#ec7a22"), "indigo": Color("#2e3a5c"), "denim": Color("#4a6288"), "lightdenim": Color("#7c95b8"),
	"tweed": Color("#6b5d48"), "stocking": Color("#c9ab8e"), "powder": Color("#9fb6d8"), "maroon": Color("#5a2228"),
}


static func _k(names: Array) -> Array[Color]:
	var out: Array[Color] = []
	for n in names:
		out.append(K[n])
	return out


static func _pick(rng: RandomNumberGenerator, names: Array) -> Color:
	return K[names[rng.randi_range(0, names.size() - 1)]]


static func _vary(c: Color, rng: RandomNumberGenerator) -> Color:
	return Color.from_hsv(fposmod(c.h + rng.randf_range(-0.012, 0.012), 1.0), clampf(c.s * rng.randf_range(0.9, 1.08), 0.0, 1.0),
		clampf(c.v * rng.randf_range(0.92, 1.06), 0.0, 1.0))


## Dresses a medieval look (VillagerLook.make) for `era`. Medieval leaves it unchanged.
static func dress(look: Dictionary, era: String, stage: int, sex: int, profession: String, appearance_seed: int) -> void:
	look["era"] = era
	look["cut"] = ""
	look["style"] = 0
	look["bag"] = ""
	var e := era_index(era)
	if e == 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([appearance_seed, era])
	var ctx := {
		"rng": rng, "female": sex == Person.Sex.FEMALE, "stage": stage, "prof": profession,
		"job": job_class(profession) if stage >= Person.Stage.TEEN else "none",
		"kid": stage <= Person.Stage.CHILD, "skin": look["skin"],
	}
	# Every later era decides hats, aprons and sleeves anew; faces, hair and beards stay.
	look["hat"] = ""
	look["apron"] = 0
	look["rolled"] = false
	if stage == Person.Stage.BABY:
		look["top"] = _pick(rng, [["white", "cream"], ["white", "cream"], ["white", "paleblue", "cream"],
			["white", "paleblue", "dustyrose"], ["pink", "sky", "mint", "yellow", "white", "lavender"]][e])
		look["accent"] = look["top"]
		look["bottom"] = (look["top"] as Color).darkened(0.08)
		return
	match era:
		"early_modern":
			_early_modern(look, ctx)
		"industrial":
			_industrial(look, ctx)
		"electric":
			_electric(look, ctx)
		_:
			_modern(look, ctx)
	_finish(look, ctx)


## Shared rules after an era's wardrobe: hat colours, hidden belts, jitter.
static func _finish(look: Dictionary, ctx: Dictionary) -> void:
	var rng: RandomNumberGenerator = ctx["rng"]
	for k in ["top", "accent", "bottom"]:
		look[k] = _vary(look[k], rng)
	var style := int(look["style"])
	if style & F_JACKET:
		look["belt"] = (look["accent"] as Color).darkened(0.12)
	if str(look["outfit"]) == "robe" and str(look["cut"]) == "coat":
		look["belt"] = (look["top"] as Color).darkened(0.1)
	if not look.has("hat2_set"):
		var hat := str(look["hat"])
		if hat in ["top_hat", "bowler", "fedora"]:
			look["hat2_color"] = (look["hat_color"] as Color).darkened(0.45)
		elif hat == "tricorn" and ctx["job"] == "smart":
			look["hat2_color"] = K["gold"]
	look.erase("hat2_set")
	if str(look["hat"]) == "straw":
		look["hat_color"] = Color("#dcbf7a")
	# The bag hangs from the belt colour (leather).
	if str(look["bag"]) in ["satchel", "handbag"] and not look.has("bag_set"):
		look["belt"] = _pick(rng, ["darkbrown", "brown", "black", "tan"]) if not (style & F_JACKET) else look["belt"]
	look.erase("bag_set")
	if bool(look.get("shawl", false)) and str(look["outfit"]) != "dress":
		look["shawl"] = false


static func _hat(look: Dictionary, name: String, color: Color) -> void:
	look["hat"] = name
	look["hat_color"] = color


static func _second(look: Dictionary, color: Color) -> void:
	look["hat2_color"] = color
	look["hat2_set"] = true


## 18th century: waistcoats, breeches and stockings, frock coats, long skirts with stays, bonnets, tricorns.
static func _early_modern(look: Dictionary, ctx: Dictionary) -> void:
	var rng: RandomNumberGenerator = ctx["rng"]
	var job: String = ctx["job"]
	var prof: String = ctx["prof"]
	if ctx["female"]:
		look["outfit"] = "dress" if job != "clergy" else "robe"
		look["top"] = _pick(rng, ["white", "cream", "linen", "offwhite"])
		var smart: bool = job == "smart" or job == "care"
		look["bottom"] = _pick(rng, ["darkblue", "burgundy", "bottle", "plum", "gold"] if smart else ["rose", "indigo", "brown", "olive", "denim", "rust", "tan", "sage"])
		look["accent"] = (look["bottom"] as Color).darkened(0.1) if smart or rng.randf() < 0.4 else _pick(rng, ["darkblue", "red", "brown", "bottle", "plum", "mustard"])
		look["shin"] = look["shoes"]
		if not smart and not ctx["kid"] and rng.randf() < 0.6 or job == "baker":
			look["apron"] = 1 if rng.randf() < 0.7 else 3
			look["apron_color"] = _pick(rng, ["white", "linen", "cream"])
		elif ctx["kid"] and rng.randf() < 0.45:
			look["apron"] = 3
			look["apron_color"] = K["white"]
		var r := rng.randf()
		if r < (0.45 if not ctx["kid"] else 0.25):
			_hat(look, "bonnet", _pick(rng, ["white", "cream", "linen"] if not smart else ["white", "darkblue", "burgundy"]))
			_second(look, _pick(rng, ["rose", "darkblue", "gold", "red"]))
		elif r < 0.62 and not ctx["kid"]:
			_hat(look, "coif", _pick(rng, ["white", "cream"]))
		if job == "clergy":
			look["top"] = K["black"]
			look["accent"] = K["white"]
			look["bottom"] = K["black"]
			look["hat"] = ""
		elif job == "baker":
			_hat(look, "toque", Color("#f4f1ea"))
		return
	# Men and boys.
	look["shoes"] = _pick(rng, ["black", "black", "darkbrown"])
	look["shin"] = _pick(rng, ["white", "cream", "lightgrey", "offwhite"] if job == "smart" else ["cream", "lightgrey", "grey", "offwhite", "linen"])
	look["bottom"] = _pick(rng, ["black", "buff", "brown", "darkbrown", "charcoal", "tan"])
	look["top"] = _pick(rng, ["white", "cream", "linen", "offwhite"])
	if job == "smart" or job == "care":
		# Frock coat (knee length) over a waistcoat, breeches and stockings.
		look["outfit"] = "robe"
		look["cut"] = "coat"
		look["style"] = F_KNEE | F_HEM_TOP
		look["top"] = _pick(rng, ["darkblue", "burgundy", "bottle", "brown", "plum", "grey", "navy"] if job == "smart" else ["black", "charcoal", "darkbrown"])
		look["accent"] = _pick(rng, ["cream", "gold", "offwhite", "red", "buff"]) if job == "smart" else K["charcoal"]
		look["bottom"] = (look["top"] as Color).darkened(0.15) if rng.randf() < 0.5 else K["black"]
		if rng.randf() < 0.7:
			_hat(look, "tricorn", K["black"])
		return
	if job == "clergy":
		look["outfit"] = "robe"
		look["top"] = K["black"]
		look["accent"] = K["black"].lightened(0.1)
		look["bottom"] = K["black"]
		return
	# Workers and everyone else: shirt, long waistcoat, breeches and stockings.
	look["outfit"] = "tunic"
	look["cut"] = "jacket"
	look["style"] = F_HEM_ACCENT | F_KNEE
	look["accent"] = _pick(rng, ["brown", "olive", "rust", "mustard", "bottle", "tweed", "darkblue", "maroon"])
	look["rolled"] = job == "worker" and rng.randf() < 0.5
	var r := rng.randf()
	if prof == "farmer":
		if r < 0.6:
			_hat(look, "straw", K["buff"])
		elif r < 0.85:
			_hat(look, "tricorn", _pick(rng, ["black", "darkbrown"]))
	elif prof == "miner" or prof == "woodcutter":
		if r < 0.6:
			_hat(look, "cap", _pick(rng, ["brown", "charcoal", "tweed"]))
			_second(look, (look["hat_color"] as Color).darkened(0.3))
	elif job == "baker":
		_hat(look, "toque", Color("#f4f1ea"))
		look["top"] = Color("#efe9dc")
		look["apron"] = 3
		look["apron_color"] = Color("#f6f3ec")
		look["rolled"] = true
	elif r < (0.35 if not ctx["kid"] else 0.15):
		_hat(look, "tricorn", _pick(rng, ["black", "darkbrown", "charcoal"]))
	if prof == "craftsman" or prof == "builder" and rng.randf() < 0.5:
		look["apron"] = 1 if prof == "builder" else 3
		look["apron_color"] = Color("#6a4226")


## Victorian: shirtsleeves and waistcoats, flat caps, aprons, frock coats and top hats; long dark skirts.
static func _industrial(look: Dictionary, ctx: Dictionary) -> void:
	var rng: RandomNumberGenerator = ctx["rng"]
	var job: String = ctx["job"]
	var prof: String = ctx["prof"]
	if ctx["female"]:
		look["outfit"] = "dress" if job != "clergy" else "robe"
		var smart: bool = job == "smart" or job == "care"
		look["top"] = _pick(rng, ["white", "offwhite", "paleblue", "cream", "lightgrey"])
		look["bottom"] = _pick(rng, ["burgundy", "bottle", "royal", "purple", "plum"] if smart else ["navy", "black", "brown", "plum", "bottle", "maroon", "charcoal", "tweed"])
		look["accent"] = (look["bottom"] as Color).darkened(0.08)
		if rng.randf() < 0.3:
			look["top"] = look["accent"]
		look["shin"] = look["shoes"]
		look["shoes"] = _pick(rng, ["black", "darkbrown"])
		if ctx["kid"]:
			look["bottom"] = _pick(rng, ["rose", "darkblue", "rust", "bottle", "plum", "tweed"])
			look["accent"] = look["bottom"]
			if rng.randf() < 0.6:
				look["apron"] = 3   # pinafore
				look["apron_color"] = K["white"]
		elif not smart and (job != "none" or rng.randf() < 0.5):
			look["apron"] = 1 if rng.randf() < 0.6 else 3
			look["apron_color"] = _pick(rng, ["white", "offwhite", "linen", "paleblue"])
		var r := rng.randf()
		if r < (0.35 if not ctx["kid"] else 0.2):
			_hat(look, "bonnet", _pick(rng, ["black", "navy", "cream", "brown"] if not ctx["kid"] else ["white", "cream"]))
			_second(look, _pick(rng, ["black", "burgundy", "darkblue", "cream"]))
		elif r < 0.55 and not smart and not ctx["kid"]:
			_hat(look, "scarf", _pick(rng, ["grey", "brown", "tweed", "navy", "maroon"]))
		elif smart and r < 0.8:
			look["bag"] = "handbag"
		if job == "clergy":
			look["top"] = K["black"]
			look["accent"] = K["black"]
			look["bottom"] = K["black"]
			look["hat"] = ""
		elif job == "baker":
			_hat(look, "toque", Color("#f4f1ea"))
			look["apron"] = 3
			look["apron_color"] = Color("#f6f3ec")
		return
	# Men and boys.
	look["shoes"] = _pick(rng, ["black", "darkbrown", "black"])
	look["bottom"] = _pick(rng, ["charcoal", "brown", "grey", "darkbrown", "black", "tweed"])
	look["shin"] = look["bottom"]
	look["top"] = _pick(rng, ["white", "offwhite", "paleblue", "lightgrey", "cream"])
	if job == "smart" or job == "care":
		look["outfit"] = "robe"
		look["cut"] = "coat"
		look["style"] = F_HEM_TOP
		look["top"] = _pick(rng, ["black", "charcoal", "navy", "darkbrown"])
		look["accent"] = _pick(rng, ["grey", "burgundy", "cream", "lightgrey", "gold"])
		look["bottom"] = _pick(rng, ["grey", "charcoal", "lightgrey", "black"])
		look["shin"] = look["bottom"]
		var r := rng.randf()
		if prof == "merchant" or prof == "banker" or prof == "mayor":
			if r < 0.75:
				_hat(look, "top_hat", K["black"])
		elif r < 0.6:
			_hat(look, "bowler", _pick(rng, ["black", "darkbrown", "charcoal"]))
		if job == "care" and rng.randf() < 0.5:
			look["bag"] = "satchel"
			look["belt"] = K["black"]
			look["bag_set"] = true
		return
	if job == "clergy":
		look["outfit"] = "robe"
		look["top"] = K["black"]
		look["accent"] = K["black"].lightened(0.08)
		look["bottom"] = K["black"]
		return
	look["outfit"] = "tunic"
	look["accent"] = _pick(rng, ["black", "charcoal", "brown", "grey", "tweed", "darkbrown"])
	look["rolled"] = job == "worker" and rng.randf() < 0.6
	if ctx["kid"]:
		# Knee breeches with long socks, braces or a waistcoat, a flat cap.
		look["cut"] = "short"
		look["style"] = F_HEM_BOTTOM | F_KNEE
		look["shin"] = _pick(rng, ["charcoal", "black", "grey"])
		if rng.randf() < 0.5:
			look["accent"] = look["top"]
		if rng.randf() < 0.5:
			_hat(look, "flat_cap", _pick(rng, ["grey", "tweed", "brown", "charcoal"]))
		return
	if rng.randf() < 0.25 and job != "baker":
		# Work jacket over the shirt.
		look["cut"] = "jacket"
		look["style"] = F_JACKET | F_HEM_ACCENT
		look["accent"] = _pick(rng, ["brown", "tweed", "charcoal", "navy", "darkbrown"])
		look["rolled"] = false
	else:
		look["cut"] = "short"
		look["style"] = F_HEM_BOTTOM
		if rng.randf() < 0.22:
			look["style"] = int(look["style"]) | F_STRIPES
			_second(look, _pick(rng, ["darkblue", "grey", "maroon"]))
	var r := rng.randf()
	if prof == "farmer" and r < 0.4:
		_hat(look, "straw", K["buff"])
	elif job == "baker":
		_hat(look, "toque", Color("#f4f1ea"))
		look["top"] = Color("#efe9dc")
		look["accent"] = look["top"]
		look["apron"] = 3
		look["apron_color"] = Color("#f6f3ec")
	elif r < (0.75 if job == "worker" else 0.5):
		_hat(look, "flat_cap", _pick(rng, ["grey", "tweed", "brown", "charcoal", "black"] if prof != "miner" else ["black", "charcoal"]))
	elif job == "none" and r < 0.65:
		_hat(look, "bowler", _pick(rng, ["black", "darkbrown"]))
	if prof == "craftsman" or (prof == "builder" and rng.randf() < 0.4) or (prof == "" and rng.randf() < 0.1):
		look["apron"] = 3 if prof == "craftsman" else 1
		look["apron_color"] = _pick(rng, ["darkbrown", "brown", "tan"])


## 1920s-30s: suits, ties and fedoras, overalls and newsboy caps; mid-calf dresses and cloches.
static func _electric(look: Dictionary, ctx: Dictionary) -> void:
	var rng: RandomNumberGenerator = ctx["rng"]
	var job: String = ctx["job"]
	var prof: String = ctx["prof"]
	if ctx["female"]:
		var smart: bool = job == "smart"
		if job == "clergy":
			look["outfit"] = "robe"
			look["top"] = K["black"]
			look["accent"] = K["black"]
			look["bottom"] = K["black"]
			return
		look["outfit"] = "dress"
		look["shoes"] = _pick(rng, ["black", "darkbrown", "black", "tan"])
		if ctx["kid"]:
			look["cut"] = "knee"
			look["style"] = F_LEGS_SHIN
			look["top"] = _pick(rng, ["powder", "dustyrose", "mint", "yellow", "white", "lavender", "coral"])
			look["accent"] = look["top"]
			look["bottom"] = (look["top"] as Color).darkened(0.05)
			look["shin"] = (ctx["skin"] as Color).lerp(K["white"], 0.15)
			if rng.randf() < 0.25:
				_hat(look, "headband", _pick(rng, ["red", "white", "royal", "pink"]))
			return
		look["cut"] = "midi" if rng.randf() < 0.7 or ctx["stage"] == Person.Stage.ELDER else "knee"
		look["style"] = F_LEGS_SHIN
		look["shin"] = K["stocking"].lerp(ctx["skin"], 0.35)
		if job == "care":
			look["outfit"] = "robe"
			look["cut"] = "coat"
			look["style"] = F_HEM_TOP | F_LEGS_SHIN
			look["top"] = K["white"]
			look["accent"] = K["white"]
			look["bottom"] = _pick(rng, ["grey", "navy", "charcoal"])
		elif smart and rng.randf() < 0.6:
			# Skirt suit: jacket over a blouse.
			look["style"] = F_LEGS_SHIN | F_JACKET
			look["accent"] = _pick(rng, ["navy", "charcoal", "burgundy", "tweed", "camel", "bottle"])
			look["bottom"] = look["accent"]
			look["top"] = _pick(rng, ["white", "cream", "paleblue"])
		else:
			look["top"] = _pick(rng, ["dustyrose", "sage", "cream", "navy", "burgundy", "powder", "mustard", "lavender", "teal", "rose"])
			look["accent"] = look["top"]
			look["bottom"] = (look["top"] as Color).darkened(0.06)
		if job == "worker" or job == "baker" or (job == "none" and rng.randf() < 0.3):
			look["apron"] = 1 if rng.randf() < 0.5 else 3
			look["apron_color"] = _pick(rng, ["white", "offwhite", "paleblue", "linen"])
		if job == "baker":
			_hat(look, "toque", Color("#f4f1ea"))
		elif rng.randf() < 0.55:
			_hat(look, "cloche", _pick(rng, ["black", "navy", "burgundy", "cream", "grey", "camel", "bottle"]))
			_second(look, _pick(rng, ["black", "cream", "red", "gold"]))
		if rng.randf() < (0.5 if smart else 0.25):
			look["bag"] = "handbag"
		return
	# Men and boys.
	look["outfit"] = "tunic"
	look["shoes"] = _pick(rng, ["black", "darkbrown", "black"])
	if ctx["kid"]:
		look["cut"] = "short"
		look["style"] = F_HEM_BOTTOM | F_KNEE
		look["top"] = _pick(rng, ["white", "paleblue", "cream"])
		look["accent"] = _pick(rng, ["navy", "grey", "bottle", "burgundy"]) if rng.randf() < 0.5 else look["top"]
		look["bottom"] = _pick(rng, ["grey", "navy", "brown", "charcoal"])
		look["shin"] = _pick(rng, ["grey", "navy", "charcoal"])
		if rng.randf() < 0.35:
			_hat(look, "flat_cap", _pick(rng, ["grey", "tweed", "brown"]))
		return
	if job == "clergy":
		look["outfit"] = "robe"
		look["top"] = K["black"]
		look["accent"] = K["black"].lightened(0.08)
		look["bottom"] = K["black"]
		return
	if job == "care":
		look["outfit"] = "robe"
		look["cut"] = "coat"
		look["style"] = F_HEM_TOP
		look["top"] = K["white"]
		look["accent"] = K["white"]
		look["bottom"] = _pick(rng, ["grey", "charcoal", "navy"])
		look["shin"] = look["bottom"]
		if rng.randf() < 0.5:
			look["bag"] = "satchel"
			look["belt"] = K["black"]
			look["bag_set"] = true
		return
	if job == "smart" or (job == "none" and rng.randf() < 0.35) or (ctx["stage"] == Person.Stage.ELDER and rng.randf() < 0.5):
		# Three-piece suit, tie, fedora.
		look["cut"] = "jacket"
		look["style"] = F_JACKET | F_TIE | F_HEM_ACCENT
		look["accent"] = _pick(rng, ["navy", "charcoal", "grey", "brown", "tan", "darkblue", "tweed"])
		look["bottom"] = (look["accent"] as Color).darkened(0.05)
		look["shin"] = look["bottom"]
		look["top"] = _pick(rng, ["white", "paleblue", "cream", "white"])
		var tie := _pick(rng, ["burgundy", "navy", "gold", "forest", "red", "maroon"])
		if rng.randf() < 0.65:
			_hat(look, "fedora", _pick(rng, ["grey", "brown", "black", "tan", "charcoal"]))
		elif rng.randf() < 0.3:
			_hat(look, "bowler", K["black"])
		_second(look, tie)
		if job == "smart" and rng.randf() < 0.3:
			look["bag"] = "satchel"
		return
	# Work clothes.
	look["top"] = _pick(rng, ["paleblue", "white", "offwhite", "lightgrey", "denim"])
	look["accent"] = look["top"]
	look["bottom"] = _pick(rng, ["charcoal", "brown", "grey", "navy", "khaki"])
	look["shin"] = look["bottom"]
	look["cut"] = "short"
	look["style"] = F_HEM_BOTTOM
	look["rolled"] = rng.randf() < 0.6
	var r := rng.randf()
	if job == "baker":
		_hat(look, "toque", Color("#f4f1ea"))
		look["top"] = Color("#efe9dc")
		look["accent"] = look["top"]
		look["apron"] = 3
		look["apron_color"] = Color("#f6f3ec")
		return
	if r < 0.35 and prof != "craftsman":
		# Bib overalls.
		look["apron"] = 3
		look["apron_color"] = _pick(rng, ["denim", "indigo", "lightdenim"])
		look["bottom"] = look["apron_color"]
		look["shin"] = look["bottom"]
	elif r < 0.65:
		look["accent"] = _pick(rng, ["charcoal", "brown", "tweed", "black", "grey"])   # waistcoat
	else:
		look["cut"] = "jacket"
		look["style"] = F_JACKET | F_HEM_ACCENT
		look["accent"] = _pick(rng, ["brown", "tweed", "navy", "charcoal"])
		look["rolled"] = false
	if rng.randf() < 0.2 and int(look["style"]) & F_JACKET == 0:
		look["style"] = int(look["style"]) | F_PLAID
		_second(look, _pick(rng, ["red", "navy", "forest"]))
	var h := rng.randf()
	if prof == "farmer" and h < 0.45:
		_hat(look, "straw", K["buff"])
	elif prof == "miner" and h < 0.6:
		_hat(look, "hard_hat", _pick(rng, ["brown", "darkbrown", "black"]))
	elif h < 0.65:
		_hat(look, "flat_cap", _pick(rng, ["grey", "tweed", "brown", "charcoal", "black"]))
	if prof == "craftsman":
		look["apron"] = 3
		look["apron_color"] = _pick(rng, ["darkbrown", "brown", "tan"])


## Today: t-shirts and jeans, jackets and hoodies, suits for business, hard hats and hi-vis for the trades.
static func _modern(look: Dictionary, ctx: Dictionary) -> void:
	var rng: RandomNumberGenerator = ctx["rng"]
	var job: String = ctx["job"]
	var prof: String = ctx["prof"]
	var female: bool = ctx["female"]
	var kid: bool = ctx["kid"]
	var elder: bool = ctx["stage"] == Person.Stage.ELDER
	var tees := ["white", "black", "grey", "navy", "red", "forest", "sky", "mustard", "burgundy", "orange", "teal", "lightgrey"]
	if kid:
		tees = ["red", "yellow", "sky", "mint", "orange", "royal", "pink", "lavender", "coral", "white", "forest"]
	elif elder:
		tees = ["lightgrey", "navy", "sage", "camel", "paleblue", "burgundy", "cream"]
	var jeans := ["indigo", "denim", "lightdenim", "black", "charcoal", "denim"]
	look["outfit"] = "dress" if female else "tunic"
	look["top"] = _pick(rng, tees)
	look["accent"] = look["top"]
	look["bottom"] = _pick(rng, jeans) if rng.randf() < 0.75 or kid else _pick(rng, ["khaki", "camel", "grey", "navy"])
	look["shin"] = look["bottom"]
	look["shoes"] = _pick(rng, ["white", "lightgrey", "black", "navy", "white", "red"] if not elder else ["darkbrown", "black", "tan"])
	look["rolled"] = rng.randf() < (0.75 if not elder else 0.3)
	var style := F_HEM_TOP
	var cut := "short" if not female else "pants"
	if rng.randf() < 0.15 and not elder:
		style |= F_STRIPES
		_second(look, _pick(rng, ["white", "navy", "black", "red"]))
	if female:
		var r := rng.randf()
		if r < (0.3 if not kid else 0.45):
			cut = "knee"
			style = F_LEGS_SHIN
			look["bottom"] = _pick(rng, ["denim", "black", "navy", "burgundy", "camel", "forest", "rose", "pink", "yellow"] if not kid else ["pink", "red", "royal", "yellow", "purple", "denim"])
			look["shin"] = (ctx["skin"] as Color) if rng.randf() < 0.65 or kid else K["black"]
		elif r < 0.45 and not kid:
			cut = "midi"
			style = F_LEGS_SHIN
			look["top"] = _pick(rng, ["navy", "forest", "burgundy", "rose", "mustard", "teal", "black", "sage"])
			look["accent"] = look["top"]
			look["bottom"] = (look["top"] as Color).darkened(0.05)
			look["shin"] = ctx["skin"]
		elif kid:
			look["bottom"] = _pick(rng, ["pink", "purple", "denim", "black", "lightdenim", "navy"])
			look["shin"] = look["bottom"]
	elif kid and rng.randf() < 0.5:
		style |= F_KNEE   # shorts
		look["shin"] = ctx["skin"]
	if job == "smart" or (job == "none" and not kid and rng.randf() < 0.08):
		# Business wear.
		var suit := _pick(rng, ["navy", "charcoal", "black", "grey", "darkblue"] if not female else ["navy", "black", "charcoal", "burgundy", "camel", "grey"])
		look["accent"] = suit
		look["top"] = _pick(rng, ["white", "paleblue", "white", "cream"] if not female else ["white", "cream", "paleblue", "dustyrose"])
		look["shoes"] = _pick(rng, ["black", "darkbrown"])
		look["rolled"] = false
		if female:
			cut = "knee" if rng.randf() < 0.5 else "pants"
			style = F_JACKET | (F_LEGS_SHIN if cut == "knee" else F_HEM_ACCENT)
			look["bottom"] = suit if rng.randf() < 0.7 else K["black"]
			look["shin"] = (ctx["skin"] as Color).lerp(K["stocking"], 0.3) if cut == "knee" else look["bottom"]
			if rng.randf() < 0.55:
				look["bag"] = "handbag"
		else:
			cut = "jacket"
			style = F_JACKET | F_HEM_ACCENT
			look["bottom"] = suit
			look["shin"] = suit
			if rng.randf() < 0.6:
				style |= F_TIE
				_second(look, _pick(rng, ["burgundy", "navy", "royal", "red", "forest", "lightgrey"]))
			if rng.randf() < 0.25:
				look["bag"] = "satchel"
				look["belt"] = K["black"]
				look["bag_set"] = true
	elif job == "care":
		# White coat over scrubs.
		look["outfit"] = "robe"
		cut = "coat"
		style = F_HEM_TOP
		look["top"] = K["white"]
		look["accent"] = K["white"]
		look["bottom"] = _pick(rng, ["sky", "mint", "navy", "teal"])
		look["shin"] = look["bottom"]
		look["rolled"] = false
	elif job == "clergy":
		look["outfit"] = "robe"
		cut = ""
		style = 0
		look["top"] = K["black"]
		look["accent"] = K["black"].lightened(0.1)
		look["bottom"] = K["black"]
		look["rolled"] = false
	elif job == "baker":
		_hat(look, "toque", Color("#f4f1ea"))
		look["top"] = K["white"]
		look["accent"] = K["white"]
		look["apron"] = 3
		look["apron_color"] = Color("#f6f3ec")
		look["bottom"] = _pick(rng, ["charcoal", "black", "grey"])
		look["shin"] = look["bottom"]
		style &= ~F_STRIPES
	elif job == "worker":
		if prof == "builder" or prof == "miner":
			_hat(look, "hard_hat", _pick(rng, ["yellow", "orange", "white", "yellow"]) if prof == "builder" else _pick(rng, ["white", "yellow"]))
			_second(look, (look["hat_color"] as Color).darkened(0.2))
			look["accent"] = _pick(rng, ["hivis", "hivisorange"])   # hi-vis vest
			look["top"] = _pick(rng, ["grey", "navy", "black", "lightgrey"])
			style &= ~F_STRIPES
			if prof == "miner":
				look["top"] = _pick(rng, ["navy", "hivisorange", "charcoal"])
				look["bottom"] = look["top"] if rng.randf() < 0.7 else K["navy"]
				look["shin"] = look["bottom"]
			else:
				look["bottom"] = _pick(rng, ["navy", "grey", "khaki", "denim", "charcoal"])
				look["shin"] = look["bottom"]
			look["shoes"] = _pick(rng, ["darkbrown", "black", "tan"])
			if female:
				cut = "pants"
				style = F_HEM_ACCENT
		elif prof == "farmer" or prof == "woodcutter":
			style = (style & ~F_STRIPES) | F_PLAID
			look["top"] = _pick(rng, ["red", "forest", "darkblue", "mustard"] if prof == "woodcutter" else ["red", "royal", "forest", "lightgrey", "teal"])
			look["accent"] = look["top"]
			_second(look, _pick(rng, ["black", "navy", "white"]))
			look["rolled"] = rng.randf() < 0.4
			look["shoes"] = _pick(rng, ["darkbrown", "tan", "black"])
			if female:
				cut = "pants"
				style = F_HEM_TOP | F_PLAID
				look["bottom"] = _pick(rng, ["denim", "indigo"])
				look["shin"] = look["bottom"]
			var h := rng.randf()
			if prof == "woodcutter" and h < 0.5:
				_hat(look, "beanie", _pick(rng, ["orange", "charcoal", "red", "olive"]))
			elif prof == "farmer" and h < 0.5:
				_hat(look, "cap", _pick(rng, ["red", "forest", "navy", "khaki", "white"]))
			elif prof == "farmer" and h < 0.7:
				_hat(look, "straw", K["buff"])
			if prof == "farmer" and rng.randf() < 0.3:
				look["apron"] = 3   # bib overalls
				look["apron_color"] = _pick(rng, ["denim", "indigo"])
				look["bottom"] = look["apron_color"]
				look["shin"] = look["bottom"]
		else:
			if rng.randf() < 0.7:
				look["apron"] = 3
				look["apron_color"] = _pick(rng, ["darkbrown", "denim", "charcoal", "tan"])
			if rng.randf() < 0.2:
				_hat(look, "cap", _pick(rng, ["navy", "black", "grey"]))
			if female:
				cut = "pants"
				style = F_HEM_TOP
	else:
		# Casual: maybe an open jacket or hoodie, a cap, a beanie, a bag.
		if rng.randf() < (0.3 if not elder else 0.45):
			style = (style & ~(F_HEM_TOP | F_STRIPES)) | F_JACKET | F_HEM_ACCENT if cut != "knee" and cut != "midi" else style | F_JACKET
			look["accent"] = _pick(rng, ["denim", "black", "olive", "navy", "grey", "camel", "burgundy"] if not elder else ["camel", "lightgrey", "navy", "maroon", "sage"])
			look["rolled"] = false
		var h := rng.randf()
		if not female and h < (0.15 if not kid else 0.25):
			_hat(look, "cap", _pick(rng, ["red", "navy", "black", "royal", "white", "forest"]))
			if not look.has("hat2_set"):
				_second(look, (look["hat_color"] as Color).darkened(0.3))
		elif h < 0.25 and not elder:
			_hat(look, "beanie", _pick(rng, ["charcoal", "red", "mustard", "navy", "forest", "pink"]))
			_second(look, (look["hat_color"] as Color).darkened(0.15))
		elif elder and not female and h < 0.35:
			_hat(look, "flat_cap", _pick(rng, ["grey", "tweed", "brown"]))
		var b := rng.randf()
		if (kid or ctx["stage"] == Person.Stage.TEEN) and b < 0.45:
			look["bag"] = "backpack"
			if not look.has("hat2_set"):
				_second(look, _pick(rng, ["red", "royal", "yellow", "black", "pink", "forest", "orange"]))
		elif female and not kid and b < 0.35:
			look["bag"] = "handbag"
		elif not kid and b < 0.12:
			look["bag"] = "backpack"
			if not look.has("hat2_set"):
				_second(look, _pick(rng, ["black", "charcoal", "navy", "olive"]))
	if ctx["stage"] >= Person.Stage.ADULT and str(look.get("beard", "")) == "" and rng.randf() < (0.15 if not elder else 0.4):
		look["beard"] = "glasses"
	look["cut"] = cut
	look["style"] = style
