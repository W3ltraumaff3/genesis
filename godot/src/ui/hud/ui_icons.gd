class_name UiIcons
extends RefCounted
## Icons, portraits and card art for the in-game UI.
##
## Looks up ASSETS' files first (docs/specs/README.md §4):
##   res://assets/icons/<building_id>.png, res://assets/icons/<good>.png
##   res://assets/portraits/<child|adult|elder>_<f|m>_<1..6>.png
##   res://assets/art/cards/<kind>.png
## and falls back to small vector glyphs rasterised here, so every panel is
## complete before (and without) the painted assets. Textures are cached.

const ICONS := "res://assets/icons/"
const PORTRAITS := "res://assets/portraits/"
const CARDS := "res://assets/art/cards/"
const PORTRAIT_VARIANTS := 6

static var _cache: Dictionary = {}

## Representative building icon per build category.
const CATEGORY_ICON := {
	"homes": "cottage", "food": "farm_field", "industry": "woodcutter", "services": "well",
	"faith": "shrine", "decoration": "garden", "roads": "road_dirt", "landmarks": "founders_totem",
}
## Glyph per category when no painted icon exists.
const CATEGORY_GLYPH := {
	"homes": "house", "food": "wheat", "industry": "hammer", "services": "drop",
	"faith": "flame", "decoration": "flower", "roads": "road", "landmarks": "star",
}
## Glyph for buildings without a painted icon.
const BUILDING_GLYPH := {
	"road_dirt": "road", "road_paved": "road", "stockpile": "crate", "cottage": "house", "house": "house",
	"townhouse": "house", "farm_field": "wheat", "woodcutter": "wood", "well": "drop", "storehouse": "crate",
	"shrine": "flame", "chapel": "flame", "quarry": "stone", "workshop": "hammer", "mill_bakery": "bread",
	"market": "stall", "tavern": "mug", "healer": "cross", "school": "book", "town_hall": "crown",
	"garden": "flower", "fountain": "drop", "lantern": "sun", "bench": "bench", "flower_bed": "flower",
	# Progression (stages 5-6, landmarks, goods, research): painted icons come
	# from the GPU queue (I1-I4); these glyphs stand in until then.
	"rowhouse": "house", "clay_pit": "stone", "brickworks": "flame", "iron_mine": "stone", "smithy": "hammer",
	"sand_pit": "stone", "glassworks": "flame", "sheep_farm": "wheat", "weaver": "crate", "aqueduct": "drop",
	"guild_hall": "coins", "library": "book", "founders_totem": "flame", "stone_circle": "star", "bell_tower": "crown",
	"clock_tower": "hourglass", "cathedral": "flame", "observatory": "star", "crystal_palace": "star",
	"radio_tower": "bolt", "grand_opera": "star", "sky_spire": "sparkle",
	# 0.3.1 transit (painted icons still to come from the GPU queue).
	"substation": "bolt", "metro_station": "wagon",
	"goods": "crate", "bricks": "stone", "steel": "hammer", "concrete": "stone", "clay": "stone", "ore": "stone",
	"sand": "stone", "wool": "crate", "coal": "stone", "knowledge": "book", "knowledge_book": "book", "research": "book",
	"upgrade_home": "up", "join_homes": "house", "auto_upgrade": "up",
	"landmark_bonus_economy": "coins", "landmark_bonus_people": "smile", "landmark_bonus_faith": "faith",
	# Co-op (ui.md §11c): painted icons from the GPU queue (I2); glyphs until then.
	"trade_offer": "coins", "contract": "scroll", "trade_caravan": "wagon", "deposit": "magnifier",
}

# Colour keys used by glyph shapes.
const PAL := {
	"ink": Color("#3a2614"), "wood": Color("#8a5a2e"), "wood_d": Color("#5a3818"), "wood_l": Color("#c08a50"),
	"cream": Color("#fbf0d6"), "paper": Color("#f3e5c4"), "gold": Color("#e0ae4a"), "gold_d": Color("#a8772a"),
	"gold_l": Color("#f8d77e"), "red": Color("#c0563c"), "red_d": Color("#8a3424"), "leaf": Color("#6f9a46"),
	"leaf_d": Color("#4b6e2c"), "leaf_l": Color("#a6cc72"), "blue": Color("#4f8fc4"), "blue_d": Color("#2f5f8c"),
	"blue_l": Color("#a6d0ee"), "grey": Color("#9a9286"), "grey_d": Color("#6a645c"), "grey_l": Color("#c8c0b2"),
	"pink": Color("#e07a8c"), "purple": Color("#8a6aa8"), "skin": Color("#e8b88a"), "white": Color("#ffffff"),
	"dark": Color("#2a1a0c"), "amber": Color("#e09a3a"), "wheat": Color("#e6c25a"),
}

## Glyphs on a 16x16 grid: [kind, params..., colour key].
##   ["c", cx, cy, r, col]            disc
##   ["ring", cx, cy, r, width, col]  ring
##   ["r", x0, y0, x1, y1, col]       rectangle
##   ["p", [x, y, x, y, ...], col]    polygon
##   ["l", x0, y0, x1, y1, w, col]    line with round caps (w = half width)
const GLYPHS := {
	"house": [["p", [1, 8.2, 8, 1.6, 15, 8.2], "red"], ["r", 3, 7.6, 13, 15, "paper"], ["r", 7, 10.5, 9.6, 15, "wood_d"],
		["r", 4.3, 9, 6.2, 11, "blue_l"], ["r", 11, 2.5, 12.6, 6, "wood_d"]],
	"bed": [["r", 1, 9, 15, 12.6, "wood"], ["r", 1, 5, 3, 14.5, "wood_d"], ["r", 13.4, 8, 15, 14.5, "wood_d"],
		["r", 3, 7.6, 13.4, 10, "blue_l"], ["c", 5.2, 7.4, 1.9, "cream"]],
	"person": [["c", 8, 4.6, 3.1, "skin"], ["p", [2.4, 15.5, 3, 11.2, 5.2, 8.8, 10.8, 8.8, 13, 11.2, 13.6, 15.5], "blue"]],
	"people": [["c", 5, 5.4, 2.4, "skin"], ["p", [0.8, 14, 1.4, 10.4, 3.2, 8.8, 6.8, 8.8, 8.6, 10.4, 9, 14], "leaf"],
		["c", 10.6, 4.4, 2.8, "skin"], ["p", [6, 15.5, 6.6, 11, 8.6, 8.8, 12.6, 8.8, 14.6, 11, 15.2, 15.5], "blue"]],
	"wheat": [["l", 8, 6, 8, 15, 0.7, "wheat"], ["c", 8, 2.6, 1.8, "gold"], ["c", 6.1, 5, 1.7, "gold"], ["c", 9.9, 5, 1.7, "gold"],
		["c", 6.1, 8.2, 1.7, "gold"], ["c", 9.9, 8.2, 1.7, "gold"], ["c", 6.3, 11.2, 1.5, "wheat"], ["c", 9.7, 11.2, 1.5, "wheat"]],
	"bread": [["p", [1.5, 11, 2.5, 6.5, 6, 4.4, 10, 4.4, 13.5, 6.5, 14.5, 11, 13, 13, 3, 13], "amber"],
		["l", 5, 6.5, 6.4, 9.4, 0.5, "gold_l"], ["l", 8, 6.2, 9.4, 9.2, 0.5, "gold_l"], ["l", 11, 6.5, 12, 9, 0.5, "gold_l"]],
	"food": [["p", [1.5, 11, 2.5, 6.5, 6, 4.4, 10, 4.4, 13.5, 6.5, 14.5, 11, 13, 13, 3, 13], "amber"],
		["l", 5, 6.5, 6.4, 9.4, 0.5, "gold_l"], ["l", 8, 6.2, 9.4, 9.2, 0.5, "gold_l"], ["l", 11, 6.5, 12, 9, 0.5, "gold_l"]],
	"wood": [["c", 4.8, 11, 3.6, "wood"], ["c", 4.8, 11, 1.8, "wood_l"], ["c", 11.2, 11, 3.6, "wood"], ["c", 11.2, 11, 1.8, "wood_l"],
		["c", 8, 5, 3.6, "wood"], ["c", 8, 5, 1.8, "wood_l"]],
	"stone": [["p", [1.5, 13.5, 2.5, 7.5, 6.5, 3.6, 11.5, 4.4, 14.4, 8.6, 13.6, 13.5], "grey"],
		["p", [4, 7.6, 6.8, 4.8, 10.5, 5.4, 8, 8.4], "grey_l"], ["l", 9, 9.5, 12, 12, 0.5, "grey_d"]],
	"tools": [["l", 3.5, 14, 10.5, 6.5, 1.2, "wood"], ["p", [7, 2.5, 9.6, 0.8, 15, 6.2, 13.4, 8.6], "grey_d"]],
	"hammer": [["l", 3.5, 14, 10.5, 6.5, 1.2, "wood"], ["p", [7, 2.5, 9.6, 0.8, 15, 6.2, 13.4, 8.6], "grey_d"]],
	"coins": [["c", 8, 10.4, 5.4, "gold_d"], ["c", 8, 9.6, 5.2, "gold"], ["c", 8, 6.6, 5.4, "gold_d"], ["c", 8, 5.8, 5.2, "gold_l"],
		["ring", 8, 5.8, 3.2, 0.5, "gold_d"]],
	"faith": [["p", [8, 0.8, 12.6, 7.4, 12.6, 11.4, 10.6, 14.4, 8, 15.4, 5.4, 14.4, 3.4, 11.4, 3.4, 7.4], "gold"],
		["p", [8, 6, 10.4, 10, 10, 12.6, 8, 14, 6, 12.6, 5.6, 10], "gold_l"]],
	"flame": [["p", [8, 0.8, 12.6, 7.4, 12.6, 11.4, 10.6, 14.4, 8, 15.4, 5.4, 14.4, 3.4, 11.4, 3.4, 7.4], "gold"],
		["p", [8, 6, 10.4, 10, 10, 12.6, 8, 14, 6, 12.6, 5.6, 10], "gold_l"]],
	"smile": [["c", 8, 8, 7, "gold"], ["c", 5.6, 6.4, 1, "dark"], ["c", 10.4, 6.4, 1, "dark"],
		["l", 4.8, 9.8, 6.4, 11.6, 0.7, "dark"], ["l", 6.4, 11.6, 9.6, 11.6, 0.7, "dark"], ["l", 9.6, 11.6, 11.2, 9.8, 0.7, "dark"]],
	"frown": [["c", 8, 8, 7, "amber"], ["c", 5.6, 6.4, 1, "dark"], ["c", 10.4, 6.4, 1, "dark"],
		["l", 4.8, 12, 6.4, 10.4, 0.7, "dark"], ["l", 6.4, 10.4, 9.6, 10.4, 0.7, "dark"], ["l", 9.6, 10.4, 11.2, 12, 0.7, "dark"]],
	"star": [["p", [8, 0.8, 10.1, 5.6, 15.4, 6, 11.4, 9.5, 12.6, 14.8, 8, 12, 3.4, 14.8, 4.6, 9.5, 0.6, 6, 5.9, 5.6], "gold"]],
	"crown": [["p", [1.5, 13, 1.5, 4.5, 5, 8.6, 8, 2.6, 11, 8.6, 14.5, 4.5, 14.5, 13], "gold"], ["r", 1.5, 11.6, 14.5, 14, "gold_d"],
		["c", 8, 9.6, 1.2, "red"]],
	"drop": [["p", [8, 0.8, 12.8, 8.4, 13, 11, 11.4, 14, 8, 15.4, 4.6, 14, 3, 11, 3.2, 8.4], "blue"],
		["l", 5.6, 10, 6.4, 12.4, 0.7, "blue_l"]],
	"cross": [["r", 6, 2, 10, 14, "red"], ["r", 2, 6, 14, 10, "red"]],
	"heart": [["c", 5.2, 6, 3.6, "pink"], ["c", 10.8, 6, 3.6, "pink"], ["p", [1.8, 7.6, 14.2, 7.6, 8, 14.6], "pink"]],
	# Support GENESIS (ui.md §2.10): a cup with a heart, outlined so it reads on wood and parchment.
	"kofi": [["p", [1.5, 4.2, 12.5, 4.2, 11.3, 14.9, 2.7, 14.9], "wood_d"], ["ring", 12.3, 8.6, 2.5, 1.3, "wood_d"],
		["ring", 12.3, 8.6, 2.5, 0.6, "cream"], ["p", [2.4, 5, 11.6, 5, 10.5, 14, 3.5, 14], "cream"],
		["c", 5.6, 8.2, 1.6, "red"], ["c", 8.4, 8.2, 1.6, "red"], ["p", [4.1, 8.7, 9.9, 8.7, 7, 12.2], "red"]],
	"flower": [["c", 8, 3.8, 2.6, "pink"], ["c", 12, 6.8, 2.6, "pink"], ["c", 10.5, 11.4, 2.6, "pink"], ["c", 5.5, 11.4, 2.6, "pink"],
		["c", 4, 6.8, 2.6, "pink"], ["c", 8, 8, 2.2, "gold"]],
	"stall": [["r", 2.6, 6, 13.4, 15, "wood_l"], ["r", 5, 9, 11, 15, "wood_d"], ["p", [1, 6.4, 3, 1.6, 13, 1.6, 15, 6.4], "red"],
		["p", [5.4, 6.4, 6.4, 1.6, 9.6, 1.6, 10.6, 6.4], "cream"]],
	"book": [["p", [1, 3, 7.6, 4.2, 7.6, 14.4, 1, 13.2], "blue"], ["p", [8.4, 4.2, 15, 3, 15, 13.2, 8.4, 14.4], "blue_d"],
		["l", 2.6, 6, 6.2, 6.6, 0.4, "blue_l"], ["l", 2.6, 8.4, 6.2, 9, 0.4, "blue_l"]],
	"crate": [["r", 2, 4, 14, 14, "wood"], ["r", 2, 4, 14, 5.6, "wood_d"], ["l", 3, 6, 13, 13, 0.7, "wood_d"], ["l", 13, 6, 3, 13, 0.7, "wood_d"]],
	"mug": [["r", 3, 4, 11, 15, "amber"], ["ring", 11.6, 9.4, 2.6, 0.9, "amber"], ["r", 3, 2.6, 11, 5, "cream"]],
	"bench": [["r", 1.5, 7, 14.5, 9, "wood"], ["r", 1.5, 3.5, 14.5, 5.4, "wood_l"], ["r", 2.5, 9, 4, 14, "wood_d"], ["r", 12, 9, 13.5, 14, "wood_d"]],
	"sun": [["c", 8, 8, 3.6, "gold"], ["l", 8, 0.8, 8, 2.6, 0.7, "gold"], ["l", 8, 13.4, 8, 15.2, 0.7, "gold"], ["l", 0.8, 8, 2.6, 8, 0.7, "gold"],
		["l", 13.4, 8, 15.2, 8, 0.7, "gold"], ["l", 2.9, 2.9, 4.2, 4.2, 0.7, "gold"], ["l", 11.8, 11.8, 13.1, 13.1, 0.7, "gold"],
		["l", 2.9, 13.1, 4.2, 11.8, 0.7, "gold"], ["l", 11.8, 4.2, 13.1, 2.9, 0.7, "gold"]],
	"road": [["p", [5, 15.5, 7, 0.5, 9, 0.5, 11, 15.5], "wood_l"], ["l", 8, 2, 8, 4.4, 0.45, "cream"], ["l", 8, 7, 8, 9.4, 0.45, "cream"],
		["l", 8, 12, 8, 14.4, 0.45, "cream"]],
	"briefcase": [["r", 1.5, 5, 14.5, 14, "wood"], ["ring", 8, 5, 2.6, 0.8, "wood_d"], ["r", 1.5, 8.4, 14.5, 9.6, "wood_d"]],
	"flag": [["r", 3, 1.5, 4.4, 15, "wood_d"], ["p", [4.4, 2, 14, 4.6, 4.4, 8.6], "red"]],
	"tap": [["r", 1.5, 3, 11, 6, "grey_d"], ["r", 9, 3, 12.4, 9, "grey_d"], ["r", 4.6, 1, 6.6, 3, "grey"],
		["p", [10.7, 10, 13.4, 14, 10.7, 15.6, 8, 14], "blue"]],
	"shield": [["p", [8, 0.8, 14.4, 3, 14, 9, 8, 15.4, 2, 9, 1.6, 3], "blue_d"], ["p", [8, 2.6, 12.6, 4.2, 12.2, 8.6, 8, 13.4], "blue_l"]],
	"bolt": [["p", [9.6, 0.6, 3, 9, 7.4, 9, 6, 15.4, 13, 6.4, 8.6, 6.4], "gold"]],
	"hourglass": [["r", 3, 1, 13, 2.6, "wood"], ["r", 3, 13.4, 13, 15, "wood"], ["p", [4, 2.6, 12, 2.6, 8.8, 8, 12, 13.4, 4, 13.4, 7.2, 8], "blue_l"],
		["p", [5.4, 12.6, 10.6, 12.6, 8, 9.6], "gold"]],
	"sparkle": [["p", [8, 0.6, 9.4, 6.6, 15.4, 8, 9.4, 9.4, 8, 15.4, 6.6, 9.4, 0.6, 8, 6.6, 6.6], "gold"],
		["p", [12.6, 1, 13.2, 2.8, 15, 3.4, 13.2, 4, 12.6, 5.8, 12, 4, 10.2, 3.4, 12, 2.8], "gold_l"]],
	"rain": [["c", 5.2, 6.6, 3, "grey_l"], ["c", 9, 5.2, 3.6, "grey_l"], ["c", 12, 7.2, 2.6, "grey_l"], ["r", 4, 6.6, 12.4, 9.8, "grey_l"],
		["l", 5, 11.6, 4.2, 14.4, 0.6, "blue"], ["l", 8.4, 11.6, 7.6, 14.4, 0.6, "blue"], ["l", 11.8, 11.6, 11, 14.4, 0.6, "blue"]],
	"speech": [["p", [1.5, 2.5, 14.5, 2.5, 14.5, 11, 7, 11, 3.6, 14.6, 4.4, 11, 1.5, 11], "cream"], ["c", 5, 6.8, 1, "ink"],
		["c", 8, 6.8, 1, "ink"], ["c", 11, 6.8, 1, "ink"]],
	"exclaim": [["c", 8, 8, 7.2, "red"], ["l", 8, 3.6, 8, 9, 1.1, "cream"], ["c", 8, 12, 1.2, "cream"]],
	"x": [["l", 3.4, 3.4, 12.6, 12.6, 1.5, "red"], ["l", 12.6, 3.4, 3.4, 12.6, 1.5, "red"]],
	"up": [["p", [8, 1.5, 14.5, 8.5, 10.5, 8.5, 10.5, 14.5, 5.5, 14.5, 5.5, 8.5, 1.5, 8.5], "leaf"]],
	"chevrons": [["l", 3, 8, 8, 3.4, 1.1, "gold"], ["l", 8, 3.4, 13, 8, 1.1, "gold"], ["l", 3, 13, 8, 8.4, 1.1, "gold"], ["l", 8, 8.4, 13, 13, 1.1, "gold"]],
	"tear": [["p", [8, 2, 11.6, 9, 11.6, 11.6, 8, 14.6, 4.4, 11.6, 4.4, 9], "blue_d"]],
	"swords": [["l", 2.6, 2.6, 13, 13, 1, "grey_d"], ["l", 13.4, 2.6, 3, 13, 1, "grey_d"], ["l", 9.4, 13.6, 13.6, 9.4, 0.9, "wood_d"],
		["l", 2.4, 9.4, 6.6, 13.6, 0.9, "wood_d"]],
	"exit": [["r", 1.5, 2, 8, 14, "wood"], ["r", 3, 3.5, 6.5, 12.5, "wood_d"], ["l", 7, 8, 14, 8, 1.1, "amber"], ["l", 11, 5, 14, 8, 1.1, "amber"],
		["l", 11, 11, 14, 8, 1.1, "amber"]],
	"homeless": [["p", [1, 8.2, 8, 1.6, 15, 8.2], "grey"], ["r", 3, 7.6, 13, 15, "grey_l"], ["l", 2, 14.5, 14, 2.5, 1.1, "red"]],
	"sick": [["c", 8, 8, 7, "leaf_l"], ["r", 6.6, 3.6, 9.4, 12.4, "white"], ["r", 3.6, 6.6, 12.4, 9.4, "white"]],
	"hungry": [["c", 8, 8, 7, "amber"], ["ring", 8, 8, 4.2, 0.8, "cream"], ["l", 3, 13, 13, 3, 0.9, "red_d"]],
	"magnifier": [["ring", 6.6, 6.6, 4.6, 1.3, "ink"], ["l", 10, 10, 14.4, 14.4, 1.4, "ink"]],
	"eye": [["p", [0.8, 8, 4, 4, 8, 3, 12, 4, 15.2, 8, 12, 12, 8, 13, 4, 12], "cream"], ["c", 8, 8, 3, "blue_d"], ["c", 8, 8, 1.3, "dark"]],
	"map": [["p", [1, 3, 5.6, 1.5, 10.4, 3, 15, 1.5, 15, 13, 10.4, 14.5, 5.6, 13, 1, 14.5], "paper"], ["l", 5.6, 1.8, 5.6, 12.8, 0.4, "wood_l"],
		["l", 10.4, 3.2, 10.4, 14.2, 0.4, "wood_l"], ["c", 8, 7.6, 1.6, "red"]],
	"scroll": [["r", 3, 2.4, 13, 13.6, "paper"], ["c", 3, 3.2, 1.6, "wood_l"], ["c", 13, 12.8, 1.6, "wood_l"], ["l", 5, 6, 11, 6, 0.4, "wood"],
		["l", 5, 8.4, 11, 8.4, 0.4, "wood"], ["l", 5, 10.8, 9, 10.8, 0.4, "wood"]],
	"pray": [["p", [8, 1, 10.6, 7, 11, 14.6, 8, 12, 5, 14.6, 5.4, 7], "skin"], ["l", 8, 3, 8, 12, 0.3, "wood_l"]],
	"baby": [["c", 8, 6, 3.4, "skin"], ["p", [3, 15, 4, 10.4, 8, 9, 12, 10.4, 13, 15], "blue_l"], ["c", 8, 3.2, 1.6, "wood_l"]],
	"ring2": [["ring", 6, 9, 4, 1, "gold"], ["ring", 10.4, 7, 4, 1, "gold_d"]],
	"grave": [["p", [4, 15, 4, 6, 5.2, 3.2, 8, 2, 10.8, 3.2, 12, 6, 12, 15], "grey"], ["r", 2, 13.6, 14, 15.4, "leaf_d"],
		["l", 8, 5, 8, 10, 0.5, "grey_d"], ["l", 6, 6.8, 10, 6.8, 0.5, "grey_d"]],
	"wagon": [["r", 1.5, 5, 13, 11, "wood"], ["r", 1.5, 4, 13, 5.4, "wood_d"], ["ring", 4.4, 12.4, 2.4, 0.9, "wood_d"], ["ring", 11, 12.4, 2.4, 0.9, "wood_d"],
		["l", 13, 8.6, 15.4, 8.6, 0.6, "wood_d"]],
	"chart": [["r", 2, 9, 4.8, 14, "leaf"], ["r", 6.6, 6, 9.4, 14, "gold"], ["r", 11.2, 3, 14, 14, "blue"]],
	"info": [["c", 8, 8, 7.2, "blue"], ["c", 8, 4.6, 1.2, "cream"], ["l", 8, 7.4, 8, 12, 1.1, "cream"]],
	"help": [["c", 8, 8, 7.2, "wood"], ["ring", 8, 6.2, 2.6, 0.9, "cream"], ["l", 8, 8.6, 8, 10, 0.9, "cream"], ["c", 8, 12.4, 1, "cream"]],
	"menu": [["l", 3, 4.5, 13, 4.5, 1, "cream"], ["l", 3, 8, 13, 8, 1, "cream"], ["l", 3, 11.5, 13, 11.5, 1, "cream"]],
	"pause": [["r", 3.6, 2.6, 6.6, 13.4, "cream"], ["r", 9.4, 2.6, 12.4, 13.4, "cream"]],
	"play": [["p", [4, 2.4, 13.4, 8, 4, 13.6], "cream"]],
	"chain": [["ring", 5.6, 8, 3.4, 1, "grey_d"], ["ring", 10.4, 8, 3.4, 1, "grey"]],
	"lock": [["ring", 8, 6.6, 3.2, 1.2, "grey_l"], ["r", 3.4, 7.4, 12.6, 14.6, "gold"], ["c", 8, 10.4, 1.2, "dark"],
		["r", 7.5, 10.8, 8.5, 12.8, "dark"]],
	"unlock": [["ring", 10.6, 4.6, 3.2, 1.2, "grey_l"], ["r", 3.4, 7.4, 12.6, 14.6, "gold"], ["c", 8, 10.4, 1.2, "dark"],
		["r", 7.5, 10.8, 8.5, 12.8, "dark"]],
	"moon": [["p", [11.1, 2.6, 9.1, 1.9, 6.9, 1.9, 4.9, 2.6, 3.3, 4.0, 2.2, 5.9, 1.8, 8.0, 2.2, 10.1, 3.3, 12.0, 4.9, 13.4, 6.9, 14.1,
		9.1, 14.1, 11.1, 13.4, 13.1, 11.3, 11.5, 11.9, 9.7, 11.9, 8.1, 11.3, 6.8, 10.2, 5.9, 8.7, 5.6, 7.0, 5.9, 5.3, 6.8, 3.8, 8.1, 2.7,
		9.7, 2.1, 11.5, 2.1, 13.1, 2.7], "gold_l"], ["c", 12.6, 12.6, 0.8, "cream"], ["c", 14, 9.6, 0.6, "cream"]],
	"ai": [["c", 8, 8, 6.4, "blue_d"], ["ring", 8, 8, 6.4, 0.8, "blue_l"], ["c", 5.6, 7.4, 1.1, "cream"], ["c", 10.4, 7.4, 1.1, "cream"],
		["l", 5.6, 10.6, 10.4, 10.6, 0.6, "cream"]],
}

const GLYPH_COLORS := {
	"homeless": "red", "sick": "leaf", "hungry": "amber",
}


static func _load(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_cache[path] = tex
	return tex


## Painted icon by name (building id or good), else the glyph fallback.
static func icon(name: String, size: int = 64) -> Texture2D:
	var t := _load(ICONS + name + ".png")
	if t != null:
		return t
	return glyph(str(BUILDING_GLYPH.get(name, name)), size)


static func building(id: String, size: int = 64) -> Texture2D:
	return icon(id, size)


static func category(cat: String, size: int = 48) -> Texture2D:
	var t := _load(ICONS + "category_" + cat + ".png")
	if t != null:
		return t
	t = _load(ICONS + str(CATEGORY_ICON.get(cat, "")) + ".png")
	if t != null:
		return t
	return glyph(str(CATEGORY_GLYPH.get(cat, "house")), size)


## Event card illustration or null (cards then draw a painted gradient).
static func card_art(kind: String) -> Texture2D:
	return _load(CARDS + kind + ".png")


static func has_glyph(name: String) -> bool:
	return GLYPHS.has(name)


## A rasterised vector glyph (cached per name and size).
static func glyph(name: String, size: int = 32, tint: Color = Color(0, 0, 0, 0)) -> Texture2D:
	var key := "g:%s:%d:%s" % [name, size, tint.to_html()]
	if _cache.has(key):
		return _cache[key]
	var shapes: Array = GLYPHS.get(name, GLYPHS["info"])
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var k := float(size) / 16.0
	for sh: Array in shapes:
		var col: Color = PAL.get(str(sh[sh.size() - 1]), Color.WHITE)
		if tint.a > 0.0:
			col = Color(tint, col.a) if str(sh[sh.size() - 1]) not in ["cream", "white", "dark", "ink"] else col
		_raster(img, sh, k, col)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


# --- rasteriser ------------------------------------------------------------------

static func _blend(img: Image, x: int, y: int, col: Color, cov: float) -> void:
	if cov <= 0.0:
		return
	var a := col.a * clampf(cov, 0.0, 1.0)
	var dst := img.get_pixel(x, y)
	var out_a := a + dst.a * (1.0 - a)
	if out_a <= 0.0:
		return
	var r := (col.r * a + dst.r * dst.a * (1.0 - a)) / out_a
	var g := (col.g * a + dst.g * dst.a * (1.0 - a)) / out_a
	var b := (col.b * a + dst.b * dst.a * (1.0 - a)) / out_a
	img.set_pixel(x, y, Color(r, g, b, out_a))


static func _raster(img: Image, sh: Array, k: float, col: Color) -> void:
	var w := img.get_width()
	var h := img.get_height()
	match str(sh[0]):
		"c":
			var c := Vector2(float(sh[1]), float(sh[2])) * k
			var r := float(sh[3]) * k
			for y in range(maxi(0, int(c.y - r - 1)), mini(h, int(c.y + r + 2))):
				for x in range(maxi(0, int(c.x - r - 1)), mini(w, int(c.x + r + 2))):
					var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
					_blend(img, x, y, col, r - d + 0.5)
		"ring":
			var c := Vector2(float(sh[1]), float(sh[2])) * k
			var r := float(sh[3]) * k
			var hw := float(sh[4]) * k
			for y in range(maxi(0, int(c.y - r - hw - 1)), mini(h, int(c.y + r + hw + 2))):
				for x in range(maxi(0, int(c.x - r - hw - 1)), mini(w, int(c.x + r + hw + 2))):
					var d := absf(Vector2(x + 0.5, y + 0.5).distance_to(c) - r)
					_blend(img, x, y, col, hw - d + 0.5)
		"r":
			var x0 := float(sh[1]) * k
			var y0 := float(sh[2]) * k
			var x1 := float(sh[3]) * k
			var y1 := float(sh[4]) * k
			for y in range(maxi(0, int(y0)), mini(h, int(ceil(y1)))):
				for x in range(maxi(0, int(x0)), mini(w, int(ceil(x1)))):
					var cx := clampf(minf(x + 1.0, x1) - maxf(float(x), x0), 0.0, 1.0)
					var cy := clampf(minf(y + 1.0, y1) - maxf(float(y), y0), 0.0, 1.0)
					_blend(img, x, y, col, cx * cy)
		"l":
			var a := Vector2(float(sh[1]), float(sh[2])) * k
			var b := Vector2(float(sh[3]), float(sh[4])) * k
			var hw := float(sh[5]) * k
			var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(hw + 1, hw + 1)
			var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(hw + 2, hw + 2)
			for y in range(maxi(0, int(lo.y)), mini(h, int(hi.y))):
				for x in range(maxi(0, int(lo.x)), mini(w, int(hi.x))):
					var p := Vector2(x + 0.5, y + 0.5)
					var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
					_blend(img, x, y, col, hw - d + 0.5)
		"p":
			var raw: Array = sh[1]
			var pts := PackedVector2Array()
			for i in range(0, raw.size() - 1, 2):
				pts.append(Vector2(float(raw[i]), float(raw[i + 1])) * k)
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for p in pts:
				lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
				hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
			for y in range(maxi(0, int(lo.y) - 1), mini(h, int(hi.y) + 2)):
				for x in range(maxi(0, int(lo.x) - 1), mini(w, int(hi.x) + 2)):
					var p := Vector2(x + 0.5, y + 0.5)
					var inside := Geometry2D.is_point_in_polygon(p, pts)
					var dmin := INF
					for i in pts.size():
						var q := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[(i + 1) % pts.size()])
						dmin = minf(dmin, p.distance_to(q))
					var cov := 0.5 + dmin if inside else 0.5 - dmin
					_blend(img, x, y, col, cov)


# --- portraits ---------------------------------------------------------------------

## Portrait group for a person: child/adult/elder + _f/_m.
static func portrait_group(stage: int, sex: int) -> String:
	var age := "adult"
	if stage <= Person.Stage.CHILD:
		age = "child"
	elif stage == Person.Stage.ELDER:
		age = "elder"
	return "%s_%s" % [age, "f" if sex == Person.Sex.FEMALE else "m"]


## Painted portrait from ASSETS (matched by appearance seed), else a small
## procedural bust in the same palette.
static func portrait(p: Person, size: int = 96) -> Texture2D:
	if p == null:
		return glyph("person", size)
	var group := portrait_group(p.stage, p.sex)
	var n := 1 + (absi(p.appearance_seed) % PORTRAIT_VARIANTS)
	# Era clothes (assets/portraits/<era>/ when painted, else the medieval set).
	var t := _load(VillagerEra.portrait_path(group, n, VillagerEra.portrait_era(p)))
	if t != null:
		return t
	return procedural_portrait(group, p.appearance_seed, size, p.stage == Person.Stage.BABY)


const SKINS: Array[Color] = [Color("#f3d2b4"), Color("#e8b88a"), Color("#c98e62"), Color("#9a6440"), Color("#6e4428")]
const HAIRS: Array[Color] = [Color("#2a1a10"), Color("#5a3820"), Color("#8a5a2e"), Color("#c89a52"), Color("#a8482a"), Color("#3a2a20")]
const CLOTHES: Array[Color] = [Color("#4f7aa6"), Color("#6f9a46"), Color("#b0503a"), Color("#c49a3a"), Color("#7a5a9a"), Color("#8a6a4a"), Color("#3f7a6a")]
const BACKS: Array[Color] = [Color("#efdcb4"), Color("#e8d4a8"), Color("#e4dcc0"), Color("#ecd8b8")]


static func procedural_portrait(group: String, seed_value: int, size: int, baby: bool = false) -> Texture2D:
	var s := absi(seed_value)
	var skin_i := s % SKINS.size()
	var hair_i := (s / 7) % HAIRS.size()
	var cloth_i := (s / 53) % CLOTHES.size()
	var back_i := (s / 401) % BACKS.size()
	var key := "p:%s:%d:%d:%d:%d:%d:%s" % [group, skin_i, hair_i, cloth_i, back_i, size, baby]
	if _cache.has(key):
		return _cache[key]
	var elder := group.begins_with("elder")
	var child := group.begins_with("child")
	var female := group.ends_with("_f")
	var hair: Color = Color("#d8d4cc") if elder else HAIRS[hair_i]
	var skin: Color = SKINS[skin_i]
	var cloth: Color = CLOTHES[cloth_i]
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var k := float(size) / 16.0
	# Round backdrop.
	_raster(img, ["c", 8, 8, 8], k, BACKS[back_i])
	_raster(img, ["ring", 8, 8, 7.6, 0.4], k, Color(BACKS[back_i].darkened(0.18)))
	var head_r := 3.6 if child else 3.1
	var head_y := 7.2 if child else 6.6
	if baby:
		head_r = 3.9
		head_y = 8.0
	# Long hair behind the head.
	if female and not baby:
		_raster(img, ["p", [8 - head_r - 0.6, head_y, 8 + head_r + 0.6, head_y, 8 + head_r + 0.9, head_y + 5.4, 8 - head_r - 0.9, head_y + 5.4]], k, hair.darkened(0.12))
	# Shoulders.
	var sh_top := head_y + head_r + 0.6
	_raster(img, ["p", [2.2, 16.5, 2.8, sh_top + 2.6, 5.4, sh_top + 0.4, 10.6, sh_top + 0.4, 13.2, sh_top + 2.6, 13.8, 16.5]], k, cloth)
	_raster(img, ["p", [6.6, sh_top + 0.4, 9.4, sh_top + 0.4, 8, sh_top + 2.4]], k, cloth.lightened(0.35))
	# Neck and head.
	_raster(img, ["r", 7.0, head_y + head_r - 1.2, 9.0, sh_top + 0.8], k, skin.darkened(0.12))
	_raster(img, ["c", 8, head_y, head_r], k, skin)
	# Hair cap.
	if baby:
		_raster(img, ["c", 8, head_y - head_r + 0.8, 1.2], k, hair)
	else:
		_raster(img, ["p", [8 - head_r - 0.3, head_y + 0.2, 8 - head_r * 0.7, head_y - head_r * 0.9, 8, head_y - head_r - 0.5,
			8 + head_r * 0.7, head_y - head_r * 0.9, 8 + head_r + 0.3, head_y + 0.2, 8 + head_r * 0.5, head_y - head_r * 0.45,
			8 - head_r * 0.5, head_y - head_r * 0.45]], k, hair)
	# Eyes and cheeks.
	_raster(img, ["c", 8 - head_r * 0.38, head_y + 0.4, 0.38], k, Color("#2a1a10"))
	_raster(img, ["c", 8 + head_r * 0.38, head_y + 0.4, 0.38], k, Color("#2a1a10"))
	_raster(img, ["c", 8 - head_r * 0.55, head_y + 1.4, 0.6], k, Color(0.9, 0.45, 0.4, 0.25))
	_raster(img, ["c", 8 + head_r * 0.55, head_y + 1.4, 0.6], k, Color(0.9, 0.45, 0.4, 0.25))
	_raster(img, ["l", 7.4, head_y + 1.9, 8.6, head_y + 1.9, 0.18], k, Color("#7a3a2a"))
	if elder and not female:
		_raster(img, ["p", [8 - head_r * 0.6, head_y + 1.4, 8 + head_r * 0.6, head_y + 1.4, 8 + head_r * 0.4, head_y + head_r + 0.6,
			8, head_y + head_r + 1.2, 8 - head_r * 0.4, head_y + head_r + 0.6]], k, Color("#e6e2da"))
	# Keep it round: clear outside the backdrop circle.
	var c := Vector2(size, size) * 0.5
	var r := float(size) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			if d > r - 0.5:
				var px := img.get_pixel(x, y)
				px.a *= clampf(r - d + 0.5, 0.0, 1.0)
				img.set_pixel(x, y, px)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex
