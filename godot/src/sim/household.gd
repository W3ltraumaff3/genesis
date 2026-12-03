class_name Household
extends RefCounted
## A family or flat-share: the unit of housing and money (plan §4.2).

var id: int = 0
var name: String = ""           ## usually the family surname
var town_id: int = 0
var home_id: int = 0            ## Structure id, 0 = homeless/camping
var member_ids: PackedInt32Array = PackedInt32Array()
var purse: int = 0
var pantry: Dictionary = {}     ## good id -> int
var mood: float = 50.0          ## 0..100
