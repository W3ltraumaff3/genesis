class_name SimDeals
extends RefCounted
## Player trade between towns (economy.md §6b.2): offers, gifts and standing
## contracts. Goods and coins leave a town when a deal is struck and arrive
## with caravans along the road (World.caravans, kind "deal"/"contract"),
## so everything stays conserved: coins on the road count in
## SimEconomy.money_total. Only the eight player materials and coins move.

const COINS := "coins"


static func cv(key: String, fallback: Variant) -> Variant:
	return SimEconData.get_value("economy.coop." + key, fallback)


## The eight tradable materials (economy.json coop.goods).
static func goods() -> Array[String]:
	var out: Array[String] = []
	for g in cv("goods", ["food", "goods", "wood", "stone", "tools", "bricks", "steel", "concrete"]):
		out.append(str(g))
	return out


# --- Who decides for a town ----------------------------------------------------------

## The gods of a town: its founder and the gods it gained by merging.
static func gods_of(town: Town) -> Array[int]:
	var out: Array[int] = []
	if town == null:
		return out
	if town.founder_player != 0:
		out.append(town.founder_player)
	for g in town.co_gods:
		if g != 0 and not out.has(g):
			out.append(g)
	return out


## True when `player` decides for `town` in deals, contracts, contributions,
## sharing and merging (economy.md §6b): the world, anyone in solo and in a
## co-op shared-town world, otherwise only the town's gods (or a god whose
## home it is; anyone for a town without a god).
static func may_deal(w: World, player: int, town: Town) -> bool:
	if town == null:
		return false
	if player == 0 or w.mode == "solo" or (w.mode == "coop" and not w.own_towns):
		return true
	var gods := gods_of(town)
	if gods.is_empty():
		return true
	return gods.has(player) or int(w.player_homes.get(player, 0)) == town.id


## Same decider for both towns (a shipment between one god's own towns).
static func one_side(w: World, player: int, a: Town, b: Town) -> bool:
	return may_deal(w, player, a) and may_deal(w, player, b)


## "" when goods may travel between the towns now, else a code.
static func route_code(w: World, a: Town, b: Town) -> String:
	if a == null or b == null:
		return "no_town"
	if a.id == b.id:
		return "same_town"
	if w.mode == "rivals" and not _same_god(a, b):
		if not bool(a.policies.get("trade_open", true)) or not bool(b.policies.get("trade_open", true)):
			return "border_closed"
	if not SimTrade.connected(w, a, b):
		return "no_route"
	return ""


static func _same_god(a: Town, b: Town) -> bool:
	for g in gods_of(a):
		if gods_of(b).has(g):
			return true
	return false


# --- Offers ----------------------------------------------------------------------------

static func is_payable(good: String) -> bool:
	return good == COINS or goods().has(good)


## What a town has of a good or of coins.
static func have(town: Town, good: String) -> int:
	return town.treasury if good == COINS else SimTowns.stock(town, good)


static func _lack_code(good: String) -> String:
	return "not_enough_coins" if good == COINS else "not_enough_goods"


static func _amount_ok(good: String, n: int, allow_zero: bool) -> bool:
	if n < (0 if allow_zero else 1):
		return false
	return n <= int(cv("max_coins", 9999)) if good == COINS else n <= int(cv("max_amount", 999))


static func open_offers(w: World, town_id: int) -> int:
	var n := 0
	for d in w.deals:
		if int(d["from"]) == town_id:
			n += 1
	return n


## Validation of offer_trade.
static func check_offer(w: World, player: int, c: Dictionary) -> Dictionary:
	var town: Town = w.towns.get(int(c.get("town", 0)))
	var to: Town = w.towns.get(int(c.get("to", 0)))
	if town == null or to == null:
		return SimCoop.fail("no_town")
	if town.id == to.id:
		return SimCoop.fail("same_town")
	if not may_deal(w, player, town):
		return SimCoop.fail("not_your_town")
	var give := str(c.get("give", ""))
	var want := str(c.get("want", ""))
	var give_n := int(c.get("give_amount", 0))
	var want_n := int(c.get("want_amount", 0))
	if not is_payable(give) or (want_n > 0 and not is_payable(want)) or (give == COINS and want == COINS and want_n > 0):
		return SimCoop.fail("bad_good")
	if not _amount_ok(give, give_n, false) or not _amount_ok(want if want_n > 0 else "food", want_n, true):
		return SimCoop.fail("bad_amount")
	var code := route_code(w, town, to)
	if not code.is_empty():
		return SimCoop.fail(code)
	if have(town, give) < give_n:
		return SimCoop.fail(_lack_code(give), "%d %s" % [give_n, give])
	if want_n > 0 and not one_side(w, player, town, to) and open_offers(w, town.id) >= int(cv("max_offers", 8)):
		return SimCoop.fail("too_many_offers")
	if want_n > 0 and one_side(w, player, town, to) and have(to, want) < want_n:
		return SimCoop.fail(_lack_code(want), "%s: %d %s" % [to.name, want_n, want])
	return SimCommands.result(true)


## offer_trade: a gift or a deal decided for both sides leaves at once,
## anything else waits for the other town's god.
static func offer(w: World, player: int, c: Dictionary) -> Dictionary:
	var town: Town = w.towns[int(c["town"])]
	var to: Town = w.towns[int(c["to"])]
	var d := {"id": SimEcon.next_id(w), "from": town.id, "to": to.id, "by": player, "give": str(c["give"]),
		"give_amount": int(c["give_amount"]), "want": str(c.get("want", "")) if int(c.get("want_amount", 0)) > 0 else "",
		"want_amount": int(c.get("want_amount", 0)), "created": w.tick,
		"expires": w.tick + int(cv("offer_days", 3)) * World.TICKS_PER_DAY}
	if int(d["want_amount"]) == 0 or one_side(w, player, town, to):
		ship(w, d, "deal")
		var text := "%s and %s struck a deal: %s" % [town.name, to.name, describe(d)]
		if int(d["want_amount"]) == 0:
			text = "%s sent %s a gift: %s" % [town.name, to.name, amount_text(str(d["give"]), int(d["give_amount"]))]
		SimEcon.event(w, "trade_accepted", to.id, text, [], [], {"deal": d["id"], "from": town.id, "to": to.id})
		return SimCommands.result(true, "", {"id": d["id"], "shipped": true})
	w.deals.append(d)
	SimEcon.event(w, "trade_offered", to.id, "%s offers %s: %s" % [town.name, to.name, describe(d)], [], [],
		{"deal": d["id"], "from": town.id, "to": to.id})
	return SimCommands.result(true, "", {"id": d["id"], "shipped": false})


static func find(list: Array[Dictionary], id: int) -> Dictionary:
	for d in list:
		if int(d["id"]) == id:
			return d
	return {}


## Validation of accept_trade / decline_trade / cancel_trade.
static func check_answer(w: World, player: int, c: Dictionary, how: String) -> Dictionary:
	var d := find(w.deals, int(c.get("offer", 0)))
	if d.is_empty():
		return SimCoop.fail("no_offer")
	var from: Town = w.towns.get(int(d["from"]))
	var to: Town = w.towns.get(int(d["to"]))
	if from == null or to == null:
		return SimCoop.fail("no_town")
	if how == "cancel":
		return SimCommands.result(true) if may_deal(w, player, from) else SimCoop.fail("not_yours")
	if not may_deal(w, player, to):
		return SimCoop.fail("not_your_town")
	if how == "accept":
		var code := route_code(w, from, to)
		if not code.is_empty():
			return SimCoop.fail(code)
		if have(from, str(d["give"])) < int(d["give_amount"]):
			return SimCoop.fail(_lack_code(str(d["give"])), "%s: %s" % [from.name, amount_text(str(d["give"]), int(d["give_amount"]))])
		if int(d["want_amount"]) > 0 and have(to, str(d["want"])) < int(d["want_amount"]):
			return SimCoop.fail(_lack_code(str(d["want"])), "%s" % amount_text(str(d["want"]), int(d["want_amount"])))
	return SimCommands.result(true)


static func answer(w: World, c: Dictionary, how: String) -> Dictionary:
	var d := find(w.deals, int(c["offer"]))
	w.deals.erase(d)
	var from: Town = w.towns[int(d["from"])]
	var to: Town = w.towns[int(d["to"])]
	match how:
		"accept":
			ship(w, d, "deal")
			SimEcon.event(w, "trade_accepted", from.id, "%s accepted the offer from %s: %s" % [to.name, from.name, describe(d)], [], [],
				{"deal": d["id"], "from": from.id, "to": to.id})
		"decline":
			SimEcon.event(w, "trade_declined", from.id, "%s declined the offer from %s" % [to.name, from.name], [], [],
				{"deal": d["id"], "from": from.id, "to": to.id})
		"cancel":
			SimEcon.event(w, "trade_declined", to.id, "%s withdrew its offer" % from.name, [], [],
				{"deal": d["id"], "from": from.id, "to": to.id})
	return SimCommands.result(true, "", {"id": d["id"]})


# --- Caravans ---------------------------------------------------------------------------

## Sends what a deal moves: goods leave both stocks, coins leave the payer's
## treasury, all travel by caravan and land on arrival (SimTrade.fine).
static func ship(w: World, d: Dictionary, kind: String) -> void:
	var a: Town = w.towns[int(d["from"])]
	var b: Town = w.towns[int(d["to"])]
	SimEconomy.reconcile(w)
	var legs: Array[Dictionary] = []
	var give := str(d["give"])
	var want := str(d.get("want", ""))
	var want_n := int(d.get("want_amount", 0))
	if give != COINS:
		legs.append({"src": a, "dst": b, "good": give, "amount": int(d["give_amount"])})
	if want_n > 0 and want != COINS:
		legs.append({"src": b, "dst": a, "good": want, "amount": want_n})
	var payer: Town = null
	var payee: Town = null
	var coins := 0
	if give == COINS:
		payer = a
		payee = b
		coins = int(d["give_amount"])
	elif want == COINS and want_n > 0:
		payer = b
		payee = a
		coins = want_n
	if legs.is_empty():
		legs.append({"src": payer, "dst": payee, "good": "", "amount": 0})
	for k in legs.size():
		var leg: Dictionary = legs[k]
		var src: Town = leg["src"]
		var dst: Town = leg["dst"]
		var good := str(leg["good"])
		var got := SimTowns.take_stock(src, good, int(leg["amount"]), "towns") if not good.is_empty() else 0
		if not good.is_empty():
			src.stats["exported_" + good] = int(src.stats.get("exported_" + good, 0)) + got
		var paid := 0
		if k == 0 and payer != null:
			paid = mini(coins, payer.treasury)
			payer.treasury -= paid
			SimEconomy.book(payer, "deal_paid", paid)
		var pay_to := 0
		if paid > 0:
			pay_to = payee.id
		caravan(w, src, dst, good, got, paid, pay_to, kind, int(d.get("id", 0)))
	SimEconomy._money(w)["expected"] = SimEconomy.money_total(w)


## One caravan along the road route (hours from its length).
static func caravan(w: World, src: Town, dst: Town, good: String, amount: int, coins: int, pay_to: int, kind: String,
		deal: int = 0, structure: int = 0) -> Dictionary:
	var length := int(SimTrade.route(w, src, dst).get("length", 0))
	var hours := maxf(1.0, float(length) / SimEconData.f("economy.trade.tiles_per_hour", 60.0))
	var c := {"id": SimEcon.next_id(w), "from": src.id, "to": dst.id, "good": good, "amount": amount, "coins": coins,
		"depart": w.tick, "arrive": w.tick + int(hours * World.TICKS_PER_HOUR), "kind": kind, "pay_to": pay_to, "deal": deal}
	if structure != 0:
		c["structure"] = structure
	w.caravans.append(c)
	return c


# --- Contracts -----------------------------------------------------------------------------

static func contracts_of(w: World, town_id: int) -> int:
	var n := 0
	for k in w.contracts:
		if int(k["from"]) == town_id or int(k["to"]) == town_id:
			n += 1
	return n


## Validation of propose_contract.
static func check_contract(w: World, player: int, c: Dictionary) -> Dictionary:
	var from: Town = w.towns.get(int(c.get("from", 0)))
	var to: Town = w.towns.get(int(c.get("to", 0)))
	if from == null or to == null:
		return SimCoop.fail("no_town")
	if from.id == to.id:
		return SimCoop.fail("same_town")
	var side := int(c.get("town", 0))
	if side != from.id and side != to.id:
		return SimCoop.fail("bad_command")
	if not may_deal(w, player, w.towns[side]):
		return SimCoop.fail("not_your_town")
	var good := str(c.get("good", ""))
	if not goods().has(good):
		return SimCoop.fail("bad_good")
	if not _amount_ok(good, int(c.get("amount", 0)), false) or not _amount_ok(COINS, int(c.get("coins", -1)), true):
		return SimCoop.fail("bad_amount")
	var every := int(c.get("every", 0))
	if every < 1 or every > int(cv("contract.max_every", 30)):
		return SimCoop.fail("bad_days")
	var n := int(c.get("deliveries", 0))
	if n < 0 or n > int(cv("contract.max_deliveries", 100)):
		return SimCoop.fail("bad_amount")
	var code := route_code(w, from, to)
	if not code.is_empty():
		return SimCoop.fail(code)
	var cap := int(cv("max_contracts", 6))
	if contracts_of(w, from.id) >= cap or contracts_of(w, to.id) >= cap:
		return SimCoop.fail("too_many_contracts")
	return SimCommands.result(true)


static func propose(w: World, player: int, c: Dictionary) -> Dictionary:
	var from: Town = w.towns[int(c["from"])]
	var to: Town = w.towns[int(c["to"])]
	var k := {"id": SimEcon.next_id(w), "from": from.id, "to": to.id, "by": player, "side": int(c["town"]),
		"good": str(c["good"]), "amount": int(c["amount"]), "coins": int(c["coins"]), "every": int(c["every"]),
		"deliveries": int(c.get("deliveries", 0)), "done": 0, "missed": 0, "next": 0, "state": "proposed",
		"created": w.tick, "expires": w.tick + int(cv("offer_days", 3)) * World.TICKS_PER_DAY}
	w.contracts.append(k)
	if one_side(w, player, from, to):
		_activate(w, k)
	else:
		var other := to.id if int(k["side"]) == from.id else from.id
		SimEcon.event(w, "contract_proposed", other, "%s proposes a contract: %s" % [(w.towns[int(k["side"])] as Town).name,
			contract_text(w, k)], [], [], {"contract": k["id"], "from": from.id, "to": to.id})
	return SimCommands.result(true, "", {"id": k["id"], "active": str(k["state"]) == "active"})


static func _activate(w: World, k: Dictionary) -> void:
	k["state"] = "active"
	k["expires"] = 0
	# Each contract leaves at its own minute between 09:02 and 10:59 (spread day).
	var hour := int(cv("contract.hour", 9)) * World.TICKS_PER_HOUR + 2 + 3 * ((int(k["id"]) * 7) % 40)
	var day0 := w.tick - w.tick % World.TICKS_PER_DAY
	k["next"] = day0 + hour if w.tick < day0 + hour else day0 + World.TICKS_PER_DAY + hour
	SimEcon.event(w, "contract_started", int(k["to"]), "Contract agreed: %s" % contract_text(w, k), [], [],
		{"contract": k["id"], "from": k["from"], "to": k["to"]})


## Validation of accept_contract / cancel_contract.
static func check_contract_answer(w: World, player: int, c: Dictionary, how: String) -> Dictionary:
	var k := find(w.contracts, int(c.get("contract", 0)))
	if k.is_empty():
		return SimCoop.fail("no_contract")
	var from: Town = w.towns.get(int(k["from"]))
	var to: Town = w.towns.get(int(k["to"]))
	if how == "accept":
		if str(k["state"]) != "proposed":
			return SimCoop.fail("no_contract")
		var other: Town = to if int(k["side"]) == int(k["from"]) else from
		if not may_deal(w, player, other):
			return SimCoop.fail("not_your_town")
		var code := route_code(w, from, to)
		if not code.is_empty():
			return SimCoop.fail(code)
		return SimCommands.result(true)
	if not may_deal(w, player, from) and not may_deal(w, player, to):
		return SimCoop.fail("not_yours")
	return SimCommands.result(true)


static func answer_contract(w: World, c: Dictionary, how: String) -> Dictionary:
	var k := find(w.contracts, int(c["contract"]))
	if how == "accept":
		_activate(w, k)
	else:
		_end(w, k, "cancelled")
	return SimCommands.result(true, "", {"id": k["id"]})


static func _end(w: World, k: Dictionary, why: String) -> void:
	w.contracts.erase(k)
	var text := "The contract ended: %s" % contract_text(w, k)
	match why:
		"cancelled":
			text = "The contract was cancelled: %s" % contract_text(w, k)
		"missed":
			text = "The contract broke down after missed deliveries: %s" % contract_text(w, k)
		"expired":
			text = "The proposed contract was never answered: %s" % contract_text(w, k)
	for tid in [int(k["from"]), int(k["to"])]:
		if w.towns.has(tid):
			SimEcon.event(w, "contract_ended", tid, text, [], [], {"contract": k["id"], "why": why})


## Due deliveries of active contracts (ascending id; SimCoop.fine, every 10 ticks).
static func contracts_due(w: World) -> void:
	var due: Array[Dictionary] = []
	for k in w.contracts:
		if str(k["state"]) == "active" and int(k["next"]) <= w.tick:
			due.append(k)
	for k in due:
		var from: Town = w.towns.get(int(k["from"]))
		var to: Town = w.towns.get(int(k["to"]))
		k["next"] = int(k["next"]) + int(k["every"]) * World.TICKS_PER_DAY
		var why := ""
		if from == null or to == null:
			_end(w, k, "missed")
			continue
		why = route_code(w, from, to)
		if why.is_empty() and SimTowns.stock(from, str(k["good"])) < int(k["amount"]):
			why = "not_enough_goods"
		if why.is_empty() and to.treasury < int(k["coins"]):
			why = "not_enough_coins"
		if why.is_empty():
			ship(w, {"id": k["id"], "from": from.id, "to": to.id, "give": str(k["good"]), "give_amount": int(k["amount"]),
				"want": COINS, "want_amount": int(k["coins"])}, "contract")
			k["done"] = int(k["done"]) + 1
			k["missed"] = 0
			if int(k["deliveries"]) > 0 and int(k["done"]) >= int(k["deliveries"]):
				_end(w, k, "done")
			continue
		k["missed"] = int(k["missed"]) + 1
		var who := from.name if why == "not_enough_goods" else (to.name if why == "not_enough_coins" else "the road")
		var reason := str(SimCoop.reason(why))
		for tid in [from.id, to.id]:
			SimEcon.event(w, "contract_missed", tid, "A delivery was missed (%s: %s): %s" % [who, reason.to_lower(), contract_text(w, k)],
				[], [], {"contract": k["id"], "code": why})
		if int(k["missed"]) >= int(cv("contract.max_missed", 3)):
			_end(w, k, "missed")


## Daily: offers and proposals nobody answered expire.
static func expire(w: World) -> void:
	for d in w.deals.duplicate():
		if int(d["expires"]) <= w.tick or not w.towns.has(int(d["from"])) or not w.towns.has(int(d["to"])):
			w.deals.erase(d)
			if w.towns.has(int(d["from"])):
				SimEcon.event(w, "trade_expired", int(d["from"]), "Nobody answered the offer: %s" % describe(d), [], [], {"deal": d["id"]})
	for k in w.contracts.duplicate():
		if str(k["state"]) == "proposed" and int(k["expires"]) <= w.tick:
			_end(w, k, "expired")


# --- Text -----------------------------------------------------------------------------------

static func amount_text(good: String, n: int) -> String:
	if good == COINS:
		return "%d coins" % n
	return "%d %s" % [n, good]


static func describe(d: Dictionary) -> String:
	if int(d.get("want_amount", 0)) <= 0:
		return amount_text(str(d["give"]), int(d["give_amount"])) + " as a gift"
	return "%s for %s" % [amount_text(str(d["give"]), int(d["give_amount"])), amount_text(str(d["want"]), int(d["want_amount"]))]


static func contract_text(w: World, k: Dictionary) -> String:
	var from: Town = w.towns.get(int(k["from"]))
	var to: Town = w.towns.get(int(k["to"]))
	var t := "%s sends %s %d %s every %d %s" % [from.name if from != null else "?", to.name if to != null else "?",
		int(k["amount"]), str(k["good"]), int(k["every"]), "day" if int(k["every"]) == 1 else "days"]
	if int(k["coins"]) > 0:
		t += " for %d coins" % int(k["coins"])
	return t
