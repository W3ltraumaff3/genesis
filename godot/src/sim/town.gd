class_name Town
extends RefCounted
## A settlement. Several per world (plan §4.8).

enum Tier { CAMP, HAMLET, VILLAGE, TOWN }

var id: int = 0
var name: String = ""
var founder_player: int = 0     ## Session player id of the founding god (0 = none)
var center: Vector2i = Vector2i.ZERO
var tier: int = Tier.CAMP
var treasury: int = 0           ## coins
var stock: Dictionary = {}      ## good id -> int (food, wood, stone, tools)
var attractiveness: float = 0.0 ## 0..100
