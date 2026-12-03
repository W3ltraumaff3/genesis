class_name Person
extends RefCounted
## One villager. CONTRACT fields are read by VIEW (rendering), NET and UI.

enum Sex { FEMALE, MALE }
enum Stage { BABY, CHILD, TEEN, ADULT, ELDER }

var id: int = 0
var first_name: String = ""
var family_name: String = ""
var sex: int = Sex.FEMALE
var birth_tick: int = 0
var stage: int = Stage.ADULT
var alive: bool = true
var town_id: int = 0
var household_id: int = 0
var parent_ids: PackedInt32Array = PackedInt32Array()
var partner_id: int = 0
var profession: String = ""     ## "" (none), farmer, woodcutter, builder, miner, craftsman, merchant, baker, healer, priest, teacher
var workplace_id: int = 0
var appearance_seed: int = 0    ## drives body, skin, hair, clothes and portrait choice

## Position in tile coordinates (float). `prev_pos` is the position one tick
## earlier so the view can interpolate between ticks.
var pos: Vector2 = Vector2.ZERO
var prev_pos: Vector2 = Vector2.ZERO
var facing: float = 0.0         ## radians, 0 = +x

## Animation hint for VIEW: idle, walk, carry, work_hoe, work_axe, work_pick,
## build, sit, sleep, pray, talk, eat, play (children), dead.
var anim: String = "idle"
## What the person is doing, human-readable for UI ("Hauling 4 stone to the cottage").
var activity: String = ""

## Needs 0..100 (100 = fully satisfied).
var needs: Dictionary = {"hunger": 80.0, "energy": 80.0, "health": 100.0, "social": 60.0, "fun": 60.0, "comfort": 60.0, "faith": 50.0}
var happiness: float = 60.0
