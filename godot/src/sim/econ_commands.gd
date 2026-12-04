class_name SimEconCommands
extends RefCounted
## ECON commands (economy.md §7, faith_and_goals.md §3-§4): validation with
## reasons and execution. Dispatched from the ECON section of SimCommands,
## so they share the replay log, NET and the Game queue.
##
##   configure_world  difficulty?: String, scenario?: String, rivals_win?: String, rivals_years?: int
##   set_policy       town: int, policy: "tax"|"auto_trade"|"trade_open"|"auto_upgrade_homes", value
##   trade            town: int, good: String, amount: int (> 0 buy, < 0 sell)
##   send_founders    town: int, site: int, households: [int], cart: {good: int}, name?: String
##   power_*          see SimPowers; answer_petition petition: int, decline?: bool

const OWN_TYPES: Array[String] = ["configure_world", "set_policy", "trade", "send_founders"]

const REASONS := {
	"bad_difficulty": "Unknown difficulty",
	"too_late": "Scenarios can only be chosen when the world begins",
	"unknown_scenario": "Unknown scenario",
	"bad_win": "Unknown win condition",
	"not_host": "Only the host can change the world settings",
	"bad_policy": "Unknown policy",
	"bad_value": "That value is not allowed for this policy",
	"no_trader": "No trader is in town",
	"bad_good": "Unknown goods",
	"bad_amount": "That amount is not possible",
	"not_enough_coins": "The treasury can't pay for that",
	"not_enough_goods": "Not enough in the storehouse",
	"trader_sold_out": "The trader can't trade that much",
	"tier_too_low": "Founding a new town needs a hamlet first",
	"one_settlement": "Each god builds one settlement; it grows with the stages",
	"no_households": "Choose households to send (someone must stay)",
	"other_household": "That household lives elsewhere",
	"cart_too_small": "The cart needs more supplies",
	"not_enough_faith": "Not enough faith",
	"no_materials": "Not enough materials in the stores to finish it",
	"not_site": "Only unfinished buildings can be hastened",
	"not_field": "Only a finished farm field can be blessed",
	"same_person": "Choose two different people",
	"no_feud": "There is no feud between them",
	"low_trust": "They don't trust you enough to listen",
	"cannot_move": "This can't be lifted (only finished buildings, not roads or fields)",
	"bad_target": "Not a valid place",
	"busy": "They are carrying something right now",
	"no_household": "There is no such household",
	"no_petition": "There is no such prayer",
	"petition_closed": "That prayer was already settled",
	"needs_deed": "This prayer is answered by building, not by a miracle",
	"use_miracle": "Answer this prayer with its miracle (Answer in the Prayers tab)",
	"tier_too_low_power": "This miracle needs a bigger settlement",
	"already_blessed": "This town is already blessed",
	"already_consecrated": "Already consecrated",
	"not_holy": "Only a shrine, a chapel, a garden or a fountain can be consecrated",
	"not_rivals": "Sermons in other towns only exist between rival gods",
	"own_town": "These people already follow you",
	"too_soon": "Too soon for another sermon here",
}


static func handles(type: String) -> bool:
	return OWN_TYPES.has(type) or SimPowers.TYPES.has(type)


static func fail(code: String, detail: String = "") -> Dictionary:
	var reason := str(REASONS.get(code, SimCommands.REASONS.get(code, code)))
	var r := {"ok": false, "code": code, "reason": reason}
	if not detail.is_empty():
		r["reason"] = "%s (%s)" % [reason, detail]
	return r


static func _as_bool(v: Variant) -> bool:
	match typeof(v):
		TYPE_BOOL:
			return v
		TYPE_INT, TYPE_FLOAT:
			return float(v) != 0.0
		TYPE_STRING, TYPE_STRING_NAME:
			return ["true", "1", "yes", "on"].has(str(v).to_lower())
	return false


## Canonical field types (network input may hold anything).
static func normalize(cmd: Dictionary) -> Dictionary:
	var c := cmd.duplicate(true)
	for k in ["town", "site", "structure", "person", "other", "household", "amount", "workplace", "rotation", "feud",
			"petition", "rivals_years"]:
		if c.has(k):
			c[k] = SimCommands.as_int(c[k])
	if c.has("tile"):
		c["tile"] = SimCommands.to_tile(c["tile"])
	for k in ["type", "difficulty", "scenario", "good", "policy", "name", "rivals_win"]:
		if c.has(k):
			c[k] = str(c[k])
	if c.has("decline"):
		c["decline"] = _as_bool(c["decline"])
	if c.has("value"):
		var v: Variant = c["value"]
		c["value"] = v if typeof(v) == TYPE_BOOL else str(v)
	if c.has("households"):
		var list: Array = []
		if c["households"] is Array:
			for h in c["households"]:
				list.append(SimCommands.as_int(h))
		c["households"] = list
	if c.has("cart"):
		var cart := {}
		if c["cart"] is Dictionary:
			for g in c["cart"]:
				cart[str(g)] = SimCommands.as_int(c["cart"][g])
		c["cart"] = cart
	return c


static func validate(w: World, player: int, cmd: Dictionary) -> Dictionary:
	var c := normalize(cmd)
	var t := str(c["type"])
	if SimPowers.TYPES.has(t):
		return SimPowers.validate(w, player, c)
	match t:
		"configure_world":
			if player != 0 and not w.players.is_empty() and int(w.players[0].get("id", 0)) != player:
				return fail("not_host")
			if c.has("difficulty") and not SimDifficulty.is_valid(str(c["difficulty"])):
				return fail("bad_difficulty")
			if c.has("scenario") and not str(c["scenario"]).is_empty() and str(c["scenario"]) != "sandbox":
				if not SimScenarios.ids().has(str(c["scenario"])):
					return fail("unknown_scenario")
				if w.tick != SimSetup.start_tick(w) or not w.scenario.is_empty():
					return fail("too_late")
			if c.has("rivals_win") and not SimRivals.WIN_MODES.has(str(c["rivals_win"])):
				return fail("bad_win")
			if c.has("rivals_years") and int(c["rivals_years"]) < 0:
				return fail("bad_amount")
			return SimCommands.result(true)
		"set_policy":
			var town: Town = w.towns.get(int(c.get("town", 0)))
			if town == null:
				return SimCommands.fail("no_town")
			if not SimCommands._may_act(w, player, town):
				return SimCommands.fail("not_your_town")
			match str(c.get("policy", "")):
				"tax":
					if not ["low", "normal", "high"].has(str(c.get("value", ""))):
						return fail("bad_value")
				"auto_trade", "trade_open", "auto_upgrade_homes":
					if not c.has("value"):
						return fail("bad_value")
				_:
					return fail("bad_policy")
			return SimCommands.result(true)
		"trade":
			var town: Town = w.towns.get(int(c.get("town", 0)))
			if town == null:
				return SimCommands.fail("no_town")
			if not SimCommands._may_act(w, player, town):
				return SimCommands.fail("not_your_town")
			var code := SimEconomy.trade_check(w, town, str(c.get("good", "")), int(c.get("amount", 0)))
			if not code.is_empty():
				return fail(code)
			var quote := SimEconomy.trade_quote(town, str(c["good"]), int(c["amount"]))
			return SimCommands.result(true, "", {"coins": quote})
		"send_founders":
			return SimTrade.check_founders(w, player, c)
	return SimCommands.fail("unknown_type")


static func execute(w: World, player: int, cmd: Dictionary) -> Dictionary:
	var c := normalize(cmd)
	var t := str(c["type"])
	if SimPowers.TYPES.has(t):
		return SimPowers.execute(w, player, c)
	var v := validate(w, player, c)
	if not bool(v["ok"]):
		return v
	var out := SimCommands.result(true)
	match t:
		"configure_world":
			if c.has("difficulty"):
				w.difficulty = str(c["difficulty"])
				out["difficulty"] = w.difficulty
			if c.has("scenario") and not str(c["scenario"]).is_empty() and str(c["scenario"]) != "sandbox":
				SimScenarios.setup(w, str(c["scenario"]))
				out["scenario"] = str(c["scenario"])
			if c.has("rivals_win") or c.has("rivals_years"):
				if not w.rivals.has("win"):
					w.rivals = {"win": "open", "years": 0, "winner": 0, "reason": ""}
				if c.has("rivals_win"):
					w.rivals["win"] = str(c["rivals_win"])
				if c.has("rivals_years"):
					w.rivals["years"] = int(c["rivals_years"])
		"set_policy":
			var town: Town = w.towns[int(c["town"])]
			var policy := str(c["policy"])
			town.policies[policy] = str(c["value"]) if policy == "tax" else _as_bool(c["value"])
			out["value"] = town.policies[policy]
		"trade":
			var town: Town = w.towns[int(c["town"])]
			out["coins"] = SimEconomy.trade(w, town, str(c["good"]), int(c["amount"]))
		"send_founders":
			out["id"] = SimTrade.send_founders(w, player, c).id
	return out
