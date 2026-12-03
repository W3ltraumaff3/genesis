class_name CharacterRig
extends Node3D
## One villager on screen, independent of where its meshes and animations come
## from: a CharacterLibrary builds it (model, skeleton, AnimationPlayer, slot
## nodes) and handles the asset-specific parts (props, LOD, tinting);
## ValleyPeople only talks to this API.
##
## Animation runs in manual mode: the owner calls tick() with the frame delta
## and how often this rig should really update (animation LOD).

var library: CharacterLibrary
var look: Dictionary = {}
## Scaled holder of the model (height and width variation).
var model: Node3D
var skeleton: Skeleton3D
var player: AnimationPlayer
## Canonical clip currently playing (VillagerAnimMap.CLIPS).
var clip := ""
var hand := ""
var carry := ""
var lod := -1
var eyes_closed := false
var highlight := 0.0
## Slot name -> node (body, hair, hat, beard, hand, carry ...), filled by the library.
var slots: Dictionary = {}
## Asset-specific data the library keeps per rig.
var data: Dictionary = {}
var _accum := 0.0
var _count := 0
var _once := ""


## Starts (or keeps) a canonical clip. speed scales playback.
func play(clip_name: String, speed := 1.0, blend := 0.22) -> void:
	if _once != "" and clip_name != _once:
		if player.is_playing() and player.current_animation_position < player.current_animation_length - 0.05:
			player.speed_scale = 1.0
			return
		_once = ""
	if clip_name != clip:
		var anim := library.anim_name(self, clip_name)
		if anim == "":
			anim = library.anim_name(self, "idle")
		var first := clip == ""
		player.play(anim, 0.0 if first else blend)
		if first and player.current_animation_length > 0.0:
			# Desynchronise neighbours from the first frame on.
			player.seek(fposmod(float(look.get("blink", 0.0)) * 7.31, 1.0) * player.current_animation_length, true)
		clip = clip_name
	player.speed_scale = speed


## Plays a one-shot clip (wave), then play() resumes normal control.
func play_once(clip_name: String) -> void:
	if not library.has_clip(self, clip_name):
		return
	clip = ""
	play(clip_name, 1.0, 0.2)
	_once = clip_name


func is_busy() -> bool:
	return _once != ""


## Advances the animation; every > 1 updates only every n-th call with the summed delta.
func tick(delta: float, every: int = 1) -> void:
	_accum += delta
	_count += 1
	if _count >= every:
		player.advance(_accum)
		_accum = 0.0
		_count = 0


func anim_position() -> float:
	return player.current_animation_position if player.is_playing() else 0.0


func anim_length() -> float:
	return player.current_animation_length if player.is_playing() else 0.0


func set_hand(prop: String) -> void:
	if prop != hand:
		hand = prop
		library.set_prop(self, "hand", prop)


func set_carry(prop: String) -> void:
	if prop != carry:
		carry = prop
		library.set_prop(self, "carry", prop)


func set_lod(level: int) -> void:
	if level != lod:
		lod = level
		library.apply_lod(self, level)


func set_eyes_closed(v: bool) -> void:
	if v != eyes_closed:
		eyes_closed = v
		library.apply_eyes(self, v)


## Facial expression: name -> weight (missing names are reset to 0).
func set_expression(weights: Dictionary) -> void:
	var w := {"expr_smile": 0.0, "expr_sad": 0.0, "expr_open": 0.0, "expr_angry": 0.0}
	for k in weights:
		w[k] = weights[k]
	if str(w) != str(data.get("expr", "")):
		data["expr"] = str(w)
		library.apply_expression(self, w)


func set_highlight(v: float) -> void:
	highlight = v
	library.apply_highlight(self, v)
