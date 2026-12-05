class_name SimFlows
extends RefCounted
## The goods record (economy.md §3c): where each good came from and went to,
## per day, so the Goods window can answer "where is my coal going?".
## Bookkeeping only: it never changes how the town plays.
##
## Town.flows = { day: int, days: [entry, ...] }; days[0] is today, then up to
## KEEP_DAYS full days, newest first. An entry:
##   g:    { good: { why: amount } }   signed: + came in, - went out
##   wait: { building type: { good: worker-minutes } }   workshops stuck without an input
##   miss: { good: { why: amount } }   demand that found the stores empty
## `why` is a reason of REASONS, "make:<type>" (a workshop made it) or
## "use:<type>" (a workshop used it as an input).

const KEEP_DAYS := 3
## Reasons besides make:/use: (names in GoodsWindow.REASON_NAMES).
const REASONS: Array[String] = ["sites", "returned", "households", "homes", "upgrades", "tenants", "wear",
	"trader", "towns", "festival", "gathered", "miracles"]


static func _today(town: Town) -> Dictionary:
	if town.flows.is_empty():
		town.flows = {"day": -1, "days": [_entry()]}
	return (town.flows["days"] as Array)[0]


static func _entry() -> Dictionary:
	return {"g": {}, "wait": {}, "miss": {}}


static func _add(d: Dictionary, a: String, b: String, n: int) -> void:
	var row: Dictionary = d.get(a, {})
	if row.is_empty():
		d[a] = row
	row[b] = int(row.get(b, 0)) + n


## Records a change of `amount` (signed) of `good` for `why` ("" = not a flow).
static func note(town: Town, good: String, why: String, amount: int) -> void:
	if why.is_empty() or amount == 0 or town == null:
		return
	_add(_today(town)["g"], good, why, amount)


## A workshop of `type` stood still for `minutes` worker-minutes without `good`.
static func wait(town: Town, type: String, good: String, minutes: int) -> void:
	if town == null or minutes <= 0:
		return
	_add(_today(town)["wait"], type, good, minutes)


## `n` of `good` wanted for `why` found the stores empty (households, homes, tenants).
static func missed(town: Town, good: String, why: String, n: int) -> void:
	if town == null or n <= 0:
		return
	_add(_today(town)["miss"], good, why, n)


## Starts a new day's entry when the day changed (SimEconomy.hourly).
static func roll(w: World, town: Town) -> void:
	_today(town)
	var d := w.day()
	if int(town.flows.get("day", -1)) == d:
		return
	var days: Array = town.flows["days"]
	if int(town.flows["day"]) >= 0:
		days.push_front(_entry())
		while days.size() > KEEP_DAYS + 1:
			days.pop_back()
	town.flows["day"] = d


## Per-day averages for the Goods window: over the full days kept (up to
## KEEP_DAYS); before the first full day, today so far (`days` 0).
## { days: int, goods: { good: { in: {why: f}, out: {why: f}, made: f, used: f,
##   net: f, missed: {why: f} } }, wait: { type: { good: worker-hours a day } } }
static func summary(town: Town) -> Dictionary:
	var out := {"days": 0, "goods": {}, "wait": {}}
	if town == null or town.flows.is_empty():
		return out
	var days: Array = town.flows.get("days", [])
	var use: Array = days.slice(1) if days.size() > 1 else days.slice(0, 1)
	var n := float(maxi(1, use.size()))
	out["days"] = days.size() - 1
	var goods: Dictionary = out["goods"]
	for e: Dictionary in use:
		var g: Dictionary = e.get("g", {})
		for good in g:
			var row := _row(goods, str(good))
			for why in g[good]:
				var v := float(int(g[good][why])) / n
				var side: Dictionary = row["in"] if v > 0.0 else row["out"]
				side[why] = float(side.get(why, 0.0)) + absf(v)
		var m: Dictionary = e.get("miss", {})
		for good in m:
			var row := _row(goods, str(good))
			for why in m[good]:
				row["missed"][why] = float(row["missed"].get(why, 0.0)) + float(int(m[good][why])) / n
		var wt: Dictionary = e.get("wait", {})
		for type in wt:
			var wrow: Dictionary = out["wait"].get(type, {})
			out["wait"][type] = wrow
			for good in wt[type]:
				wrow[good] = float(wrow.get(good, 0.0)) + float(int(wt[type][good])) / 60.0 / n
	for good in goods:
		var row: Dictionary = goods[good]
		# A reason both ways (hauling back, a trader buying and selling) counts
		# by its balance only.
		for why in (row["in"] as Dictionary).keys():
			if (row["out"] as Dictionary).has(why):
				var bal := float(row["in"][why]) - float(row["out"][why])
				row["in"].erase(why)
				row["out"].erase(why)
				if bal > 0.0:
					row["in"][why] = bal
				elif bal < 0.0:
					row["out"][why] = -bal
		var made := 0.0
		for why in row["in"]:
			made += float(row["in"][why])
		var used := 0.0
		for why in row["out"]:
			used += float(row["out"][why])
		row["made"] = made
		row["used"] = used
		row["net"] = made - used
	return out


static func _row(goods: Dictionary, good: String) -> Dictionary:
	if not goods.has(good):
		goods[good] = {"in": {}, "out": {}, "made": 0.0, "used": 0.0, "net": 0.0, "missed": {}}
	return goods[good]
