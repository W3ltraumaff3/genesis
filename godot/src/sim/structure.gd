class_name Structure
extends RefCounted
## A building, road tile, field or decoration, from blueprint to finished.

enum State { PLANNED, BUILDING, DONE, RUIN }

var id: int = 0
var type: String = ""           ## id from res://src/data/buildings.json
var town_id: int = 0
var owner_player: int = 0       ## Session player id that placed it (0 = world/none)
var tile: Vector2i = Vector2i.ZERO   ## top-left tile of the footprint (unrotated)
var rotation: int = 0           ## quarter turns 0..3
var footprint: Vector2i = Vector2i.ONE  ## in tiles, after rotation
var state: int = State.PLANNED
var progress: float = 0.0       ## 0..1 construction progress while BUILDING
var stage: int = 0              ## visual stage: 0 stakes, 1 foundation, 2 frame, 3 done
var level: int = 1              ## upgrades (cottage -> house)
var variant_seed: int = 0       ## look variation for VIEW
var condition: float = 100.0    ## 0..100 wear
var delivered: Dictionary = {}  ## good id -> int delivered to the site
