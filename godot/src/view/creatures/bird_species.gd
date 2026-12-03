class_name BirdSpecies
extends RefCounted
## Ambient bird species: mesh metrics (keep in sync with
## tools/blender/build_birds.py), plumage palettes, flight style, flock shape
## and how many flocks each graphics preset shows.

const MODEL := "res://assets/models/birds/birds.glb"
const NAMES: Array[String] = ["swallow", "crow", "buzzard", "duck", "sparrow"]

## Palette zones (UV.x of the mesh, bird.gdshader). 16/17 are the wing undersides.
enum Zone { BACK, BELLY, CROWN, FACE, THROAT, BREAST, BEAK, EYE, COVERTS, FLIGHT, TAIL, LEGS, FLANK, NECK, SPECULUM, RUMP, UNDER_COVERTS, UNDER_FLIGHT }
const ZONES := 18

## Flight patterns (shader `motion.w`): 0 steady flapping, 1 flap bursts and
## glides, 2 soaring with the odd few beats, 3 bounding (flap, wings shut).
enum Pattern { STEADY, BURSTS, SOAR, BOUND }

## Flock counts per preset: [flocks, birds per flock].
const PRESET_COUNTS := {
	"low": {"swallow": [2, 4], "crow": [1, 7], "buzzard": [1, 1], "duck": [1, 4], "sparrow": [1, 5]},
	"medium": {"swallow": [3, 5], "crow": [2, 8], "buzzard": [1, 1], "duck": [2, 5], "sparrow": [2, 6]},
	"high": {"swallow": [4, 5], "crow": [2, 11], "buzzard": [2, 1], "duck": [2, 6], "sparrow": [3, 6]},
	"ultra": {"swallow": [5, 5], "crow": [3, 11], "buzzard": [2, 1], "duck": [3, 6], "sparrow": [4, 6]},
}

const DATA := {
	"swallow": {
		# Mesh metrics (metres, model space): wing hinge |x| and legs.
		"shoulder": 0.013, "wrist": 0.063, "span": 0.166, "stand": 0.0,
		"size": 1.5, "size_jitter": 0.08,
		"speed": 10.5, "turn": 2.4, "climb": 4.0, "cruise": [1.8, 6.0], "clear": 1.2,
		"flap_hz": 7.5, "flap_amp": 50.0, "flap_mean": 6.0, "hand_lag": 0.7,
		"glide_dihedral": 4.0, "glide_sweep": 28.0, "upstroke_fold": 35.0, "tail_spread": 0.4,
		"pattern": Pattern.BURSTS, "burst_period": 1.1, "burst_on": 0.55,
		"delay": [0.25, 2.8], "lateral": 4.5, "vertical": 1.2, "wander": 2.5, "wander_hz": 0.45,
		"walk": 0.0, "lod_dist": 22.0, "view_dist": 0.0,
		"rough": 0.5, "sheen": 0.6, "mottle": 0.0, "alt_chance": 0.4,
		"pal": ["1c2a4a", "efe3cc", "1d2b4c", "2a3046", "a64a2a", "e9dcc4", "151515", "0a0a0a", "1b2746",
			"15192a", "161c30", "333333", "e2d3b8", "1d2b4c", "15192a", "e9dcc4", "e5dccb", "6e6a66"],
		"alt": {"1": "f2e8d8", "4": "b8603e", "5": "f0e4d2"},
	},
	"crow": {
		"shoulder": 0.040, "wrist": 0.215, "span": 0.452, "stand": 0.105,
		"size": 1.25, "size_jitter": 0.07,
		"speed": 9.0, "turn": 0.9, "climb": 2.5, "cruise": [12.0, 26.0], "clear": 6.0,
		"flap_hz": 3.6, "flap_amp": 42.0, "flap_mean": 3.0, "hand_lag": 0.6,
		"glide_dihedral": 6.0, "glide_sweep": 6.0, "upstroke_fold": 25.0, "tail_spread": 0.3,
		"pattern": Pattern.BURSTS, "burst_period": 3.2, "burst_on": 0.82,
		"delay": [0.25, 1.8], "lateral": 3.5, "vertical": 1.4, "wander": 0.7, "wander_hz": 0.15,
		"walk": 0.9, "lod_dist": 40.0, "view_dist": 0.0,
		"rough": 0.42, "sheen": 1.0, "mottle": 0.0, "alt_chance": 0.4,
		"pal": ["1b1c22", "1d1d22", "18181d", "1a1a1f", "1c1c21", "1d1d22", "2a2a2c", "0c0c0c", "1e1f27",
			"17181d", "18191e", "222222", "1c1c21", "1a1b20", "17181d", "1b1b20", "222228", "2c2c31"],
		# Rooks: bare grey face and pale bill.
		"alt": {"3": "45423f", "6": "6e6a64"},
	},
	"buzzard": {
		"shoulder": 0.050, "wrist": 0.290, "span": 0.600, "stand": 0.0,
		"size": 1.2, "size_jitter": 0.06,
		"speed": 9.0, "turn": 0.5, "climb": 1.2, "cruise": [45.0, 85.0], "clear": 25.0,
		"flap_hz": 2.8, "flap_amp": 38.0, "flap_mean": 4.0, "hand_lag": 0.5,
		"glide_dihedral": 10.0, "glide_sweep": 0.0, "upstroke_fold": 20.0, "tail_spread": 0.7,
		"pattern": Pattern.SOAR, "burst_period": 23.0, "burst_on": 0.06,
		"delay": [0.25, 0.25], "lateral": 0.0, "vertical": 0.0, "wander": 0.0, "wander_hz": 0.1,
		"walk": 0.0, "lod_dist": 40.0, "view_dist": 0.0,
		"rough": 0.8, "sheen": 0.0, "mottle": 0.55, "alt_chance": 0.3,
		"pal": ["5a3e28", "d9c4a0", "5f432c", "6a4a30", "b89a74", "6f4f33", "3a3633", "3b2414", "5d4129",
			"4a3524", "7a5c40", "d6b84a", "8a6a48", "5f432c", "4a3524", "cbb48e", "a48663", "e8e1d4"],
		# Pale morph.
		"alt": {"0": "6b4d33", "1": "ece2cf", "5": "c9ad86", "12": "bfa27c", "16": "d9c8aa"},
	},
	"duck": {
		"shoulder": 0.070, "wrist": 0.220, "span": 0.445, "stand": 0.035,
		"size": 1.15, "size_jitter": 0.05,
		"speed": 15.0, "turn": 1.0, "climb": 3.0, "cruise": [5.0, 14.0], "clear": 3.0,
		"flap_hz": 7.0, "flap_amp": 48.0, "flap_mean": 0.0, "hand_lag": 0.5,
		"glide_dihedral": 2.0, "glide_sweep": 10.0, "upstroke_fold": 15.0, "tail_spread": 0.1,
		"pattern": Pattern.STEADY, "burst_period": 1.0, "burst_on": 1.0,
		"delay": [0.25, 1.4], "lateral": 2.0, "vertical": 0.6, "wander": 0.35, "wander_hz": 0.2,
		"walk": 1.4, "lod_dist": 40.0, "view_dist": 0.0,
		"rough": 0.6, "sheen": 0.25, "mottle": 0.0, "alt_chance": 0.45,
		# Mallard drake: bottle-green head, white collar, chestnut breast.
		"pal": ["6e6a62", "cfccc5", "1d4d2c", "1f5a32", "f2f2ee", "6a3424", "d6c23c", "111111", "8a867e",
			"5d5953", "e8e6e0", "e07b26", "b3b1ab", "1e5530", "2b3f9e", "141414", "f0efea", "c9c7c2"],
		# Female: mottled brown.
		"alt": {"0": "6b5238", "1": "a88a62", "2": "4e3a26", "3": "9a7a52", "4": "a88a62", "5": "8a6a46",
			"6": "c27a34", "8": "6b5238", "9": "574634", "10": "8a6e4c", "12": "8a6a46", "13": "8f714b", "15": "6b5238",
			"16": "e6e0d4", "17": "bdb7ad"},
		"alt_mottle": 0.6,
	},
	"sparrow": {
		"shoulder": 0.016, "wrist": 0.061, "span": 0.117, "stand": 0.045,
		"size": 1.6, "size_jitter": 0.07,
		"speed": 7.0, "turn": 2.0, "climb": 3.0, "cruise": [2.0, 4.5], "clear": 1.0,
		"flap_hz": 11.0, "flap_amp": 60.0, "flap_mean": 5.0, "hand_lag": 0.6,
		"glide_dihedral": 0.0, "glide_sweep": 0.0, "upstroke_fold": 40.0, "tail_spread": 0.3,
		"pattern": Pattern.BOUND, "burst_period": 0.5, "burst_on": 0.55,
		"delay": [0.25, 1.2], "lateral": 1.5, "vertical": 0.5, "wander": 0.4, "wander_hz": 0.6,
		"walk": 0.5, "lod_dist": 22.0, "view_dist": 110.0,
		"rough": 0.8, "sheen": 0.0, "mottle": 0.5, "alt_chance": 0.5,
		# House sparrow cock: grey crown, chestnut nape, black bib.
		"pal": ["7a5634", "bcb6aa", "7d7d7a", "b5b2a8", "1c1a18", "a49f95", "2e2b28", "0f0f0f", "8b5a32",
			"5f4630", "5b4733", "b0866a", "a8a296", "8a5532", "5f4630", "8f8a80", "cfc8ba", "a29a8c"],
		"alt": {"0": "8a6b48", "1": "cbbfa8", "2": "8a7458", "3": "b9a888", "4": "c2b498", "5": "bfb193",
			"6": "a8957a", "8": "8f6e4a", "9": "6a5238", "10": "6e5840", "12": "bfb193", "13": "8a7458", "15": "b9ab90"},
	},
}


static func data(species: String) -> Dictionary:
	return DATA[species]


## [flocks, birds per flock] for a preset (unknown presets count as high).
## `scale` multiplies the flock count (Settings override "birds", 0 = none).
static func counts(preset: String, species: String, scale := 1.0) -> Vector2i:
	var p: Dictionary = PRESET_COUNTS.get(preset.to_lower(), PRESET_COUNTS["high"])
	var c: Array = p[species]
	var flocks := int(round(float(c[0]) * maxf(scale, 0.0)))
	return Vector2i(flocks, int(c[1]))


## Palette image: one row per species and variant (row = index * 2 + variant),
## ZONES columns, sRGB colours.
static func palette_image() -> Image:
	var img := Image.create(ZONES, NAMES.size() * 2, false, Image.FORMAT_RGBA8)
	for si in NAMES.size():
		var d: Dictionary = DATA[NAMES[si]]
		var pal: Array = d["pal"]
		var alt: Dictionary = d.get("alt", {})
		for z in ZONES:
			var c := Color(str(pal[z]))
			img.set_pixel(z, si * 2, c)
			img.set_pixel(z, si * 2 + 1, Color(str(alt[str(z)])) if alt.has(str(z)) else c)
	return img
