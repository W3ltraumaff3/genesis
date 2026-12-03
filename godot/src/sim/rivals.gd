class_name SimRivals
extends RefCounted
## Rival gods (faith_and_goals.md §7): congregations, standings and win
## conditions. Builders only build their own god's blueprints
## (SimHooks.may_work_on).

const WIN_MODES: Array[String] = ["tier", "devotees", "open"]


## [{ player, name, devotees, towns, best_tier, faith, share }] sorted by
## devotees (then faith, then id).
static func standings(w: World) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var counts := {}
	var total := 0
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if not p.alive:
			continue
		total += 1
		var g := SimFaith.congregation(w, p)
		if g != 0:
			counts[g] = int(counts.get(g, 0)) + 1
	for g in SimFaith.gods(w):
		var towns := 0
		var best := -1
		for tid in w.towns:
			var t: Town = w.towns[tid]
			if t.founder_player == g:
				towns += 1
				best = maxi(best, t.tier)
		var name := "God %d" % g
		for pl in w.players:
			if int(pl.get("id", -1)) == g:
				name = str(pl.get("name", name))
		out.append({"player": g, "name": name, "devotees": int(counts.get(g, 0)), "towns": towns, "best_tier": best,
			"faith": SimFaith.pool(w, g), "share": float(counts.get(g, 0)) / float(total) if total > 0 else 0.0})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["devotees"]) != int(b["devotees"]):
			return int(a["devotees"]) > int(b["devotees"])
		if not is_equal_approx(float(a["faith"]), float(b["faith"])):
			return float(a["faith"]) > float(b["faith"])
		return int(a["player"]) < int(b["player"]))
	return out


## 06:00: win checks (first to Town tier, or most devotees after N years).
static func daily(w: World) -> void:
	if w.mode != "rivals":
		return
	if not w.rivals.has("win"):
		w.rivals = {"win": "open", "years": 0, "winner": 0, "reason": ""}
	w.rivals["standings"] = standings(w)
	if int(w.rivals.get("winner", 0)) != 0:
		return
	var table: Array = w.rivals["standings"]
	match str(w.rivals.get("win", "open")):
		"tier":
			for row in table:
				if int(row["best_tier"]) >= Town.Tier.TOWN:
					_win(w, int(row["player"]), "%s reached Town tier first" % row["name"])
					return
		"devotees":
			var years := int(w.rivals.get("years", 2))
			if years > 0 and w.day() >= years * World.DAYS_PER_YEAR and not table.is_empty():
				_win(w, int(table[0]["player"]), "%s has the most devotees after %d years" % [table[0]["name"], years])


static func _win(w: World, player: int, reason: String) -> void:
	w.rivals["winner"] = player
	w.rivals["reason"] = reason
	w.rivals["win_tick"] = w.tick
	SimEcon.event(w, "rivals_won", 0, reason, [], [], {"player": player})


## Whether a person may build a structure (rival gods: only their god's).
static func may_work_on(w: World, p: Person, s: Structure) -> bool:
	if w.mode != "rivals" or s.owner_player == 0:
		return true
	var b := SimCatalog.building(s.type)
	if SimCatalog.is_road(b) or s.type == "market":
		return true
	return SimFaith.congregation(w, p) == s.owner_player
