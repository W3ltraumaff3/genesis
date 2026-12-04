class_name TutorialTargets
extends RefCounted
## Maps a highlight target id (tutorial.md §1.4.2) to the live HUD control.
## Reads the panels' own control maps (build bar tabs and items, top bar
## chips and speed buttons, powers buttons) by name, so the HUD needs no
## tutorial-specific code; a target that is missing or hidden gives null.

const IDS: Array[String] = ["build_tab", "build_item", "quick", "chip", "speed", "speed_find", "panel", "powers_tab",
	"power", "register_tab", "town_button", "help_button"]
## Quick bar buttons by their label (PowersPanel._build_quick); the bar's
## order changes (Trade sits before Miracles and hides on narrow screens).
const QUICK := {"register": "Register", "world_map": "World map", "miracles": "Miracles", "trade": "Trade"}


static func resolve(ui: GameUi, id: String) -> Control:
	var c := _resolve(ui, id)
	if c == null or not is_instance_valid(c) or not c.is_visible_in_tree():
		return null
	return c


## True when `id` names a known kind of target (data validation).
static func known(id: String) -> bool:
	var kind := id.get_slice(":", 0)
	return IDS.has(kind)


static func _resolve(ui: GameUi, id: String) -> Control:
	if ui == null or id == "":
		return null
	var kind := id.get_slice(":", 0)
	var arg := id.get_slice(":", 1) if id.contains(":") else ""
	match kind:
		"build_tab":
			return _from_map(ui.build_bar, "_tabs", arg)
		"build_item":
			var items: Variant = ui.build_bar.get("_item_btns")
			if items is Dictionary and (items as Dictionary).has(arg):
				return ((items as Dictionary)[arg] as Dictionary).get("button") as Control
			return null
		"quick":
			var q := ui.powers.quick
			if q == null or not QUICK.has(arg):
				return null
			var want := TranslationServer.translate(str(QUICK[arg]))
			for c in q.get_children():
				if c is Button and str((c as Button).get_meta("label", (c as Button).text)) == want:
					return c as Control
			return null
		"chip":
			var chips: Variant = ui.hud_top.get("_chips")
			if chips is Dictionary and (chips as Dictionary).has(arg):
				return ((chips as Dictionary)[arg] as Dictionary).get("panel") as Control
			return null
		"speed":
			var btns: Variant = ui.hud_top.get("_speed_btns")
			if not (btns is Dictionary):
				return null
			var map: Dictionary = btns
			var want := 0
			if arg == "fastest":
				want = TutorialChecks.fastest(map.keys())
			elif arg == "pause":
				want = 0
			else:
				want = int(arg)
			return map.get(want) as Control
		"speed_find":
			return find_button(ui.hud_top, arg)
		"panel":
			match arg:
				"goals":
					return ui.goals_panel
				"alerts":
					return ui.alerts if ui.alerts.get_child_count() > 0 else null
				"cards":
					return _first_card(ui)
				"inspector":
					return ui.inspector
				"powers":
					return ui.powers
				"overlays":
					return ui.overlay_bar
				"register":
					return ui.register.panel
				"build_bar":
					return ui.build_bar
			return null
		"powers_tab":
			return ui.powers.get("_tab_prayers") as Control if arg == "prayers" else ui.powers.get("_tab_powers") as Control
		"power":
			return ui.powers.button(arg) if ui.powers.has_method("button") else null
		"register_tab":
			if not ui.register.visible or ui.register.tabs == null:
				return null
			return ui.register.tabs.get_tab_bar()
		"town_button":
			return ui.hud_top.get("_town_btn") as Control
		"help_button":
			return find_button(ui.hud_top, "help")
	return null


static func _from_map(node: Object, field: String, key: String) -> Control:
	if node == null:
		return null
	var m: Variant = node.get(field)
	if m is Dictionary and (m as Dictionary).has(key):
		return (m as Dictionary)[key] as Control
	return null


## The first visible event card (decision cards first).
static func _first_card(ui: GameUi) -> Control:
	var best: Control = null
	for c in ui.cards.get_children():
		if c is PanelContainer and (c as Control).visible:
			best = c
			break
	return best


## A visible button under `root` whose tooltip or text contains `word`
## (case-insensitive): SIM's lock and skip buttons in the top bar.
static func find_button(root: Node, word: String) -> Control:
	if root == null or word == "":
		return null
	var w := word.to_lower()
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is BaseButton and (n as Control).is_visible_in_tree():
			var b := n as BaseButton
			var text := (b as Button).text if b is Button else ""
			if b.tooltip_text.to_lower().contains(w) or text.to_lower().contains(w):
				return b
		for ch in n.get_children():
			stack.append(ch)
	return null
