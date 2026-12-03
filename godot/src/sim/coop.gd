class_name SimCoop
extends RefCounted
## Co-op commands and schedule (economy.md §6b.7): player trade and
## contracts (SimDeals), contributions (SimContrib), shared services
## (SimShared), merging towns (SimMerge); visits between towns
## (SimCrossTown). Dispatched from SimCommands, so they share validation,
## the replay log, NET and the Game queue.
##
##   offer_trade       town, to, give, give_amount, want, want_amount
##   accept_trade      offer          decline_trade offer      cancel_trade offer
##   propose_contract  town (the proposer's side), from, to, good, amount, coins, every, deliveries
##   accept_contract   contract       cancel_contract contract
##   contribute        town, structure, good, amount
##   set_sharing       structure, enabled
##   propose_merge     town, other, name?
##   accept_merge      merge          cancel_merge merge

const TYPES: Array[String] = ["offer_trade", "accept_trade", "decline_trade", "cancel_trade", "propose_contract",
	"accept_contract", "cancel_contract", "contribute", "set_sharing", "propose_merge", "accept_merge", "cancel_merge"]

const REASONS := {
	"bad_good": "Only the eight materials and coins can be traded",
	"bad_amount": "That amount is not possible",
	"same_town": "Choose another town",
	"no_route": "No road links these towns yet",
	"border_closed": "Their borders are closed to trade",
	"not_enough_goods": "Not enough in the storehouse",
	"not_enough_coins": "Not enough coins in the treasury",
	"too_many_offers": "Too many open offers from this town",
	"too_many_contracts": "Too many contracts for this town",
	"no_offer": "That offer is no longer open",
	"no_contract": "That contract is no longer open",
	"not_yours": "Only a god of one of these towns can do that",
	"bad_days": "Deliveries must come every 1 to 30 days",
	"not_a_site": "Only an unfinished building can take materials",
	"not_needed": "The site does not need that any more",
	"not_service": "Only healers, schools, chapels and other big services can be shared",
	"no_merge": "That proposal is no longer open",
	"not_touching": "Their lands must touch first: let the towns grow towards each other",
	"not_linked": "A road must link the two towns first",
	"merge_pending": "A proposal for these towns is already waiting",
}


static func handles(type: String) -> bool:
	return TYPES.has(type)


static func reason(code: String) -> String:
	return str(REASONS.get(code, SimEconCommands.REASONS.get(code, SimCommands.REASONS.get(code, code))))


static func fail(code: String, detail: String = "") -> Dictionary:
	var r := {"ok": false, "code": code, "reason": reason(code)}
	if not detail.is_empty():
		r["reason"] = "%s (%s)" % [r["reason"], detail]
	return r


## Canonical field types (network input may hold anything).
static func normalize(cmd: Dictionary) -> Dictionary:
	var c := cmd.duplicate(true)
	for k in ["town", "to", "from", "other", "offer", "contract", "merge", "structure", "give_amount", "want_amount",
			"amount", "coins", "every", "deliveries"]:
		if c.has(k):
			c[k] = SimCommands.as_int(c[k])
	for k in ["type", "give", "want", "good", "name"]:
		if c.has(k):
			c[k] = str(c[k])
	if c.has("enabled"):
		c["enabled"] = SimEconCommands._as_bool(c["enabled"])
	return c


static func validate(w: World, player: int, cmd: Dictionary) -> Dictionary:
	var c := normalize(cmd)
	match str(c.get("type", "")):
		"offer_trade":
			return SimDeals.check_offer(w, player, c)
		"accept_trade":
			return SimDeals.check_answer(w, player, c, "accept")
		"decline_trade":
			return SimDeals.check_answer(w, player, c, "decline")
		"cancel_trade":
			return SimDeals.check_answer(w, player, c, "cancel")
		"propose_contract":
			return SimDeals.check_contract(w, player, c)
		"accept_contract":
			return SimDeals.check_contract_answer(w, player, c, "accept")
		"cancel_contract":
			return SimDeals.check_contract_answer(w, player, c, "cancel")
		"contribute":
			return SimContrib.check(w, player, c)
		"set_sharing":
			return SimShared.check(w, player, c)
		"propose_merge":
			return SimMerge.check_propose(w, player, c)
		"accept_merge":
			return SimMerge.check_answer(w, player, c, "accept")
		"cancel_merge":
			return SimMerge.check_answer(w, player, c, "cancel")
	return SimCommands.fail("unknown_type")


static func execute(w: World, player: int, cmd: Dictionary) -> Dictionary:
	var v := validate(w, player, cmd)
	if not bool(v["ok"]):
		return v
	var c := normalize(cmd)
	match str(c["type"]):
		"offer_trade":
			return SimDeals.offer(w, player, c)
		"accept_trade":
			return SimDeals.answer(w, c, "accept")
		"decline_trade":
			return SimDeals.answer(w, c, "decline")
		"cancel_trade":
			return SimDeals.answer(w, c, "cancel")
		"propose_contract":
			return SimDeals.propose(w, player, c)
		"accept_contract":
			return SimDeals.answer_contract(w, c, "accept")
		"cancel_contract":
			return SimDeals.answer_contract(w, c, "cancel")
		"contribute":
			return SimContrib.contribute(w, c)
		"set_sharing":
			return SimShared.set_sharing(w, c)
		"propose_merge":
			return SimMerge.propose(w, player, c)
		"accept_merge":
			return SimMerge.answer(w, c, "accept")
		"cancel_merge":
			return SimMerge.answer(w, c, "cancel")
	return SimCommands.fail("unknown_type")


# --- Schedule ---------------------------------------------------------------------------

## Hourly (SimEcon.step): contract deliveries at coop.contract.hour.
static func hourly(w: World, hour: int) -> void:
	if hour == int(SimEconData.get_value("economy.coop.contract.hour", 9)) and not w.contracts.is_empty():
		SimDeals.contracts_due(w)


## Daily at 06:50 (end of SimEcon.daily_late).
static func daily(w: World) -> void:
	SimDeals.expire(w)
	SimMerge.expire(w)
	SimCrossTown.daily(w)
	SimShared.daily(w)
