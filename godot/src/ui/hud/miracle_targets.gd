class_name MiracleTargets
extends RefCounted
## Miracles on a chosen person (ui.md §10, "Targeting a person"): which powers
## apply to them, the commands they build and the second-target choices
## (nudge partners, feuds to mediate, workplaces to command), each validated
## as the full command on the (replica) world with PowersPanel.check_command.
## Pure and static: candidate lists come from the local world, the host
## validates the command again. Courtship rules are SIM's own helpers
## (SimSocial.can_court, are_kin, crush_of), never copied here; partners
## may come from a town linked by road (SimCrossTown.linked, ui.md §11c).

## Power targets that act on a person (or, for "household", their household).
const PERSON_KINDS: Array[String] = ["person", "household"]


static func _t(text: String) -> String:
	return TranslationServer.translate(text)


## The living person `pid`, or null.
static func person(w: World, pid: int) -> Person:
	if w == null or pid == 0:
		return null
	var p: Person = w.people.get(pid)
	return p if p != null and p.alive else null


## True when a power acts on a person or their household (so a chosen
## person can be its target).
static func applies(d: Dictionary) -> bool:
	return PERSON_KINDS.has(str(d.get("target", "")))


## The first target of a power on `p`: the person, or their household.
static func first_target(d: Dictionary, p: Person) -> Dictionary:
	var tile := Vector2i(p.pos.round())
	if str(d.get("target", "")) == "household":
		return {"kind": "household", "id": p.household_id, "tile": tile}
	return {"kind": "person", "id": p.id, "tile": tile}


## The command of a power on a picked target (the panel's command path).
static func build_command(w: World, town_id: int, type: String, d: Dictionary, target: Dictionary) -> Dictionary:
	var cmd := {"type": type, "power": d["id"], "town": town_id, "target_kind": target["kind"],
		"target": int(target.get("id", 0))}
	var tile: Vector2i = target.get("tile", Vector2i(-1, -1))
	if tile.x >= 0:
		cmd["tile"] = [tile.x, tile.y]
	match str(target["kind"]):
		"person":
			cmd["person"] = int(target["id"])
			var p: Person = w.people.get(int(target["id"])) if w != null else null
			if p != null:
				cmd["town"] = p.town_id
		"structure":
			cmd["structure"] = int(target["id"])
			var s: Structure = w.structures.get(int(target["id"])) if w != null else null
			if s != null:
				cmd["town"] = s.town_id
		"household":
			cmd["household"] = int(target["id"])
			var hh: Household = w.households.get(int(target["id"])) if w != null else null
			if hh != null:
				cmd["town"] = hh.town_id
		"town":
			cmd["town"] = int(target["id"])
			cmd.erase("tile")
	if d.has("amount"):
		cmd["amount"] = int(d["amount"])
	return cmd


# --- nudge hearts -----------------------------------------------------------------------

## Why `p` can't be matched ("" when SimSocial.can_court says they can).
static func court_block(w: World, p: Person) -> String:
	if SimSocial.can_court(w, p):
		return ""
	if not p.alive:
		return _t("Not among the living")
	if p.leaving:
		return _t("Leaving the valley")
	if p.partner_id != 0:
		return _t("Already married")
	if p.stage < Person.Stage.ADULT:
		return _t("Too young to court")
	if p.stage > Person.Stage.ADULT:
		return _t("Too old to court")
	if float(SimPeople.age_years(w, p)) < SimCatalog.balf("social.marry_min_age", 18):
		return _t("Too young to court")
	return _t("Too old to court")


## Mutual affection: both directions averaged.
static func mutual_affection(a: Person, b: Person) -> float:
	return (SimSocial.affection(a, b.id) + SimSocial.affection(b, a.id)) * 0.5


static func affection_word(v: float) -> String:
	if v >= SimCatalog.balf("social.friend_affection", 60.0):
		return _t("Close")
	if v >= SimCatalog.balf("social.crush_affection", 25.0):
		return _t("Fond of each other")
	if v >= 5.0:
		return _t("Friendly")
	if v <= -20.0:
		return _t("Dislike each other")
	return _t("Barely know each other")


## How `q` stands towards `p` in love: sweet on p, courting p, also looking,
## or fond of someone else. For `q` of another town (linked to p's) their
## crush is looked for across the linked towns too (SimSocial.crush_of stays
## within a town on purpose: people walk to their crush).
static func looking_hint(w: World, p: Person, q: Person) -> String:
	var crush: Person = crush_across(w, q) if q.town_id != p.town_id else SimSocial.crush_of(w, q)
	if crush != null and crush.id == p.id:
		return _t("Sweet on %s") % p.first_name
	var r: Dictionary = q.relations.get(p.id, {})
	if int(r.get("courtship", 0)) > 0:
		return _t("Courting %s") % p.first_name
	if crush == null:
		return _t("Also looking")
	return _t("Fond of someone else")


## The eligible single `q` likes most in their own town or a linked town
## (affection >= social.crush_affection, the rule of SimSocial.crush_of), or null.
static func crush_across(w: World, q: Person) -> Person:
	if not SimSocial.can_court(w, q):
		return null
	var best: Person = null
	var best_a := SimCatalog.balf("social.crush_affection", 25.0)
	var links: Dictionary = {}
	var keys: Array = q.relations.keys()
	keys.sort()
	for oid in keys:
		var a := float((q.relations[oid] as Dictionary).get("affection", 0.0))
		if a < best_a:
			continue
		var o: Person = w.people.get(oid)
		if o == null or not SimSocial.can_court(w, o) or SimSocial.are_kin(q, o):
			continue
		if o.town_id != q.town_id:
			if not links.has(o.town_id):
				links[o.town_id] = SimCrossTown.linked_ids(w, q.town_id, o.town_id)
			if not bool(links[o.town_id]):
				continue
		best = o
		best_a = a
	return best


## Name of a town ("" when unknown).
static func town_name(w: World, tid: int) -> String:
	var t: Town = w.towns.get(tid)
	return t.name if t != null else ""


## People `p` could marry (SIM's courtship rules: both free to court, not
## kin; from p's own town or a town linked to it, SimCrossTown.linked),
## best mutual affection first, then by name, then id. Singles of another
## town carry their town in the row ("Ben Miller, 26 · of Oakford · ...")
## and in "town" (their town id).
static func nudge_partners(w: World, p: Person) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if p == null or not SimSocial.can_court(w, p):
		return out
	var towns: Array[int] = [p.town_id]
	for tid in World.sorted_ids(w.towns):
		if int(tid) != p.town_id and SimCrossTown.linked_ids(w, p.town_id, int(tid)):
			towns.append(int(tid))
	for tid in towns:
		for qid in SimTowns.residents(w, tid):
			var q: Person = w.people.get(qid)
			if q == null or q.id == p.id or q.town_id != tid or not SimSocial.can_court(w, q) or SimSocial.are_kin(p, q):
				continue
			out.append(_partner_entry(w, p, q))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if absf(float(a["affection"]) - float(b["affection"])) > 0.001:
			return float(a["affection"]) > float(b["affection"])
		if str(a["sort"]) != str(b["sort"]):
			return str(a["sort"]) < str(b["sort"])
		return int(a["id"]) < int(b["id"]))
	return out


static func _partner_entry(w: World, p: Person, q: Person) -> Dictionary:
	var aff := mutual_affection(p, q)
	var hint := looking_hint(w, p, q)
	var family := GameUiData.household_name(w, q)
	var text := "%s, %d" % [GameUiData.display_name(q), GameUiData.age_years(w, q)]
	var away := q.town_id != p.town_id
	if away:
		text += " · " + _t("of %s") % town_name(w, q.town_id)
	if family != "":
		text += " · " + _t("%s family") % family
	text += " · %s · %s (%d)" % [hint, affection_word(aff), int(round(aff))]
	var tip := _t("%s and %s: affection %d / %d") % [p.first_name, q.first_name, int(round(SimSocial.affection(p, q.id))),
		int(round(SimSocial.affection(q, p.id)))]
	if away:
		tip += "
" + _t("%s lives in %s, a town linked by road") % [q.first_name, town_name(w, q.town_id)]
	return {"id": q.id, "person": q.id, "town": q.town_id, "affection": aff, "short": _t("%s and %s") % [p.first_name, q.first_name],
		"hint": hint, "family": family, "sort": (q.family_name + " " + q.first_name).to_lower(), "text": text,
		"extra": {"other": q.id}, "tip": tip}


# --- mediate --------------------------------------------------------------------------

## A household's representative: its eldest living adult (or elder), else its
## eldest living member; 0 when empty.
static func representative(w: World, hid: int) -> int:
	var hh: Household = w.households.get(hid)
	if hh == null:
		return 0
	var best: Person = null
	var best_adult := false
	for q in SimTowns.members(w, hh):
		if not q.alive:
			continue
		var adult := q.stage >= Person.Stage.ADULT
		if best == null or (adult and not best_adult) or (adult == best_adult and (q.birth_tick < best.birth_tick
				or (q.birth_tick == best.birth_tick and q.id < best.id))):
			best = q
			best_adult = adult
	return best.id if best != null else 0


static func cause_text(cause: String) -> String:
	match cause:
		"theft":
			return _t("over a theft")
		"insult":
			return _t("over an insult")
		"broken_promise":
			return _t("over a broken promise")
	return _t("over %s") % cause.replace("_", " ") if cause != "" else ""


## The feuds of `p`'s household, hottest first: {feud, household, person, text}.
static func feud_options(w: World, p: Person) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if p == null or p.household_id == 0:
		return out
	for f in SimSocial.feuds_of(w, p.household_id):
		var other := int(f["b"]) if int(f["a"]) == p.household_id else int(f["a"])
		var hh: Household = w.households.get(other)
		var rep := representative(w, other)
		var name := hh.name if hh != null else "?"
		var parts: Array[String] = [_t("The %s") % name]
		var cause := cause_text(str(f.get("cause", "")))
		if cause != "":
			parts.append(cause)
		parts.append(_t("heat %d") % int(round(float(f.get("heat", 0.0)))))
		out.append({"id": int(f["id"]), "feud": int(f["id"]), "household": other,
			"short": _t("the %s and the %s") % [GameUiData.household_name(w, p), name], "person": rep, "heat": float(f.get("heat", 0.0)),
			"text": " · ".join(parts), "extra": {"feud": int(f["id"]), "other": rep},
			"tip": _t("End the feud between the %s and the %s families") % [GameUiData.household_name(w, p), name]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if absf(float(a["heat"]) - float(b["heat"])) > 0.001:
			return float(a["heat"]) > float(b["heat"])
		return int(a["feud"]) < int(b["feud"]))
	return out


# --- command ----------------------------------------------------------------------------

## Finished workplaces of `p`'s town other than their own (0.3.1 playtest
## order): their wish first, then those with open jobs (most open first,
## A-Z within the same number), then the full ones A-Z:
## {structure, used, slots, text, wish}.
static func workplace_options(w: World, p: Person) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if p == null:
		return out
	var wish := wished_workplace(w, p)
	for sid in SimTowns.index(w, p.town_id)["workplaces"]:
		if int(sid) == p.workplace_id:
			continue
		var s: Structure = w.structures[sid]
		var slots := SimCatalog.job_slots(SimCatalog.building(s.type))
		var used := SimTowns.workers_of(w, sid)
		var name := GameUiData.building_name(s.type)
		var text := _t("%s · %d of %d jobs free") % [name, slots - used, slots] if used < slots 			else _t("%s · full (%d/%d), someone is let go") % [name, used, slots]
		if int(sid) == wish:
			text = "%s · %s" % [_t("Their wish"), text]
		out.append({"id": int(sid), "structure": int(sid), "type": s.type, "short": _t("%s to the %s") % [p.first_name, name.to_lower()], "used": used, "slots": slots, "text": text,
			"name": name, "wish": int(sid) == wish,
			"extra": {"workplace": int(sid)}, "tip": _t("Order %s to work at the %s") % [p.first_name, name.to_lower()]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a["wish"]) != bool(b["wish"]):
			return bool(a["wish"])
		var fa := int(a["slots"]) - int(a["used"])
		var fb := int(b["slots"]) - int(b["used"])
		if (fa > 0) != (fb > 0):
			return fa > 0
		if fa > 0 and fa != fb:
			return fa > fb
		if str(a["name"]) != str(b["name"]):
			return str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0
		return int(a["structure"]) < int(b["structure"]))
	return out


## The workplace `p` wishes for (0 = none): their open work prayer's, else
## the shop or trade their life goal names.
static func wished_workplace(w: World, p: Person) -> int:
	var town: Town = w.towns.get(p.town_id)
	if town != null:
		for pe in SimFaith.open_petitions(town):
			if str(pe.get("kind", "")) == "work" and int(pe.get("person", 0)) == p.id:
				var want := int((pe.get("data", {}) as Dictionary).get("workplace", 0))
				if want != 0 and want != p.workplace_id:
					return want
	var goal := str(p.life_goal.get("id", ""))
	if goal == "trade" or goal == "open_shop":
		var t := int(p.life_goal.get("target", 0))
		var s: Structure = w.structures.get(t)
		if s != null and s.state == Structure.State.DONE and t != p.workplace_id:
			return t
	return 0


# --- one power on one person --------------------------------------------------------------

## The second-target choices of a power on `p` (before validation); empty
## for powers without a listed second target.
static func second_options(w: World, d: Dictionary, p: Person) -> Array[Dictionary]:
	match str(d.get("id", "")):
		"nudge":
			return nudge_partners(w, p)
		"mediate":
			return feud_options(w, p)
		"command":
			return workplace_options(w, p)
	var none: Array[Dictionary] = []
	return none


## True when the power's second target is chosen from a list.
static func lists_second(d: Dictionary) -> bool:
	return str(d.get("id", "")) in ["nudge", "mediate", "command"]


## Why a list power has nothing to offer for `p` before any option exists.
static func block_reason(w: World, d: Dictionary, p: Person) -> String:
	var town: Town = w.towns.get(p.town_id)
	var tname := town.name if town != null else _t("this town")
	match str(d.get("id", "")):
		"nudge":
			var why := court_block(w, p)
			return why if why != "" else _t("Nobody in %s is free to court") % tname
		"mediate":
			return _t("No feud")
		"command":
			if not SimTowns.can_work(p):
				return _t(str(SimCommands.REASONS.get("too_young", "Children and babies can't work"))) if not p.leaving \
					else _t("Leaving the valley")
			return _t("No workplace in %s yet") % tname
	return ""


## Which reason explains a power best when no option works (faith first).
const REASON_ORDER: Array[String] = ["not_enough_faith", "low_trust", "PERM_POWERS"]


## A power on person `pid` for the god `player`:
## {applies, ok, code, reason, cost, cost_text, options, valid, second, target}.
## `options` (list powers) are validated commands: each gets ok, code,
## reason, cost, cost_text and the full `cmd`. `second` is "list", "tile" or "".
static func check(w: World, player: int, town_id: int, d: Dictionary, pid: int) -> Dictionary:
	var out := {"applies": applies(d), "ok": false, "code": "", "reason": "", "cost": -1, "cost_text": "",
		"options": [], "valid": 0, "second": "", "target": {}}
	if not bool(out["applies"]) or w == null:
		return out
	var p := person(w, pid)
	if p == null:
		out["code"] = "no_person"
		out["reason"] = _t("Not among the living")
		return out
	var type := PowersPanel.command_for(d)
	if type == "":
		out["code"] = "no_command"
		out["reason"] = _t("Miracles arrive with the faith update")
		return out
	var target := first_target(d, p)
	out["target"] = target
	if str(target["kind"]) == "household" and p.household_id == 0:
		out["code"] = "no_household"
		out["reason"] = _t("They have no household")
		return out
	var base := build_command(w, town_id, type, d, target)
	if lists_second(d):
		out["second"] = "list"
		var opts := second_options(w, d, p)
		if opts.is_empty():
			out["code"] = "no_choice"
			out["reason"] = block_reason(w, d, p)
			return out
		var first_fail: Dictionary = {}
		for o in opts:
			var cmd := base.duplicate()
			cmd.merge(o["extra"], true)
			var r := PowersPanel.check_command(w, player, cmd)
			o["cmd"] = cmd
			o["ok"] = r["ok"]
			o["code"] = r["code"]
			o["reason"] = r["reason"]
			o["cost"] = r["cost"]
			o["cost_text"] = r["cost_text"]
			if bool(r["ok"]):
				out["valid"] = int(out["valid"]) + 1
				if int(out["cost"]) < 0 or int(r["cost"]) < int(out["cost"]):
					out["cost"] = r["cost"]
					out["cost_text"] = r["cost_text"]
			elif first_fail.is_empty() or (REASON_ORDER.has(str(r["code"])) and not REASON_ORDER.has(str(first_fail["code"]))):
				first_fail = r
		out["options"] = opts
		if int(out["valid"]) > 0:
			out["ok"] = true
			return out
		out["code"] = first_fail["code"]
		out["reason"] = first_fail["reason"]
		if int(out["cost"]) < 0:
			out["cost"] = first_fail["cost"]
			out["cost_text"] = first_fail["cost_text"]
		return out
	if str(d.get("second", "")) == "tile":
		# Lift a person: the place is picked on the map; check what we can now.
		out["second"] = "tile"
		var probe := base.duplicate()
		var r := PowersPanel.check_command(w, player, probe)
		out["cost"] = r["cost"]
		out["cost_text"] = r["cost_text"]
		if bool(r["ok"]) or str(r["code"]) in ["bad_target", "out_of_bounds"]:
			out["ok"] = true
			out["code"] = ""
			return out
		out["code"] = r["code"]
		out["reason"] = r["reason"]
		return out
	var res := PowersPanel.check_command(w, player, base)
	out["ok"] = res["ok"]
	out["code"] = res["code"]
	out["reason"] = res["reason"]
	out["cost"] = res["cost"]
	out["cost_text"] = res["cost_text"]
	return out


# --- answering a prayer (ui.md §10 "Prayers tab") ----------------------------------------

## Palette id of the power behind each petition `power` command type.
const PRAYER_POWER := {"power_heal": "heal", "power_provide": "provide", "power_bless_field": "bless",
	"power_inspire": "inspire", "power_nudge_hearts": "nudge", "power_mediate": "mediate", "power_command": "command"}
const DEED_TEXT := {"home": "Answered by building: a home with free beds", "bigger_home": "Answered by building: a bigger home",
	"water": "Answered by building: a well near their home"}


## A full family is helped by more beds: their home's next level (Upgrade),
## joining it with a neighbour of the same level, or another home.
static func _bigger_home_hint(w: World, town_id: int, pe: Dictionary) -> String:
	var hh: Household = w.households.get(int(pe.get("household", 0)))
	var home: Structure = w.structures.get(hh.home_id) if hh != null else null
	var town: Town = w.towns.get(town_id)
	if home != null and town != null and SimHomes.upgrade_fail(w, town, home).is_empty():
		return _t("Answered by more beds: their home can be upgraded now (select it, Upgrade)")
	return _t("Answered by more beds: upgrade or join their home once it can, or build a bigger one")


## Who a prayer's miracle acts on: the sick or sad person it names, else the petitioner.
static func prayer_person(pe: Dictionary) -> int:
	var d: Dictionary = pe.get("data", {})
	if str(pe.get("kind", "")) in ["heal", "inspire"] and int(d.get("target", 0)) != 0:
		return int(d["target"])
	return int(pe.get("person", 0))


## The option of a list power the prayer itself suggests (partner, feud, workplace).
static func _suggested(pe: Dictionary, o: Dictionary) -> bool:
	var d: Dictionary = pe.get("data", {})
	var extra: Dictionary = o.get("extra", {})
	match str(pe.get("kind", "")):
		"partner":
			return int(extra.get("other", -1)) == int(d.get("other", -2))
		"feud":
			return int(extra.get("feud", -1)) == int(d.get("feud", -2))
		"work":
			return int(extra.get("workplace", -1)) == int(d.get("workplace", -2))
	return false


## The miracle that answers prayer `pe`, with its targets filled in and every
## choice validated as the full command (carrying `petition`):
## {ok, deed, reason, power, person, options: [{cmd, ok, reason, cost, cost_text, text, short, suggested}]}.
## The suggested choice comes first. Pure: the host validates again.
static func petition_plan(w: World, player: int, town_id: int, pe: Dictionary) -> Dictionary:
	var out := {"ok": false, "deed": false, "reason": "", "power": "", "person": prayer_person(pe), "options": []}
	if w == null or pe.is_empty():
		out["reason"] = _t("That prayer is gone")
		return out
	var kind := str(pe.get("kind", ""))
	var type := SimPetitions.power_for(kind)
	if type == "":
		out["deed"] = true
		out["reason"] = _t(str(DEED_TEXT.get(kind, "Answered by building")))
		if kind == "bigger_home":
			out["reason"] = _bigger_home_hint(w, town_id, pe)
		return out
	var id := str(PRAYER_POWER.get(type, ""))
	var d := PowersPanel.def(id)
	out["power"] = id
	if d.is_empty() or PowersPanel.command_for(d) == "":
		out["reason"] = _t("Miracles arrive with the faith update")
		return out
	var opts: Array[Dictionary] = []
	if id == "bless":
		var sid := int((pe.get("data", {}) as Dictionary).get("target", 0))
		var cmd := {"type": PowersPanel.command_for(d), "power": "bless", "structure": sid, "town": town_id,
			"target_kind": "structure", "target": sid, "petition": int(pe.get("id", 0))}
		var s: Structure = w.structures.get(sid)
		if s != null:
			cmd["town"] = s.town_id
		var r := PowersPanel.check_command(w, player, cmd)
		opts.append({"cmd": cmd, "ok": r["ok"], "reason": r["reason"], "cost": r["cost"], "cost_text": r["cost_text"],
			"short": _t("their field"), "text": "%s · %s" % [_t("Bless their field"), r["cost_text"]], "suggested": true,
			"type": s.type if s != null else ""})
	else:
		var pid := int(out["person"])
		var tc := check(w, player, town_id, d, pid)
		var p := person(w, pid)
		if lists_second(d):
			for o in tc.get("options", []):
				var od: Dictionary = o
				if not od.has("cmd"):
					continue
				var cmd: Dictionary = (od["cmd"] as Dictionary).duplicate()
				cmd["petition"] = int(pe.get("id", 0))
				var row := od.duplicate()
				row["cmd"] = cmd
				row["suggested"] = _suggested(pe, od)
				if bool(row["suggested"]) and not bool(od.get("wish", false)):
					row["text"] = "%s · %s" % [_t("Their wish"), str(od.get("text", ""))]
				row["order"] = opts.size()
				opts.append(row)
			# Stable: the wish, then usable ones, each in the list's own order.
			opts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				if bool(a["suggested"]) != bool(b["suggested"]):
					return bool(a["suggested"])
				if bool(a["ok"]) != bool(b["ok"]):
					return bool(a["ok"])
				return int(a["order"]) < int(b["order"]))
		elif p != null and not (tc["target"] as Dictionary).is_empty():
			var cmd := build_command(w, town_id, PowersPanel.command_for(d), d, tc["target"])
			cmd["petition"] = int(pe.get("id", 0))
			var whom := p.first_name if str(d["target"]) != "household" else _t("the %s household") % GameUiData.household_name(w, p)
			opts.append({"cmd": cmd, "ok": tc["ok"], "reason": tc["reason"], "cost": tc["cost"], "cost_text": tc["cost_text"],
				"short": whom, "person": p.id, "suggested": true,
				"text": "%s %s · %s" % [_t(str(d["name"])), whom, str(tc["cost_text"])]})
		if opts.is_empty():
			out["reason"] = str(tc.get("reason", "")) if str(tc.get("reason", "")) != "" else _t("Nobody to answer it with right now")
			out["options"] = opts
			return out
	out["options"] = opts
	for o in opts:
		if bool(o["ok"]):
			out["ok"] = true
			break
	if not bool(out["ok"]):
		out["reason"] = str(opts[0].get("reason", ""))
	return out
