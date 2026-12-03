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

## --- SIM additions ----------------------------------------------------------

## Host-only bookkeeping NET must not sync.
const NET_SKIP: Array[String] = ["low_mood_days", "arrived_tick"]

var founded_tick: int = 0
var low_mood_days: int = 0      ## consecutive days with mood < threshold (emigration, plan §4.2)
var leaving_tick: int = -1      ## announced departure tick (-1 = staying)
var leave_reasons: Array[String] = []
var tent: bool = false          ## newly arrived settlers camping in tents
var arrived_tick: int = 0
