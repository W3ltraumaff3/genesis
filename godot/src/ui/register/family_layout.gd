class_name FamilyTreeLayout
extends RefCounted
## Layout of one family's tree: generations as rows, partners side by side,
## children centred below their parents (a tidy tree), deceased kept with
## their years, partners who married in marked with their own family so the
## view can link to it. Relatives living in another town keep their place
## in the tree; the card names their town (town_caption, ui.md §11c).
##
## compute() returns:
##   nodes:   { pid: { "x": float (slot units), "gen": int, "external": bool,
##                     "from": String (family of a married-in partner),
##                     "dead": bool, "town": int (where they live) } }
##   couples: [[a, b], ...]           partners next to each other
##   links:   [{ "parents": [a(, b)], "child": c }, ...]
##   width:   slots used, "gens": number of generation rows

const MAX_DEPTH := 12


static func family_names(w: World) -> Array[String]:
	var counts: Dictionary = {}
	for pid in w.people:
		var p: Person = w.people[pid]
		counts[p.family_name] = int(counts.get(p.family_name, 0)) + 1
	var names: Array[String] = []
	for n in counts:
		names.append(str(n))
	names.sort_custom(func(a: String, b: String) -> bool:
		return int(counts[a]) > int(counts[b]) if int(counts[a]) != int(counts[b]) else a < b)
	return names


static func compute(w: World, family: String) -> Dictionary:
	var blood: Dictionary = {}
	for pid in World.sorted_ids(w.people):
		var p: Person = w.people[pid]
		if p.family_name == family:
			blood[pid] = true
	var nodes: Dictionary = {}
	var couples: Array = []
	var links: Array = []
	if blood.is_empty():
		return {"nodes": nodes, "couples": couples, "links": links, "width": 0, "gens": 0}
	# Generations from parent links inside the family.
	var gen: Dictionary = {}
	for pid in blood:
		_gen_of(w, int(pid), blood, gen, 0)
	# Married-in partners share their partner's generation (and may lift it).
	var partner_of: Dictionary = {}
	for pid in blood:
		var p: Person = w.people[pid]
		if p.partner_id != 0 and w.people.has(p.partner_id):
			partner_of[pid] = p.partner_id
	# Children of a blood member (from either parent).
	var kids: Dictionary = {}
	for pid in World.sorted_ids(blood):
		var p: Person = w.people[pid]
		for par in p.parent_ids:
			if blood.has(par):
				var list: Array = kids.get(par, [])
				if not (pid in list):
					list.append(pid)
				kids[par] = list
	# Roots: blood members without parents in the family, oldest first;
	# someone who married a blood member is laid out with them instead.
	var roots: Array = []
	for pid in World.sorted_ids(blood):
		var p: Person = w.people[pid]
		var has_parent := false
		for par in p.parent_ids:
			if blood.has(par):
				has_parent = true
		if not has_parent:
			roots.append(pid)
	roots.sort_custom(func(a: int, b: int) -> bool:
		var pa: Person = w.people[a]
		var pb: Person = w.people[b]
		return pa.birth_tick < pb.birth_tick if pa.birth_tick != pb.birth_tick else a < b)
	var placed: Dictionary = {}
	var cursor := [0.0]
	for r in roots:
		if placed.has(r):
			continue
		_place(w, int(r), blood, kids, partner_of, gen, placed, nodes, couples, links, cursor, 0)
		cursor[0] = float(cursor[0]) + 0.5
	var gens := 0
	for pid in nodes:
		gens = maxi(gens, int(nodes[pid]["gen"]) + 1)
	return {"nodes": nodes, "couples": couples, "links": links, "width": float(cursor[0]), "gens": gens}


static func _gen_of(w: World, pid: int, blood: Dictionary, memo: Dictionary, depth: int) -> int:
	if memo.has(pid):
		return int(memo[pid])
	if depth > MAX_DEPTH:
		return 0
	var p: Person = w.people[pid]
	var g := 0
	for par in p.parent_ids:
		if blood.has(par):
			g = maxi(g, _gen_of(w, par, blood, memo, depth + 1) + 1)
	memo[pid] = g
	return g


## Places a person (and partner) with their descendants; returns the centre x.
static func _place(w: World, pid: int, blood: Dictionary, kids: Dictionary, partner_of: Dictionary, gen: Dictionary,
		placed: Dictionary, nodes: Dictionary, couples: Array, links: Array, cursor: Array, depth: int) -> float:
	placed[pid] = true
	var p: Person = w.people[pid]
	var partner := int(partner_of.get(pid, 0))
	if partner != 0 and placed.has(partner):
		partner = 0
	var g := int(gen.get(pid, 0))
	# Children of this person or the couple.
	var children: Array = []
	for c in kids.get(pid, []):
		if not placed.has(c):
			children.append(c)
	if partner != 0 and blood.has(partner):
		for c in kids.get(partner, []):
			if not placed.has(c) and not (c in children):
				children.append(c)
	children.sort_custom(func(a: int, b: int) -> bool:
		var ca: Person = w.people[a]
		var cb: Person = w.people[b]
		return ca.birth_tick < cb.birth_tick if ca.birth_tick != cb.birth_tick else a < b)
	var self_w := 2.0 if partner != 0 else 1.0
	var start := float(cursor[0])
	var centres: Array[float] = []
	if depth < MAX_DEPTH:
		for c in children:
			if placed.has(c):
				continue
			centres.append(_place(w, int(c), blood, kids, partner_of, gen, placed, nodes, couples, links, cursor, depth + 1))
			links.append({"parents": [pid, partner] if partner != 0 else [pid], "child": c})
	var centre := start + (self_w - 1.0) * 0.5
	if not centres.is_empty():
		centre = (centres[0] + centres[centres.size() - 1]) * 0.5
		# Never overlap what is already to the left of the children.
		centre = maxf(centre, start + (self_w - 1.0) * 0.5)
	var x0 := centre - (self_w - 1.0) * 0.5
	nodes[pid] = _node(w, p, x0, g, false, "")
	if partner != 0:
		placed[partner] = true
		var q: Person = w.people[partner]
		var ext := not blood.has(partner)
		nodes[partner] = _node(w, q, x0 + 1.0, g, ext, q.family_name if ext else "")
		couples.append([pid, partner])
	cursor[0] = maxf(float(cursor[0]), x0 + self_w)
	return centre


static func _node(w: World, p: Person, x: float, g: int, external: bool, from: String) -> Dictionary:
	return {"x": x, "gen": g, "external": external, "from": from, "dead": not p.alive, "town": p.town_id}


## "in Oakford" for a living person whose town is not `town_id` ("" otherwise,
## and for the dead, who are remembered as before).
static func town_caption(w: World, p: Person, town_id: int) -> String:
	if p == null or not p.alive or p.town_id == town_id or p.town_id == 0:
		return ""
	var t: Town = w.towns.get(p.town_id)
	return TranslationServer.translate("in %s") % t.name if t != null else ""


## Age or life span for the tree cards: "Age 28", "Y2 – Y64", "Died Y3, aged 71".
static func years_text(w: World, p: Person) -> String:
	var age := GameUiData.age_years(w, p)
	if p.alive:
		return TranslationServer.translate("Age %d") % age
	var dt: Variant = GameUiData.field(p, "death_tick")
	var died := GameUiData.year_of(int(dt)) if dt != null and int(dt) >= 0 else GameUiData.year_of(w.tick)
	if p.birth_tick >= 0:
		return "Y%d – Y%d" % [GameUiData.year_of(p.birth_tick), died]
	return TranslationServer.translate("Died Y%d, aged %d") % [died, age]
