class_name NewWorldDialog
extends ShellDialog
## "A new valley": world name, size, mode, start preset, difficulty, seed and
## (for Co-op valley / Rival gods) host settings. `start_requested(options)`
## carries the dictionary the app starts the world with (docs/specs/ui.md §2.3):
##   {name, size, seed, seed_text, preset, mode, difficulty, player_name,
##    towns: "own" | "shared" (co-op; rival gods always "own"),
##    host: {port, password, max_players, upnp, lan}}   (host only when mode != solo)
## With own towns the size must fit max players (SimSetup.PLAYER_CAPACITY,
## a reserved site per player slot): the dialog picks a fitting size until the
## player chooses one, else explains the fix and refuses to start.

signal start_requested(options: Dictionary)

const SIZES := [
	{"id": "192", "size": 192, "title": "Valley", "text": "0.4 km across. Room for 3-4 towns.", "badge": "1-3 players", "players": 1},
	{"id": "384", "size": 384, "title": "Region", "text": "0.8 km across. Room for 6-8 towns.", "badge": "up to 6 players", "players": 6},
	{"id": "512", "size": 512, "title": "Highlands", "text": "1 km across. Room for 10-12 towns.", "badge": "up to 8 players", "players": 8},
]
const MODES := [
	{"id": "solo", "title": "Solo", "text": "The whole valley is yours. Plays offline, pause any time."},
	{"id": "coop", "title": "Co-op valley", "text": "Friends build the valley together: a town each, or one shared village."},
	{"id": "rivals", "title": "Rival gods", "text": "Up to 4 gods compete for the hearts of one valley."},
]
const PRESETS := [
	["wagon", "Wagon start", "Two families arrive with a cart of wood, stone, tools and food."],
	["big_valley", "Big valley", "Start with an established hamlet of about 30 people."],
]
const TOWNS := [
	["own", "Own town per player", "Everyone who joins gets their own start at a fair site of their own."],
	["shared", "One shared town", "Everyone builds the host's town together. Shared stock, a faith pool each."],
]
const DIFFICULTIES := [
	["gentle", "Gentle", "Hearty harvests, cheap buildings, generous faith. For relaxed building."],
	["normal", "Normal", "The valley as intended: needs matter, help is always within reach."],
	["hard", "Hard", "Hungry mouths, dear materials, scarce faith. Every choice counts."],
]
const NAME_PARTS_A := ["Willow", "Amber", "Hollow", "Bright", "Elder", "Thistle", "Mill", "Fern", "Oak", "Lark",
		"Rose", "Silver", "Honey", "Moss", "Bramble", "Clover", "Ash", "Heather", "Wren", "Meadow"]
const NAME_PARTS_B := ["mere", "brook", "dale", "ford", "vale", "haven", "wick", "field", "stead", "combe", "hollow",
		"bourne", "glen", "lea", "thorpe"]
const MAX_PLAYERS_COOP := 8
const MAX_PLAYERS_RIVALS := 4

var name_edit: LineEdit
var size_cards: UiChoiceCards
var mode_cards: UiChoiceCards
var preset_seg: UiSegmented
var difficulty_seg: UiSegmented
var difficulty_caption: Label
var preset_caption: Label
var towns_seg: UiSegmented
var towns_caption: Label
var towns_box: VBoxContainer
var seed_edit: LineEdit
var host_box: PanelContainer
var player_edit: LineEdit
var port_edit: LineEdit
var password_edit: LineEdit
var max_players: UiStepper
var upnp_check: BaseButton
var lan_check: BaseButton
var error_label: Label
var size_hint: Label
var start_button: Button
var _size_touched := false
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	super._init()
	dialog_width = UiTokens.DIALOG_WIDTH_L
	title_text = TranslationServer.translate("A new valley")
	subtitle_text = TranslationServer.translate("Choose where your people settle and who builds with you.")


func build() -> void:
	_rng.randomize()
	# Name.
	name_edit = UiKit.line_edit(random_name(_rng), tr("Name your world"), 40)
	var dice_name := UiKit.button(tr("Another"), "SecondaryButton", func() -> void: name_edit.text = random_name(_rng))
	dice_name.tooltip_text = tr("Suggest another name")
	var name_row := UiKit.hbox(UiTokens.SPACE_M, [name_edit, dice_name])
	body.add_child(UiKit.row(tr("World name"), name_row, "", 170))

	# Mode.
	body.add_child(UiKit.section(tr("How do you play?")))
	mode_cards = UiChoiceCards.new().setup(_tr_cards(MODES), "solo", 112)
	mode_cards.changed.connect(_on_mode)
	body.add_child(mode_cards)

	# Size.
	body.add_child(UiKit.section(tr("World size")))
	var size_opts: Array = []
	for s in SIZES:
		var o: Dictionary = (s as Dictionary).duplicate()
		o["title"] = tr(o["title"])
		o["text"] = tr(o["text"])
		o["badge"] = tr(o["badge"])
		size_opts.append(o)
	size_cards = UiChoiceCards.new().setup(size_opts, "192", 124)
	size_cards.changed.connect(func(_id: String) -> void:
		_size_touched = true
		_update_hints())
	body.add_child(size_cards)
	size_hint = UiKit.label("", "Caption", true)
	body.add_child(size_hint)

	# Start and difficulty side by side.
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", UiTokens.SPACE_XXL)
	grid.add_theme_constant_override("v_separation", UiTokens.SPACE_S)
	var start_col := UiKit.vbox(UiTokens.SPACE_S)
	start_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_col.add_child(UiKit.label(tr("Start"), "HeaderSmall"))
	preset_seg = UiSegmented.new().setup(_tr_pairs(PRESETS), "wagon")
	preset_seg.changed.connect(func(_id: String) -> void: _update_hints())
	start_col.add_child(preset_seg)
	preset_caption = UiKit.label("", "Caption", true)
	preset_caption.custom_minimum_size = Vector2(380, 0)
	start_col.add_child(preset_caption)
	towns_box = UiKit.vbox(UiTokens.SPACE_S)
	towns_box.add_child(UiKit.label(tr("Towns"), "HeaderSmall"))
	towns_seg = UiSegmented.new().setup(_tr_pairs(TOWNS), "own")
	towns_seg.changed.connect(func(_id: String) -> void:
		_fit_size()
		_update_hints())
	towns_box.add_child(towns_seg)
	towns_caption = UiKit.label("", "Caption", true)
	towns_caption.custom_minimum_size = Vector2(380, 0)
	towns_box.add_child(towns_caption)
	start_col.add_child(towns_box)
	var diff_col := UiKit.vbox(UiTokens.SPACE_S)
	diff_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diff_col.add_child(UiKit.label(tr("Difficulty"), "HeaderSmall"))
	difficulty_seg = UiSegmented.new().setup(_tr_pairs(DIFFICULTIES), "normal")
	difficulty_seg.changed.connect(func(_id: String) -> void: _update_hints())
	diff_col.add_child(difficulty_seg)
	difficulty_caption = UiKit.label("", "Caption", true)
	difficulty_caption.custom_minimum_size = Vector2(380, 0)
	diff_col.add_child(difficulty_caption)
	grid.add_child(start_col)
	grid.add_child(diff_col)
	body.add_child(grid)

	# Seed.
	seed_edit = UiKit.line_edit(str(random_seed(_rng)), tr("Any number or word"), 32)
	var dice := UiKit.button(tr("Random"), "SecondaryButton", func() -> void: seed_edit.text = str(random_seed(_rng)))
	var seed_row := UiKit.hbox(UiTokens.SPACE_M, [seed_edit, dice])
	body.add_child(UiKit.row(tr("Seed"), seed_row, tr("Same seed, same valley."), 170))

	# Host settings.
	host_box = PanelContainer.new()
	host_box.theme_type_variation = "InsetPanel"
	var hv := UiKit.vbox(UiTokens.SPACE_M)
	host_box.add_child(hv)
	hv.add_child(UiKit.section(tr("Hosting"), tr("Friends join from Join game, on your network or over the internet.")))
	player_edit = UiKit.line_edit(ShellApi.player_name(), tr("How others see you"), 24)
	hv.add_child(UiKit.row(tr("Your name"), player_edit, "", 170))
	port_edit = UiKit.line_edit(str(ShellPrefs.get_value("host", "port")), "24713", 5)
	port_edit.custom_minimum_size = Vector2(140, 44)
	port_edit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var port_row := UiKit.hbox(UiTokens.SPACE_M, [port_edit, UiKit.label(tr("UDP, default 24713"), "Caption")])
	hv.add_child(UiKit.row(tr("Port"), port_row, "", 170))
	password_edit = UiKit.line_edit("", tr("Optional"), 64)
	password_edit.secret = true
	hv.add_child(UiKit.row(tr("Password"), password_edit, "", 170))
	max_players = UiStepper.new().setup(int(ShellPrefs.get_value("host", "max_players")), 2, MAX_PLAYERS_COOP)
	max_players.changed.connect(func(_v: int) -> void:
		_fit_size()
		_update_hints())
	hv.add_child(UiKit.row(tr("Max players"), UiKit.hbox(0, [max_players, UiKit.spacer()]), "", 170))
	upnp_check = UiKit.check(tr("Open the port on my router (UPnP)"), bool(ShellPrefs.get_value("host", "upnp")))
	lan_check = UiKit.check(tr("Announce on my local network"), bool(ShellPrefs.get_value("host", "lan")))
	hv.add_child(upnp_check)
	hv.add_child(lan_check)
	body.add_child(host_box)

	error_label = UiKit.label("", "ErrorLabel", true)
	error_label.visible = false
	body.add_child(error_label)

	add_footer_button(tr("Cancel"), "GhostButton", back, 120)
	start_button = add_footer_button(tr("Found the valley"), "PrimaryButton", _on_start, 240)
	_on_mode("solo")


func focus_default() -> void:
	if name_edit != null and is_inside_tree():
		name_edit.grab_focus()


static func random_name(rng: RandomNumberGenerator) -> String:
	return NAME_PARTS_A[rng.randi_range(0, NAME_PARTS_A.size() - 1)] + NAME_PARTS_B[rng.randi_range(0, NAME_PARTS_B.size() - 1)]


static func random_seed(rng: RandomNumberGenerator) -> int:
	return rng.randi_range(1, 999_999_999)


## A seed from what the player typed: numbers as is, words hashed.
static func seed_from_text(text: String) -> int:
	var t := text.strip_edges()
	if t == "":
		return 1
	if t.is_valid_int():
		return absi(int(t)) % 2_147_483_647
	return absi(t.hash()) % 2_147_483_647


## Port from text; -1 when invalid (1024..65535).
static func parse_port(text: String) -> int:
	var t := text.strip_edges()
	if not t.is_valid_int():
		return -1
	var p := int(t)
	return p if p >= 1024 and p <= 65535 else -1


## The options dictionary from the current choices.
func options() -> Dictionary:
	var mode := mode_cards.value
	var opts := {
		"name": name_edit.text.strip_edges(),
		"size": int(size_cards.value),
		"seed": seed_from_text(seed_edit.text),
		"seed_text": seed_edit.text.strip_edges(),
		"preset": preset_seg.value,
		"mode": mode,
		"difficulty": difficulty_seg.value,
		"player_name": player_edit.text.strip_edges() if mode != "solo" else ShellApi.player_name(),
	}
	if mode == "coop":
		opts["towns"] = towns_seg.value
	elif mode == "rivals":
		opts["towns"] = "own"
	if mode != "solo":
		opts["host"] = {
			"port": parse_port(port_edit.text),
			"password": password_edit.text,
			"max_players": max_players.value,
			"upnp": upnp_check.button_pressed,
			"lan": lan_check.button_pressed,
		}
	return opts


## "" when the options can start a world, else a player-facing reason.
static func validate(opts: Dictionary) -> String:
	if str(opts.get("name", "")).strip_edges() == "":
		return TranslationServer.translate("Give your world a name.")
	if not [192, 384, 512].has(int(opts.get("size", 0))):
		return TranslationServer.translate("Choose a world size.")
	if str(opts.get("mode", "")) != "solo":
		var host: Dictionary = opts.get("host", {})
		if str(opts.get("player_name", "")).strip_edges() == "":
			return TranslationServer.translate("Choose the name other players will see.")
		if int(host.get("port", -1)) < 0:
			return TranslationServer.translate("The port must be a number between 1024 and 65535.")
		var cap := MAX_PLAYERS_RIVALS if str(opts["mode"]) == "rivals" else MAX_PLAYERS_COOP
		if int(host.get("max_players", 0)) < 2 or int(host.get("max_players", 0)) > cap:
			return TranslationServer.translate("Between 2 and %d players can play in this mode.") % cap
		var room := size_problem(opts)
		if room != "":
			return room
	return ""


## True when every player gets their own town (rival gods, co-op own towns).
static func own_towns(opts: Dictionary) -> bool:
	var mode := str(opts.get("mode", "solo"))
	return mode == "rivals" or (mode == "coop" and str(opts.get("towns", "own")) != "shared")


## "" when the size fits max players' own towns (a reserved site each), else
## the fix in words.
static func size_problem(opts: Dictionary) -> String:
	if not own_towns(opts):
		return ""
	var size := int(opts.get("size", 0))
	var players := int((opts.get("host", {}) as Dictionary).get("max_players", 0))
	var cap := SimSetup.player_capacity(size)
	if players <= cap:
		return ""
	var fits: Array[String] = []
	for s in SIZES:
		if int(s["size"]) > size and SimSetup.player_capacity(int(s["size"])) >= players:
			fits.append(TranslationServer.translate(str(s["title"])))
	var here := TranslationServer.translate(str(_size_entry(size).get("title", "This world")))
	if fits.is_empty():
		return TranslationServer.translate("%s has room for %d own towns. Allow at most %d players.") % [here, cap, cap]
	return TranslationServer.translate("%s has room for %d own towns. Choose %s for %d players, or allow fewer players.") 			% [here, cap, TranslationServer.translate(" or ").join(fits), players]


static func _size_entry(size: int) -> Dictionary:
	for s in SIZES:
		if int(s["size"]) == size:
			return s
	return {}


## Until the player picks a size: the mode's suggestion, or larger when the
## own towns of max players need it.
func _fit_size() -> void:
	if _size_touched or size_cards == null:
		return
	var mode := mode_cards.value
	var base := 192 if mode == "solo" else 384
	var o := {"mode": mode, "towns": towns_seg.value}
	var need := max_players.value if mode != "solo" and own_towns(o) else 1
	size_cards.select(str(SimSetup.size_for_players(need, base)))


func _on_mode(mode: String) -> void:
	host_box.visible = mode != "solo"
	towns_box.visible = mode == "coop"
	max_players.set_range(2, MAX_PLAYERS_RIVALS if mode == "rivals" else MAX_PLAYERS_COOP)
	if mode == "rivals" and max_players.value > MAX_PLAYERS_RIVALS:
		max_players.set_value(MAX_PLAYERS_RIVALS)
	_fit_size()
	_update_hints()
	refit()


func _update_hints() -> void:
	for d in DIFFICULTIES:
		if d[0] == difficulty_seg.value:
			difficulty_caption.text = tr(d[2])
	for p in PRESETS:
		if p[0] == preset_seg.value:
			preset_caption.text = tr(p[2])
	for p in TOWNS:
		if p[0] == towns_seg.value:
			towns_caption.text = tr(p[2])
	var size := int(size_cards.value)
	var mode := mode_cards.value
	var hint := ""
	if mode == "solo" and size == 512:
		hint = tr("Highlands is a lot of land for one god: plenty of space for many towns, but a longer walk between them.")
	elif mode != "solo" and size == 192:
		hint = tr("A Valley is snug for several players. Region gives every god room for a town.")
	var room := size_problem(options())
	if room != "":
		hint = room
	size_hint.text = hint
	size_hint.visible = hint != ""
	if room != "":
		size_hint.add_theme_color_override("font_color", UiTokens.BERRY)
	else:
		size_hint.remove_theme_color_override("font_color")


func _on_start() -> void:
	var opts := options()
	var err := validate(opts)
	error_label.text = err
	error_label.visible = err != ""
	if err != "":
		return
	if opts.has("host"):
		var h: Dictionary = opts["host"]
		ShellPrefs.set_value("host", "port", int(h["port"]), false)
		ShellPrefs.set_value("host", "max_players", int(h["max_players"]), false)
		ShellPrefs.set_value("host", "upnp", bool(h["upnp"]), false)
		ShellPrefs.set_value("host", "lan", bool(h["lan"]))
		if str(opts["player_name"]) != ShellApi.player_name():
			ShellApi.set_player_name(str(opts["player_name"]))
	start_requested.emit(opts)


func _tr_cards(list: Array) -> Array:
	var out: Array = []
	for o in list:
		var d: Dictionary = (o as Dictionary).duplicate()
		d["title"] = tr(d["title"])
		d["text"] = tr(d["text"])
		out.append(d)
	return out


func _tr_pairs(list: Array) -> Array:
	var out: Array = []
	for o in list:
		out.append([o[0], tr(o[1]), tr(o[2])])
	return out
