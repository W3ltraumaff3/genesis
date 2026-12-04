class_name EventFeed
extends RefCounted
## Turns what happens in the world into event cards.
##
## Sources, in order:
##   1. SIM-LIFE's event log when present (`World.events` / `World.event_log`:
##      dictionaries with kind/type, tick, text, people, town ...).
##   2. Settler offers waiting for an answer (`World.settler_offers`,
##      `Town.settler_offers` or `World.pending_settlers`).
##   3. Otherwise a cheap diff of the contract fields: births, deaths,
##      weddings, new households, tier-ups and households about to leave.
## Each card event: { key, kind, tick, town, title, text, people: [ids],
##   art, glyph, actionable, offer (settlers), actions: [{label, id, style}] }.

const ART := {
	"birth": "birth", "wedding": "wedding", "death": "funeral", "funeral": "funeral", "feud": "feud",
	"festival": "festival", "tierup": "tierup", "arrival": "arrival", "settlers": "arrival", "harvest": "harvest",
	"petition": "petition", "leaving": "petition", "emigration": "petition", "household": "arrival",
	"wedding_delayed": "wedding", "coming_of_age": "festival", "left_home": "arrival", "settlers_arrived": "arrival",
	"settlers_declined": "arrival", "settlers_moved_on": "arrival", "emigration_warning": "petition",
	"emigration_cancelled": "harvest", "left_town": "petition", "feud_started": "feud", "feud_ended": "festival",
	"insult": "feud", "crime": "feud", "cemetery": "funeral",
	"player_arrived": "arrival", "player_joined_town": "arrival",
	"petition_answered": "prayer_answered", "petition_expired": "petition", "goal_fulfilled": "life_goal",
	"goal_given_up": "life_goal", "moved_town": "arrival",
	# Progression (plans/PROGRESSION_PLAN.md): painted cards come from the GPU
	# queue (C1); `_art_for` falls back to an existing card until then.
	"landmark_done": "landmark_done", "landmark_bonus": "landmark_choice", "research_done": "research_done",
	"upkeep_unpaid": "petition", "homes_joined": "arrival",
	# Stages 7-10 (stream modern).
	"fire": "feud", "valley_complete": "landmark_done", "tenants_arrived": "arrival", "great_work_gift": "arrival",
	# Co-op (ui.md §11c): own card art when the GPU queue (C1) delivered it, else a related card.
	"cross_town_wedding": "cross_town_wedding", "towns_merged": "festival", "trade_offered": "trade_caravan",
	"trade_accepted": "trade_caravan", "contract_proposed": "trade_caravan", "contract_started": "trade_caravan",
	"contract_missed": "petition", "contract_ended": "trade_caravan", "merge_proposed": "festival", "contribution": "trade_caravan",
	"service_cut": "petition", "trade_declined": "trade_caravan", "trade_expired": "trade_caravan", "merge_declined": "festival",
}
## Card art still being painted: the card shows this one until the file exists.
const ART_FALLBACK := {"prayer_answered": "petition", "life_goal": "festival", "landmark_done": "tierup",
	"landmark_choice": "festival", "research_done": "harvest", "cross_town_wedding": "wedding", "trade_caravan": "arrival"}
const GLYPH := {
	"birth": "baby", "wedding": "ring2", "death": "grave", "funeral": "grave", "feud": "swords", "festival": "sun",
	"tierup": "crown", "arrival": "wagon", "settlers": "wagon", "harvest": "wheat", "petition": "pray",
	"leaving": "exit", "emigration": "exit", "household": "house",
	"wedding_delayed": "homeless", "coming_of_age": "person", "left_home": "house", "settlers_arrived": "wagon",
	"settlers_declined": "wagon", "settlers_moved_on": "wagon", "emigration_warning": "exit", "emigration_cancelled": "smile",
	"left_town": "exit", "feud_started": "swords", "feud_ended": "heart", "insult": "frown", "crime": "crate", "cemetery": "grave",
	"player_arrived": "wagon", "player_joined_town": "people",
	"cross_town_wedding": "ring2", "towns_merged": "people", "trade_offered": "coins", "trade_accepted": "wagon",
	"contract_proposed": "scroll", "contract_started": "scroll", "contract_missed": "exclaim", "contract_ended": "scroll",
	"merge_proposed": "people", "contribution": "wagon", "service_cut": "exclaim", "trade_declined": "coins",
	"trade_expired": "hourglass", "merge_declined": "people",
	"petition_answered": "pray", "petition_expired": "pray", "goal_fulfilled": "sparkle", "goal_given_up": "frown",
	"moved_town": "wagon",
	"landmark_done": "star", "landmark_bonus": "star", "research_done": "book", "upkeep_unpaid": "coins",
	"homes_joined": "house",
	"fire": "flame", "valley_complete": "crown", "tenants_arrived": "people", "great_work_gift": "wagon",
}
## Multiplayer news every player sees as a card, whichever town they look at.
const NEWS: Array[String] = ["player_arrived", "player_joined_town", "cross_town_wedding", "towns_merged", "trade_offered",
	"contract_proposed", "merge_proposed", "contribution"]
## Co-op kinds that offer "Open trade" on their card.
const TRADE_KINDS: Array[String] = ["trade_offered", "contract_proposed", "merge_proposed"]
## SIM-LIFE kinds that go straight to the chronicle (no card).
const QUIET: Array[String] = ["insult", "coming_of_age", "left_home", "settlers_declined", "settlers_moved_on",
	"emigration_cancelled", "cemetery", "settlers_waiting", "landmark_phase", "upgrade_started", "upgraded", "upkeep_paid",
	"landmark_bonus", "goal_set", "goal_given_up", "petition_expired",
	# The bonus choice opens by itself when a landmark is finished (GameUi),
	# so a "Choose a bonus" card only lingered (0.3.0 playtest).
	"landmark_done"]
## A line under the event text: what it means for the player.
const FLAVOR := {
	"birth": "A new villager! Children need room at home, and a school later on.",
	"death": "The family mourns. Grief weighs on relatives and friends for a while.",
	"wedding": "The whole village celebrates. A new household may need a home.",
	"wedding_delayed": "Build a home with free beds so they can marry.",
	"settlers_arrived": "Without a free home they camp in tents for up to two days.",
	"emigration_warning": "Fix what troubles them within a day, or they pack up and go.",
	"left_town": "Their home is free again.",
	"feud_started": "Feuding families sour each other's mood. A festival cools tempers.",
	"feud_ended": "Peace returns to the lane.",
	"crime": "Hunger drives people to theft. Fill the stores and it stops.",
	"festival": "Music, food and dancing: spirits rise and old grudges cool.",
	"player_arrived": "A new god joins the valley with a town of their own.",
	"player_joined_town": "Every town site is taken, so they help build an existing town.",
	"cross_town_wedding": "Both towns celebrate: a little joy for everyone and faith for their gods.",
	"towns_merged": "One register, one treasury, one store. Both gods keep their followers.",
	"trade_offered": "Open the Trade window (K) to accept or decline.",
	"contract_proposed": "Open the Trade window (K) to agree or decline.",
	"merge_proposed": "Their land touches. Open the Trade window (K) to answer.",
	"contract_missed": "Check the stores and the treasury of both towns.",
	"service_cut": "Fill the treasury, or build the service yourself.",
	"petition_answered": "An answered prayer deepens their faith in you.",
	"goal_fulfilled": "A dream come true lifts their mood for days.",
	"landmark_done": "Choose its lasting bonus: economy, people or faith.",
	"research_done": "Open Research (T) and choose what to learn next.",
	"upkeep_unpaid": "Paid services stay closed until the treasury can pay. Sell surplus or raise taxes.",
	"homes_joined": "Everyone still lives there, with a little more room.",
	"fire": "Fire and police stations keep districts safe. Nothing is lost for good.",
	"valley_complete": "The valley's Great Work stands. Its story is written; play on as long as you like.",
	"tenants_arrived": "Tenants fill dense homes, pay rent and work in industry. Keep services, goods and jobs near them.",
	"great_work_gift": "Every town that gives a part shares in the finale.",
}
const KIND_ALIASES := {
	"born": "birth", "marriage": "wedding", "married": "wedding", "died": "death", "tier": "tierup", "tier_up": "tierup",
	"settler": "settlers", "settler_offer": "settlers", "immigration": "arrival", "arrived": "arrival",
	"emigrate": "leaving", "left": "leaving", "prayer": "petition",
}

var ui: GameUi
var _events_seen := 0            ## highest event id seen
var _source := ""
var _alive: Dictionary = {}       ## person id -> alive
var _partners: Dictionary = {}    ## "a-b" -> true
var _tiers: Dictionary = {}       ## town id -> tier
var _households: Dictionary = {}
var _leaving: Dictionary = {}
var _offers_seen: Dictionary = {}
var _people_rev := -1
var _start_tick := 0


func reset(w: World) -> void:
	_events_seen = 0
	_source = ""
	_alive.clear()
	_partners.clear()
	_tiers.clear()
	_households.clear()
	_leaving.clear()
	_offers_seen.clear()
	_people_rev = -1
	if w == null:
		return
	_start_tick = w.tick
	_events_seen = _last_id(_event_log(w))
	_snapshot(w)
	for o in offers(w):
		_offers_seen[str(o.get("id", ""))] = false


func _snapshot(w: World) -> void:
	for pid in w.people:
		var p: Person = w.people[pid]
		_alive[pid] = p.alive
		if p.partner_id != 0:
			_partners[_pair(pid, p.partner_id)] = true
	for tid in w.towns:
		_tiers[tid] = (w.towns[tid] as Town).tier
	for hid in w.households:
		_households[hid] = true
		_leaving[hid] = GameUiData.household_leaving(w.households[hid])
	_people_rev = w.people_rev


static func _pair(a: int, b: int) -> String:
	return "%d-%d" % [mini(a, b), maxi(a, b)]


## SIM-LIFE's event log (empty Array when the field does not exist).
static func _event_log(w: World) -> Array:
	for name in ["events", "event_log"]:
		var v: Variant = GameUiData.field(w, name)
		if v is Array:
			return v
	return []


static func _last_id(log: Array) -> int:
	var top := 0
	for e in log:
		if e is Dictionary:
			top = maxi(top, int((e as Dictionary).get("id", 0)))
	return top


static func has_event_log(w: World) -> bool:
	return GameUiData.field(w, "events") is Array or GameUiData.field(w, "event_log") is Array


## Pending settler offers: [{ id, town, people: [...], backstory }].
static func offers(w: World) -> Array:
	var out: Array = []
	for name in ["settler_offers", "pending_settlers", "offers"]:
		var v: Variant = GameUiData.field(w, name)
		if v is Array:
			out.append_array(v)
		elif v is Dictionary:
			for k in World.sorted_ids(v):
				var o: Variant = v[k]
				var list: Array = o if o is Array else [o]
				for g in list:
					if g is Dictionary:
						var d: Dictionary = (g as Dictionary).duplicate()
						if not d.has("id"):
							d["id"] = k
						if not d.has("town") and o is Array:
							d["town"] = int(k)
						out.append(d)
	for tid in World.sorted_ids(w.towns):
		var tv: Variant = GameUiData.field(w.towns[tid], "settler_offers")
		if tv is Array:
			for o in tv:
				if o is Dictionary:
					var d: Dictionary = (o as Dictionary).duplicate()
					if not d.has("town"):
						d["town"] = tid
					out.append(d)
	return out


## Checks for news since the last call and hands cards to the UI.
func poll(w: World) -> void:
	if w == null or ui == null:
		return
	var out: Array[Dictionary] = []
	var log := _event_log(w)
	var have_log := has_event_log(w)
	if have_log:
		for e in log:
			if not (e is Dictionary) or int((e as Dictionary).get("id", 0)) <= _events_seen:
				continue
			var card := from_event(w, e)
			if not card.is_empty():
				out.append(card)
		_events_seen = maxi(_events_seen, _last_id(log))
	# Settler offers.
	for o in offers(w):
		var oid := str(o.get("id", ""))
		if not _offers_seen.has(oid) or not bool(_offers_seen[oid]):
			_offers_seen[oid] = true
			out.append(offer_card(w, o))
	# Diff of contract fields (only what the log does not cover).
	if w.people_rev != _people_rev or not have_log:
		out.append_array(_diff(w, have_log))
	for c in out:
		ui.cards.push(c)


func _diff(w: World, have_log: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		var old := int(_tiers.get(tid, t.tier))
		if t.tier > old:
			out.append(make("tierup", w.tick, tid, tr_("%s is now a %s!") % [t.name, GameUiData.tier_name(t.tier).to_lower()],
				tr_("New buildings are unlocked and more settlers will come. The territory grows."), []))
		_tiers[tid] = t.tier
	if w.people_rev == _people_rev:
		return out
	_people_rev = w.people_rev
	var new_hh: Dictionary = {}
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if not _households.has(hid):
			_households[hid] = true
			new_hh[hid] = true
		var leaving := GameUiData.household_leaving(hh)
		if leaving and not bool(_leaving.get(hid, false)) and not have_log:
			var reasons := GameUiData.household_mood_reasons(w, hh)
			out.append(make("leaving", w.tick, hh.town_id, tr_("The %s family wants to leave") % hh.name,
				tr_("Unless things improve within a day, they pack up and go. Why: %s.") % ", ".join(reasons).to_lower(),
				Array(hh.member_ids)))
		_leaving[hid] = leaving
	for pid in World.sorted_ids(w.people):
		var p: Person = w.people[pid]
		if not _alive.has(pid):
			_alive[pid] = p.alive
			if have_log:
				continue
			if not p.parent_ids.is_empty() and w.tick - p.birth_tick < World.TICKS_PER_DAY:
				var par := ""
				for q in p.parent_ids:
					if w.people.has(q):
						par += ("" if par == "" else tr_(" and ")) + (w.people[q] as Person).first_name
				out.append(make("birth", w.tick, p.town_id, tr_("%s is born") % GameUiData.display_name(p),
					tr_("%s welcome a %s into the family.") % [par if par != "" else tr_("The family"), tr_("daughter") if p.sex == Person.Sex.FEMALE else tr_("son")], [pid]))
			continue
		if bool(_alive[pid]) and not p.alive:
			_alive[pid] = false
			if not have_log:
				out.append(make("death", w.tick, p.town_id, tr_("%s has died") % GameUiData.display_name(p),
					tr_("%s passed away at the age of %d. The family mourns.") % [p.first_name, GameUiData.age_years(w, p)], [pid]))
		if p.partner_id != 0 and p.alive:
			var key := _pair(pid, p.partner_id)
			if not _partners.has(key):
				_partners[key] = true
				var q: Person = w.people.get(p.partner_id)
				if q != null and not have_log:
					out.append(make("wedding", w.tick, p.town_id, tr_("%s and %s are married") % [p.first_name, q.first_name],
						tr_("The whole village celebrates. They will need a home of their own."), [pid, q.id]))
	# Settlers who moved in without an offer system: one card per new household.
	if not have_log and offers(w).is_empty():
		for hid in new_hh:
			var hh: Household = w.households[hid]
			var members := SimTowns.members(w, hh)
			if members.is_empty() or w.tick - _start_tick < 2:
				continue
			var newborn := members.size() == 1 and not members[0].parent_ids.is_empty() and w.tick - members[0].birth_tick < World.TICKS_PER_DAY
			if newborn:
				continue
			var ids: Array = []
			var names: Array[String] = []
			for m in members:
				ids.append(m.id)
				names.append("%s (%d)" % [m.first_name, GameUiData.age_years(w, m)])
			out.append(make("arrival", w.tick, hh.town_id, tr_("The %s family arrives") % hh.name,
				tr_("%s settle in the valley.") % ", ".join(names), ids))
	return out


## `want` when that card art exists, else `fallback`.
static func _art_for(want: String, fallback: String) -> String:
	return want if UiIcons.card_art(want) != null else fallback


static func tr_(s: String) -> String:
	return TranslationServer.translate(s)


static func make(kind: String, tick: int, town: int, title: String, text: String, people: Array) -> Dictionary:
	return {"key": "%s:%d:%s" % [kind, tick, str(people)], "kind": kind, "tick": tick, "town": town, "title": title,
		"text": text, "people": people, "art": art_for(kind), "glyph": str(GLYPH.get(kind, "info")),
		"actionable": false, "actions": []}


## A prayer reaction's title from its data, so every line of a batched card
## ("2 prayers were answered") names the villager and quotes them:
## 'Ada Webb thanks the god: "..."' / 'Ada Webb sighs: "..."'. "" otherwise.
static func _prayer_words(w: World, kind: String, e: Dictionary, people: Array) -> String:
	if not (kind in ["petition_answered", "petition_expired"]) or people.is_empty() or w == null:
		return ""
	var d: Dictionary = e.get("data", {}) if e.get("data") is Dictionary else {}
	var words := str(d.get("thanks" if kind == "petition_answered" else "sigh", "")).strip_edges()
	var p: Person = w.people.get(int(people[0]))
	if words == "" or p == null:
		return ""
	var fmt := tr_("%s thanks the god: \"%s\"") if kind == "petition_answered" else tr_("%s sighs: \"%s\"")
	return fmt % [SimEvents.full_name(p), words]


## The finale's card (ui.md §12): one key per completion, so the event and
## BookUi's watcher (which also sees a client's published history) make one.
static func valley_card(w: World, tick: int, town_id: int) -> Dictionary:
	var t: Town = w.towns.get(town_id) if w != null else null
	var card := make(EventCards.VALLEY_COMPLETE, tick, town_id, tr_("The valley is complete"),
		tr_("%s finished the Great Work. Read the Book of the Valley: the whole story of your families.")
		% (t.name if t != null else tr_("The valley")), [])
	card["key"] = "valley_complete:%d" % tick
	card["art"] = _art_for("great_work", "tierup")
	card["glyph"] = "crown"
	card["actionable"] = true
	card["news"] = true
	return card


## Card from a SIM-LIFE event dictionary.
static func from_event(w: World, e: Dictionary) -> Dictionary:
	var kind := str(e.get("kind", e.get("type", ""))).to_lower()
	kind = str(KIND_ALIASES.get(kind, kind))
	var people: Array = []
	for k in ["people", "persons", "ids"]:
		if e.get(k) is Array or e.get(k) is PackedInt32Array:
			for x in e[k]:
				people.append(int(x))
	for k in ["person", "person_id", "a", "b", "partner"]:
		if e.has(k) and int(e[k]) != 0 and not (int(e[k]) in people):
			people.append(int(e[k]))
	var title := str(e.get("title", ""))
	var text := str(e.get("text", e.get("message", "")))
	if title == "" and text != "":
		title = text
		text = tr_(str(FLAVOR.get(kind, "")))
	if title == "":
		title = _default_title(w, kind, people)
	var said := _prayer_words(w, kind, e, people)
	if said != "":
		title = said
	if title == "" and text == "":
		return {}
	var card := make(kind, int(e.get("tick", w.tick)), int(e.get("town", 0)), title, text, people)
	if e.has("id"):
		card["key"] = "ev:%s" % str(e["id"])
	var edata: Dictionary = e.get("data", {}) if e.get("data") is Dictionary else {}
	if kind == "tierup" and edata.has("era"):
		card["art"] = _art_for("stage_up_" + str(edata["era"]), "tierup")
	elif ART_FALLBACK.has(str(card["art"])):
		card["art"] = _art_for(str(card["art"]), str(ART_FALLBACK[card["art"]]))
	if kind == "landmark_done":
		card["actionable"] = true
		card["landmark"] = str(edata.get("landmark", ""))
	if kind == EventCards.VALLEY_COMPLETE:
		return valley_card(w, int(e.get("tick", w.tick)), int(e.get("town", 0)))
	card["quiet"] = kind in QUIET
	card["news"] = kind in NEWS
	var data: Dictionary = e.get("data", {}) if e.get("data") is Dictionary else {}
	if kind == "feud" or kind == "feud_started":
		card["actionable"] = true
		card["feud"] = data.get("feud", e.get("feud", e.get("id", 0)))
	if kind == "settlers" and e.has("offer"):
		return offer_card(w, e["offer"] if e["offer"] is Dictionary else {"id": e["offer"], "people": people, "town": int(e.get("town", 0))})
	return card


static func _default_title(w: World, kind: String, people: Array) -> String:
	var a: Person = w.people.get(int(people[0])) if not people.is_empty() else null
	var b: Person = w.people.get(int(people[1])) if people.size() > 1 else null
	match kind:
		"birth":
			return tr_("%s is born") % GameUiData.display_name(a) if a != null else tr_("A child is born")
		"wedding":
			return tr_("%s and %s are married") % [a.first_name, b.first_name] if a != null and b != null else tr_("A wedding")
		"death":
			return tr_("%s has died") % GameUiData.display_name(a) if a != null else tr_("A death in the valley")
		"feud":
			return tr_("A feud breaks out") if a == null or b == null else tr_("%s and %s are feuding") % [a.family_name, b.family_name]
		"tierup":
			return tr_("The settlement grows")
		"arrival":
			return tr_("Settlers arrive")
		"leaving":
			return tr_("A family wants to leave")
		"festival":
			return tr_("A festival")
	return ""


## Card for a settler group: names, ages, skills, backstory; accept/decline.
static func offer_card(w: World, o: Dictionary) -> Dictionary:
	var members: Array = []
	var ids: Array = []
	for m in o.get("people", o.get("members", [])):
		if m is Dictionary:
			members.append(m)
		elif w.people.has(int(m)):
			var p: Person = w.people[int(m)]
			ids.append(p.id)
			members.append({"first_name": p.first_name, "family_name": p.family_name, "age": GameUiData.age_years(w, p),
				"sex": p.sex, "skills": p.skills, "traits": p.traits, "id": p.id})
	var family := str(o.get("family_name", o.get("name", "")))
	if family == "" and not members.is_empty():
		family = str((members[0] as Dictionary).get("family_name", ""))
	var lines: Array[String] = []
	for m: Dictionary in members:
		var skill := skill_text(m.get("skills", m.get("profession", m.get("skill", ""))))
		var words := ""
		if m.get("traits") is Array and not (m["traits"] as Array).is_empty():
			words = ", ".join(PackedStringArray(m["traits"]))
		var age := int(floor(float(m.get("age", 0))))
		var extra: Array[String] = []
		if words != "":
			extra.append(words)
		if skill != "":
			extra.append(skill)
		lines.append("%s, %d%s" % [str(m.get("first_name", "?")), age, (" · " + " · ".join(extra)) if not extra.is_empty() else ""])
	var group := str(o.get("group", ""))
	var title := tr_("The %s family asks to join") % family if family != "" else tr_("Settlers ask to join")
	if members.size() == 1:
		title = tr_("%s asks to join") % ("%s %s" % [str((members[0] as Dictionary).get("first_name", "")), family]).strip_edges()
	var card := make("settlers", w.tick, int(o.get("town", 0)), title, "\n".join(lines), ids)
	card["key"] = "offer:%s" % str(o.get("id", ""))
	card["offer"] = o.get("id", 0)
	card["town"] = int(o.get("town", 0))
	card["seed"] = int(o.get("backstory_seed", absi(str(o.get("id", "")).hash())))
	card["expires"] = int(o.get("expires_tick", 0))
	card["actionable"] = true
	card["members"] = members
	card["backstory"] = str(o.get("backstory", o.get("story", "")))
	card["group"] = group
	return card


## "farming, building" from a skills dictionary (best two), a list or a word.
static func skill_text(v: Variant) -> String:
	if v is Dictionary:
		var pairs: Array = []
		for k in v:
			pairs.append([float(v[k]), str(k)])
		pairs.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		var out: Array[String] = []
		for pr: Array in pairs:
			if out.size() < 2 and float(pr[0]) >= 25.0:
				out.append(tr_(str(pr[1])))
		return ", ".join(out)
	if v is Array:
		return ", ".join(PackedStringArray(v))
	return str(v) if v != null else ""


## The card art of a kind, or its stand-in while the painted art is missing.
static func art_for(kind: String) -> String:
	var art := str(ART.get(kind, "harvest"))
	if ART_FALLBACK.has(art) and UiIcons.card_art(art) == null:
		return str(ART_FALLBACK[art])
	return art
