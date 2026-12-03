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

## --- SIM additions ----------------------------------------------------------

## ECON (faith_and_goals.md §1): player id -> 0..100 belief, fear and
## resentment toward each god; whether they work with a tool this hour; wages.
var devotion: Dictionary = {}
var fear: Dictionary = {}
var god_resentment: Dictionary = {}
var has_tool: bool = false
var wage_acc: float = 0.0
var paid_minutes: int = 0
var wages_owed: int = 0

## Host-only AI state NET must not sync (plans, paths, timers).
const NET_SKIP: Array[String] = ["steps", "path", "path_i", "timer", "act_acc", "need_acc", "camp_tile"]

## Current action ("sleep", "eat", "work", "haul", "build", "socialize",
## "pray", "wander", "play", "stock_pantry", "idle") and its remaining steps:
## [{ "k": "walk", "to": Vector2i } | { "k": "act", "t": int, "fx": String, ... }].
var action: String = "idle"
var steps: Array[Dictionary] = []
var path := PackedVector2Array()  ## remaining waypoints (tile coords) of the current walk
var path_i: int = 0
var timer: int = 0                ## ticks left in the current act step
var carry_good: String = ""
var carry_amount: int = 0
var camp_tile: Vector2i = Vector2i.ZERO  ## where a homeless person sleeps
var traits: Dictionary = {}       ## trait -> 0..100 (diligent, social, pious, ...)
## Counters for goals, tests and the register: meals, sleeps, work_minutes,
## build_minutes, delivered.
var stats: Dictionary = {}
## Structure id the person is inside (sleeping, eating at home, indoor work);
## 0 = outdoors. VIEW may hide people who are inside.
var inside: int = 0
var target_id: int = 0            ## structure the current action is about (site, workplace, home)
var need_acc: int = 0             ## ticks since the last needs update
var act_acc: int = 0               ## act ticks not yet applied to the effect
## Memories for social life and AI dialogue (plan §4.4), newest last:
## [{ "tick": int, "kind": String, "text": String, "who": int }]. Filled by later waves.
var memories: Array[Dictionary] = []
