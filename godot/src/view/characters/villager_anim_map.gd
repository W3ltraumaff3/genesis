class_name VillagerAnimMap
extends RefCounted
## Turns SIM's animation hint (Person.anim) plus what the view knows (moving,
## speed, carried goods, a baby in the arms, a cane) into a canonical clip and
## props. Clip names are the canonical set every CharacterLibrary maps to its
## own animations (CLIPS).

const CLIPS: Array[String] = ["idle", "walk", "run", "carry_walk", "carry_idle", "shoulder_walk", "shoulder_idle",
	"baby_walk", "baby_idle", "cane_walk", "cane_idle", "hoe", "chop", "pick", "hammer", "sit", "sit_talk",
	"sleep", "dead", "pray", "talk", "eat", "play_skip", "play_jump", "wave"]
## Every hint SIM may send (Person.anim).
const HINTS: Array[String] = ["idle", "walk", "carry", "work_hoe", "work_axe", "work_pick", "build", "sit", "sleep",
	"pray", "talk", "eat", "play", "dead"]
## Hand props and carried goods every library must provide.
const HAND_PROPS: Array[String] = ["hoe", "axe", "pick", "hammer", "cane", "bread", "basket"]
const CARRY_PROPS: Array[String] = ["crate", "sack", "stone", "logs", "sack_shoulder", "baby"]

## Metres per second above which a walker runs.
const RUN_SPEED := 3.2
## Ground covered per walk/run cycle by the reference adult (metres).
const STRIDE := {"walk": 1.3, "run": 2.3, "carry_walk": 1.15, "shoulder_walk": 1.2, "baby_walk": 1.15,
	"cane_walk": 0.9, "play_skip": 1.2}
const WORK := {"work_hoe": ["hoe", "hoe"], "work_axe": ["chop", "axe"], "work_pick": ["pick", "pick"], "build": ["hammer", "hammer"]}


## Carried good -> carry prop.
static func carry_prop(good: String) -> String:
	match good:
		"":
			return ""
		"wood", "logs", "timber", "planks":
			return "logs"
		"stone":
			return "stone"
		"food", "grain", "flour", "bread", "wheat", "vegetables":
			return "sack"
	return "crate"


## Result: {clip, hand ("" or HAND_PROPS), carry ("" or CARRY_PROPS), eyes_closed, stride (m per cycle, 0 = fixed tempo)}.
static func resolve(hint: String, stage: int, profession: String, moving: bool, speed: float, carry_good: String,
		holds_baby: bool, cane: bool) -> Dictionary:
	var out := {"clip": "idle", "hand": "", "carry": "", "eyes_closed": false, "stride": 0.0}
	if hint == "walk" and carry_good != "":
		hint = "carry"
	if stage == Person.Stage.BABY:
		match hint:
			"sleep", "dead":
				out["clip"] = hint
				out["eyes_closed"] = true
			_:
				out["clip"] = "walk" if moving else "idle"
		return _stride(out)
	match hint:
		"walk", "idle":
			if holds_baby:
				out["clip"] = "baby_walk" if moving else "baby_idle"
				out["carry"] = "baby"
			elif cane:
				out["clip"] = "cane_walk" if moving else "cane_idle"
				out["hand"] = "cane"
			elif moving:
				out["clip"] = "run" if speed > RUN_SPEED else "walk"
				if hint == "walk" and (profession == "baker" or profession == "merchant"):
					out["hand"] = "basket"
		"carry":
			var prop := carry_prop(carry_good if carry_good != "" else "tools")
			out["carry"] = prop
			var shoulder := prop == "logs"
			if moving:
				out["clip"] = "shoulder_walk" if shoulder else "carry_walk"
			else:
				out["clip"] = "shoulder_idle" if shoulder else "carry_idle"
		"work_hoe", "work_axe", "work_pick", "build":
			out["clip"] = WORK[hint][0]
			out["hand"] = WORK[hint][1]
		"sit":
			out["clip"] = "sit"
		"talk":
			out["clip"] = "talk"
		"eat":
			out["clip"] = "eat"
			out["hand"] = "bread"
		"pray":
			out["clip"] = "pray"
			out["eyes_closed"] = true
		"sleep", "dead":
			out["clip"] = hint
			out["eyes_closed"] = true
		"play":
			out["clip"] = "play_skip" if moving else "play_jump"
		_:
			out["clip"] = "walk" if moving else "idle"
	return _stride(out)


static func _stride(out: Dictionary) -> Dictionary:
	out["stride"] = float(STRIDE.get(out["clip"], 0.0))
	return out
