class_name NetDemoWorld
extends RefCounted
## Deterministic stand-in worlds for NET tests, the smoke tool and benchmarks.
## Not gameplay: it only fills every contract field with plausible values and
## changes them the way a running simulation would.

const ANIMS: Array[String] = ["idle", "walk", "carry", "work_axe", "build", "sit", "talk"]
const TYPES: Array[String] = ["cottage", "road", "field", "storehouse", "chapel", "well"]


static func make(size: int = 64, towns: int = 1, people_per_town: int = 20, structures_per_town: int = 15,
		seed: int = 1) -> World:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var w := World.new()
	w.seed = seed
	w.size = size
	w.tick = 600
	w.water_level = 1.5
	var n := size * size
	w.height.resize(n)
	w.ground.resize(n)
	w.fertility.resize(n)
	for i in n:
		w.height[i] = rng.randf_range(0.0, 12.0)
		w.ground[i] = rng.randi_range(0, 2)
		w.fertility[i] = rng.randi_range(0, 255)
	for i in size * 2:
		w.tree_tiles.append(Vector2(rng.randi_range(0, size - 1), rng.randi_range(0, size - 1)))
		w.tree_kinds.append(rng.randi_range(0, 3))
	for i in size / 4:
		w.rock_tiles.append(Vector2(rng.randi_range(0, size - 1), rng.randi_range(0, size - 1)))
	for t in towns:
		var town := Town.new()
		town.id = w.new_id()
		town.name = "Town %d" % (t + 1)
		town.founder_player = t + 1
		town.center = Vector2i(rng.randi_range(8, size - 8), rng.randi_range(8, size - 8))
		town.treasury = 100
		town.stock = {"food": 50, "wood": 30, "stone": 10}
		town.attractiveness = 40.0
		w.towns[town.id] = town
		w.town_sites.append({"id": t + 1, "tile": town.center, "radius": 12, "score": 0.8})
		var hh: Household = null
		for p in people_per_town:
			if p % 4 == 0:
				hh = Household.new()
				hh.id = w.new_id()
				hh.name = "Family %d" % hh.id
				hh.town_id = town.id
				hh.purse = 20
				hh.pantry = {"food": 5}
				w.households[hh.id] = hh
			var person := Person.new()
			person.id = w.new_id()
			person.first_name = "P%d" % person.id
			person.family_name = hh.name
			person.sex = p % 2
			person.town_id = town.id
			person.household_id = hh.id
			person.appearance_seed = rng.randi()
			person.profession = ["farmer", "builder", "woodcutter", ""][p % 4]
			person.pos = Vector2(town.center) + Vector2(rng.randf_range(-10, 10), rng.randf_range(-10, 10))
			person.prev_pos = person.pos
			person.facing = rng.randf_range(-PI, PI)
			person.anim = ANIMS[p % ANIMS.size()]
			person.activity = "Strolling"
			hh.member_ids.append(person.id)
			w.people[person.id] = person
		for s in structures_per_town:
			var st := Structure.new()
			st.id = w.new_id()
			st.type = TYPES[s % TYPES.size()]
			st.town_id = town.id
			st.owner_player = town.founder_player
			st.tile = town.center + Vector2i(rng.randi_range(-12, 12), rng.randi_range(-12, 12))
			st.state = Structure.State.DONE if s % 3 != 0 else Structure.State.BUILDING
			st.progress = 1.0 if st.state == Structure.State.DONE else rng.randf()
			st.stage = 3 if st.state == Structure.State.DONE else 1
			st.variant_seed = rng.randi()
			st.delivered = {"wood": 4}
			w.structures[st.id] = st
	w.structures_revision = 1
	w.terrain_revision = 1
	return w


## One tick of fake life: people walk and their needs drift, sites progress.
## With `churn` also births/deaths, a cut tree and a terrain change now and then.
static func step(w: World, rng: RandomNumberGenerator, churn: bool = true) -> void:
	w.tick += 1
	for id in w.people:
		var p: Person = w.people[id]
		p.prev_pos = p.pos
		if p.anim == "walk" or p.anim == "carry":
			p.pos += Vector2.from_angle(p.facing) * 0.08
			p.pos = p.pos.clamp(Vector2.ZERO, Vector2(w.size - 1, w.size - 1))
		if rng.randf() < 0.01:
			p.facing = rng.randf_range(-PI, PI)
			p.anim = ANIMS[rng.randi_range(0, ANIMS.size() - 1)]
		p.needs["hunger"] = clampf(float(p.needs["hunger"]) - 0.05, 0.0, 100.0)
		p.needs["energy"] = clampf(float(p.needs["energy"]) - 0.03, 0.0, 100.0)
		p.happiness = clampf(p.happiness + rng.randf_range(-0.1, 0.1), 0.0, 100.0)
	for id in w.structures:
		var s: Structure = w.structures[id]
		if s.state == Structure.State.BUILDING:
			s.progress = minf(1.0, s.progress + 0.002)
			if s.progress >= 1.0:
				s.state = Structure.State.DONE
				s.stage = 3
				w.structures_revision += 1
	if not churn:
		return
	if w.tick % 60 == 0 and not w.towns.is_empty():
		var town: Town = w.towns.values()[0]
		var p2 := Person.new()
		p2.id = w.new_id()
		p2.first_name = "Baby %d" % p2.id
		p2.town_id = town.id
		p2.stage = Person.Stage.BABY
		p2.pos = Vector2(town.center)
		w.people[p2.id] = p2
	if w.tick % 90 == 0 and w.people.size() > 5:
		var victim: int = w.people.keys()[0]
		w.people.erase(victim)
	if w.tick % 30 == 0 and w.tree_tiles.size() > 0:
		w.tree_tiles.remove_at(0)
		w.tree_kinds.remove_at(0)
	if w.tick % 120 == 0:
		var i := rng.randi_range(0, w.size * w.size - 1)
		w.ground[i] = World.Ground.ROAD_DIRT
		w.terrain_revision += 1
