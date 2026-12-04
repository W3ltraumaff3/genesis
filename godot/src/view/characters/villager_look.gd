class_name VillagerLook
extends RefCounted
## Deterministic appearance of a villager, independent of which character
## assets render it. The register portrait is chosen by the same rule as
## UiIcons.portrait() (group from stage and sex, variant 1 + |seed| % 6), and
## the 3D look starts from that portrait's description (skin, hair, beard,
## headwear, clothes), so the villager in the valley resembles their portrait.
## The profession then adds its working silhouette (hats, aprons, robes).
##
## Slots (Dictionary keys): variant, outfit, portrait, skin, hair, hair_color,
## hat, hat_color, hat2_color, beard, face, top, accent, bottom, shin, shoes,
## belt, apron (0 none, 1 waist, 3 full), apron_color, rolled, cane, scale,
## width, blink; era, cut, style, bag (VillagerEra.dress).

const PORTRAIT_VARIANTS := 6

const SKIN: Array[Color] = [Color("#f1cfb2"), Color("#6f4630"), Color("#c99d76"), Color("#ddb48c"), Color("#f6dccb"), Color("#9c6a48")]
const C := {
	"auburn": Color("#8a3f22"), "black": Color("#1e1511"), "brown": Color("#5b3a22"), "greybrown": Color("#7d6c5c"),
	"blond": Color("#d9b062"), "ginger": Color("#b4572a"), "white": Color("#ebe6dd"), "silver": Color("#c5c3c0"),
	"chestnut": Color("#6e3a1e"), "darkbrown": Color("#3a2416"), "grey": Color("#8c8b88"),
	"cream": Color("#eee3cb"), "blue": Color("#3f5f9a"), "green": Color("#2f6a3e"), "terracotta": Color("#b0482c"),
	"wool": Color("#7a5236"), "sage": Color("#8aa07a"), "plum": Color("#6e3a5e"), "mustard": Color("#c8962e"),
	"vest": Color("#6a4a30"), "leather": Color("#6a4228"), "rust": Color("#a0462a"), "moss": Color("#4a6a3a"),
	"greycoat": Color("#7a6c5c"), "orange": Color("#c0602a"), "yellow": Color("#d6a838"), "lavender": Color("#9a88b8"),
	"red": Color("#8a2a2a"), "ochre": Color("#b88a3a"), "gold": Color("#d8a630"), "linen": Color("#e9e1cf"),
	"navy": Color("#2c3a5e"), "sky": Color("#5a7ab0"),
}

## Portrait descriptions (assets/captions/portraits): group -> 6 entries.
## Keys: skin (index), hair, hc (hair colour), hat, hatc, beard, top, accent,
## bottom, apron (colour name), rolled, face, glasses, outfit.
const PORTRAITS := {
	"adult_f": [
		{"skin": 0, "hair": "bun", "hc": "auburn", "hat": "scarf", "hatc": "cream", "top": "blue", "accent": "navy", "bottom": "blue", "apron": "linen", "face": 0},
		{"skin": 1, "hair": "bun", "hc": "black", "hat": "wrap", "hatc": "gold", "top": "green", "accent": "green", "bottom": "green", "apron": "cream", "face": 0},
		{"skin": 2, "hair": "braid", "hc": "black", "top": "linen", "accent": "terracotta", "bottom": "terracotta", "face": 0},
		{"skin": 3, "hair": "bob", "hc": "greybrown", "top": "wool", "accent": "wool", "bottom": "wool", "rolled": true, "face": 1},
		{"skin": 4, "hair": "crown", "hc": "blond", "top": "sage", "accent": "moss", "bottom": "sage", "face": 1},
		{"skin": 5, "hair": "curly", "hc": "black", "hat": "scarf", "hatc": "plum", "top": "cream", "accent": "cream", "bottom": "mustard", "apron": "mustard", "face": 0},
	],
	"adult_m": [
		{"skin": 0, "hair": "short", "hc": "brown", "hat": "straw", "beard": "short", "top": "cream", "accent": "vest", "rolled": true, "face": 3},
		{"skin": 1, "hair": "short", "hc": "black", "beard": "short", "top": "blue", "accent": "blue", "apron": "leather", "face": 2},
		{"skin": 2, "hair": "messy", "hc": "darkbrown", "beard": "stubble", "top": "linen", "accent": "rust", "face": 3},
		{"skin": 3, "hair": "ponytail", "hc": "black", "beard": "moustache", "top": "moss", "accent": "moss", "face": 2},
		{"skin": 4, "hair": "short", "hc": "ginger", "beard": "full", "top": "greycoat", "accent": "greycoat", "face": 2},
		{"skin": 5, "hair": "", "hc": "black", "top": "cream", "accent": "leather", "face": 3},
	],
	"child_f": [
		{"skin": 0, "hair": "braids", "hc": "brown", "top": "cream", "accent": "moss", "bottom": "moss", "face": 6},
		{"skin": 1, "hair": "puffy", "hc": "black", "hat": "headband", "hatc": "yellow", "top": "orange", "accent": "orange", "bottom": "orange", "face": 6},
		{"skin": 2, "hair": "bob", "hc": "chestnut", "top": "sky", "accent": "sky", "bottom": "sky", "face": 6},
		{"skin": 3, "hair": "high_ponytail", "hc": "black", "top": "yellow", "accent": "yellow", "bottom": "yellow", "face": 6},
		{"skin": 4, "hair": "long", "hc": "ginger", "top": "cream", "accent": "moss", "bottom": "moss", "face": 6},
		{"skin": 5, "hair": "braid", "hc": "darkbrown", "top": "plum", "accent": "plum", "bottom": "plum", "apron": "linen", "face": 6},
	],
	"child_m": [
		{"skin": 0, "hair": "messy", "hc": "blond", "top": "wool", "accent": "wool", "rolled": true, "face": 6},
		{"skin": 1, "hair": "curly", "hc": "black", "top": "cream", "accent": "moss", "face": 6},
		{"skin": 2, "hair": "messy", "hc": "darkbrown", "top": "rust", "accent": "rust", "face": 6},
		{"skin": 3, "hair": "short", "hc": "black", "hat": "straw", "top": "sky", "accent": "sky", "face": 6},
		{"skin": 4, "hair": "short", "hc": "ginger", "top": "linen", "accent": "grey", "face": 6},
		{"skin": 5, "hair": "curly", "hc": "black", "top": "ochre", "accent": "ochre", "face": 6},
	],
	"elder_f": [
		{"skin": 0, "hair": "low_bun", "hc": "white", "top": "grey", "accent": "lavender", "bottom": "grey", "face": 4},
		{"skin": 1, "hair": "curly", "hc": "white", "beard": "glasses", "top": "cream", "accent": "red", "bottom": "wool", "face": 4},
		{"skin": 2, "hair": "bun", "hc": "silver", "hat": "coif", "hatc": "cream", "top": "linen", "accent": "sage", "bottom": "greycoat", "face": 4},
		{"skin": 3, "hair": "braid", "hc": "white", "top": "wool", "accent": "vest", "bottom": "wool", "face": 4},
		{"skin": 4, "hair": "puffy", "hc": "white", "hat": "scarf", "hatc": "sky", "top": "cream", "accent": "mustard", "bottom": "navy", "face": 4},
		{"skin": 5, "hair": "bun", "hc": "white", "top": "cream", "accent": "plum", "bottom": "plum", "face": 4},
	],
	"elder_m": [
		{"skin": 0, "hair": "", "hc": "white", "beard": "full", "top": "vest", "accent": "vest", "face": 5},
		{"skin": 1, "hair": "short", "hc": "white", "beard": "stubble", "top": "cream", "accent": "moss", "face": 5},
		{"skin": 2, "hair": "short", "hc": "white", "hat": "cap", "hatc": "grey", "beard": "long_moustache", "top": "blue", "accent": "blue", "face": 5},
		{"skin": 3, "hair": "swept", "hc": "silver", "top": "rust", "accent": "rust", "face": 5},
		{"skin": 4, "hair": "curly", "hc": "white", "beard": "full", "top": "grey", "accent": "grey", "outfit": "robe", "face": 5},
		{"skin": 5, "hair": "side", "hc": "white", "top": "ochre", "accent": "wool", "face": 5},
	],
}

const TROUSERS: Array[Color] = [Color("#5a4636"), Color("#4a4e5a"), Color("#5e5440"), Color("#3e3a36"), Color("#6a5a48")]
const LEATHER: Array[Color] = [Color("#4a3020"), Color("#5c3a22"), Color("#3a281c"), Color("#6a4628")]

## Profession -> working silhouette: hat (if the portrait has none), apron
## (1 waist, 3 full), apron colour, rolled sleeves, outfit, top/accent overrides, tall boots.
const PROFESSION := {
	"farmer": {"hat": "straw", "hat_m_only": true, "rolled": true, "boots": true},
	"woodcutter": {"hat": "cap", "hatc": Color("#6a3a28"), "accent": Color("#3e5a2e"), "boots": true, "rolled": true},
	"builder": {"hat": "cap", "hatc": Color("#8a7a5a"), "apron": 1, "apron_color": Color("#7a5232"), "rolled": true, "boots": true},
	"miner": {"hat": "hood", "hatc": Color("#5a4a3e"), "top": Color("#6a625a"), "accent": Color("#4a3e34"), "boots": true},
	"craftsman": {"apron": 3, "apron_color": Color("#6a4226"), "rolled": true},
	"merchant": {"accent": Color("#7a2e3a"), "hat": "cap", "hatc": Color("#3a2e4a"), "hat_chance": 0.5},
	"baker": {"hat": "toque", "hatc": Color("#f4f1ea"), "force_hat": true, "top": Color("#efe9dc"), "apron": 3, "apron_color": Color("#f6f3ec"), "rolled": true},
	"healer": {"outfit": "robe", "top": Color("#4e6e46"), "accent": Color("#c9b37a"), "hat": "hood", "hatc": Color("#3e5a38"), "hat_chance": 0.4},
	"priest": {"outfit": "robe", "top": Color("#ece6d8"), "accent": Color("#c8a040"), "no_hat": true},
	"teacher": {"top": Color("#2e3c5e"), "accent": Color("#6a2e2e")},
}


## Same rule as UiIcons.portrait_group().
static func portrait_group(stage: int, sex: int) -> String:
	var age := "adult"
	if stage <= Person.Stage.CHILD:
		age = "child"
	elif stage == Person.Stage.ELDER:
		age = "elder"
	return "%s_%s" % [age, "f" if sex == Person.Sex.FEMALE else "m"]


static func portrait_index(appearance_seed: int) -> int:
	return 1 + (absi(appearance_seed) % PORTRAIT_VARIANTS)


static func variant_for(stage: int, sex: int) -> String:
	var f := sex == Person.Sex.FEMALE
	match stage:
		Person.Stage.BABY:
			return "baby"
		Person.Stage.CHILD:
			return "child_f" if f else "child_m"
		Person.Stage.ELDER:
			return "elder_f" if f else "elder_m"
	return "adult_f" if f else "adult_m"


static func _c(v: Variant, fallback: Color) -> Color:
	if v is Color:
		return v
	if v is String and C.has(v):
		return C[v]
	return fallback


## `era` (VillagerEra.ERAS): later eras dress the same person for their time.
static func of(p: Person, era: String = "medieval") -> Dictionary:
	return make(p.stage, p.sex, p.profession, p.appearance_seed, era)


static func make(stage: int, sex: int, profession: String, appearance_seed: int, era: String = "medieval") -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = appearance_seed
	var group := portrait_group(stage, sex)
	var n := portrait_index(appearance_seed)
	var pt: Dictionary = (PORTRAITS[group] as Array)[n - 1]
	var female := sex == Person.Sex.FEMALE
	var variant := variant_for(stage, sex)
	var prof: Dictionary = PROFESSION.get(profession, {}) if stage >= Person.Stage.TEEN else {}
	var top := _c(pt.get("top"), C["linen"])
	var accent := _c(pt.get("accent"), top)
	var bottom := _c(pt.get("bottom"), TROUSERS[rng.randi_range(0, TROUSERS.size() - 1)])
	if not female and not pt.has("bottom"):
		bottom = TROUSERS[absi(appearance_seed / 7) % TROUSERS.size()]
	var shoes: Color = LEATHER[absi(appearance_seed / 11) % LEATHER.size()]
	var hat: String = pt.get("hat", "")
	var hat_color := _c(pt.get("hatc"), C["cream"])
	var apron := 1 if pt.has("apron") else 0
	var apron_color := _c(pt.get("apron"), C["linen"])
	var outfit: String = pt.get("outfit", "dress" if female else "tunic")
	if variant == "baby":
		outfit = "smock"
	var rolled: bool = pt.get("rolled", false)
	var boots := false
	if not prof.is_empty():
		if prof.has("top"):
			top = prof["top"]
			if not prof.has("accent"):
				accent = top
		if prof.has("accent"):
			accent = prof["accent"]
		if prof.has("outfit") and variant != "baby":
			outfit = prof["outfit"]
		rolled = rolled or bool(prof.get("rolled", false))
		boots = bool(prof.get("boots", false))
		if prof.has("apron"):
			apron = int(prof["apron"])
			apron_color = prof["apron_color"]
		var want: String = prof.get("hat", "")
		if bool(prof.get("no_hat", false)):
			hat = ""
		elif want != "" and (hat == "" or bool(prof.get("force_hat", false))):
			var ok := not (bool(prof.get("hat_m_only", false)) and female)
			if ok and rng.randf() < float(prof.get("hat_chance", 0.8)):
				hat = want
				hat_color = _c(prof.get("hatc"), C["linen"].lerp(C["gold"], 0.6) if want == "straw" else top.darkened(0.25))
	if hat == "straw" and not prof.has("hatc"):
		hat_color = Color("#dcbf7a")
	if outfit == "robe":
		apron = 0
	if outfit == "dress" or outfit == "robe":
		bottom = top.lerp(bottom, 0.85) if pt.has("bottom") else top.darkened(0.12)
	if outfit == "robe":
		bottom = top
	# Small per-person variation so neighbours with the same portrait differ.
	top = _jitter(top, rng)
	accent = _jitter(accent, rng)
	bottom = _jitter(bottom, rng)
	var shin := shoes if (boots or female or stage <= Person.Stage.CHILD) else bottom.darkened(0.08)
	var hair: String = pt.get("hair", "short")
	var beard: String = pt.get("beard", "")
	if stage < Person.Stage.ADULT and beard != "glasses":
		beard = ""
	if stage == Person.Stage.BABY:
		hair = "curly" if hair in ["curly", "puffy"] else "short"
		hat = ""
	var hair_color := _c(pt.get("hc"), C["brown"])
	var scale := 1.0
	if stage == Person.Stage.TEEN:
		scale = 0.9
	var build := _build(stage, sex, profession, rng)
	var look := {
		"variant": variant, "outfit": outfit, "portrait": "%s_%d" % [group, n], "stage": stage, "sex": sex,
		"profession": profession,
		"skin": SKIN[int(pt.get("skin", 0))], "hair": hair, "hair_color": hair_color,
		"hat": hat, "hat_color": hat_color, "hat2_color": hat_color.darkened(0.35) if hat != "straw" else Color("#8a2a20"),
		"beard": beard, "face": int(pt.get("face", 0)) if stage != Person.Stage.BABY else 7,
		"top": top, "accent": accent, "bottom": bottom, "shin": shin, "shoes": shoes,
		"belt": shoes.darkened(0.3), "apron": apron, "apron_color": apron_color, "rolled": rolled,
		"cane": stage == Person.Stage.ELDER and rng.randf() < 0.6,
		"scale": scale * rng.randf_range(0.95, 1.05),
		"width": rng.randf_range(0.94, 1.08),
		"blink": rng.randf(),
		"build": build,
		"body": _body_type(stage, profession, rng),
		# Elder women wear a shawl over the shoulders (accent colour).
		"shawl": stage == Person.Stage.ELDER and female,
	}
	VillagerEra.dress(look, era, stage, sex, profession, appearance_seed)
	return look


## Body type for bodies that come in variants (licensed packs): "", "strong" or "fat".
static func _body_type(stage: int, profession: String, rng: RandomNumberGenerator) -> String:
	var r := rng.randf()
	if stage == Person.Stage.BABY:
		return ""
	var fat := 0.26 if stage == Person.Stage.ELDER else 0.16
	if r < fat:
		return "fat"
	var strong := 0.45 if profession in ["woodcutter", "miner", "builder", "craftsman", "farmer"] else 0.1
	if stage >= Person.Stage.TEEN and stage != Person.Stage.ELDER and r < fat + strong:
		return "strong"
	return ""


## Body-type blend weights (build_slim/heavy/strong/old/curvy shape keys).
static func _build(stage: int, sex: int, profession: String, rng: RandomNumberGenerator) -> Dictionary:
	var b := {}
	if stage < Person.Stage.TEEN:
		return b
	var female := sex == Person.Sex.FEMALE
	var r := rng.randf()
	if r < 0.28:
		b["build_slim"] = rng.randf_range(0.4, 1.0) * (0.7 if stage == Person.Stage.TEEN else 1.0)
	elif r < 0.55 and stage != Person.Stage.TEEN:
		b["build_heavy"] = rng.randf_range(0.3, 0.9)
	if not female and profession in ["woodcutter", "miner", "builder", "craftsman", "farmer"]:
		b["build_strong"] = rng.randf_range(0.35, 0.9)
	if female and rng.randf() < 0.35:
		b["build_curvy"] = rng.randf_range(0.3, 0.8)
	if stage == Person.Stage.ELDER and not female:
		b["build_old"] = rng.randf_range(0.6, 1.0)
	return b


static func _jitter(c: Color, rng: RandomNumberGenerator) -> Color:
	var h := c.h + rng.randf_range(-0.015, 0.015)
	return Color.from_hsv(fposmod(h, 1.0), clampf(c.s * rng.randf_range(0.92, 1.06), 0.0, 1.0), clampf(c.v * rng.randf_range(0.94, 1.05), 0.0, 1.0))
