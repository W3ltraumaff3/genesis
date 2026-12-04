class_name VictoryScreen
extends ShellScreen
## The finale (docs/specs/ui.md §12): the Great Work's art drifting behind a
## dark gradient, "The valley is complete", the valley's statistics, one row
## per player in multiplayer, and the way on: read the book, export it, or
## continue playing.

signal read_requested
signal export_requested
signal continue_requested

var world: World = null
## The local player (whose faith the tiles show).
var player_id := 1
var show_export := true

var stats: Dictionary = {}
var _read: Button


func setup(w: World, local_player: int) -> VictoryScreen:
	world = w
	player_id = local_player
	return self


## "six years · peak population 104 · three generations · two landmarks".
static func stats_line(s: Dictionary) -> String:
	var parts: Array = [SimBook.span_text(int(s.get("days", 0))),
		TranslationServer.translate("peak population %d") % int(s.get("peak", 0)),
		SimBook.plural(maxi(1, int(s.get("generations", 1))), "generation", "generations"),
		SimBook.plural(int(s.get("landmarks", 0)), "landmark", "landmarks")]
	return " · ".join(parts)


## Statistic tiles: [[value, caption], ...].
static func tiles(s: Dictionary, local_player: int) -> Array:
	var faith := 0
	for pl: Dictionary in s.get("players", []):
		if int(pl.get("id", 0)) == local_player:
			faith = int(pl.get("faith", 0))
	var days := int(s.get("days", 0))
	var years := days / World.DAYS_PER_YEAR
	var age := [str(years), TranslationServer.translate("year" if years == 1 else "years")] if days >= World.DAYS_PER_YEAR \
		else [str(maxi(1, days)), TranslationServer.translate("day" if days <= 1 else "days")]
	return [age, [str(int(s.get("peak", 0))), TranslationServer.translate("peak population")],
		[str(maxi(1, int(s.get("generations", 1)))), TranslationServer.translate("generations")],
		[str(int(s.get("landmarks", 0))), TranslationServer.translate("landmarks")],
		[str(int(s.get("miracles", 0))), TranslationServer.translate("miracles")],
		[str(faith), TranslationServer.translate("faith")]]


func build() -> void:
	name = "VictoryScreen"
	var done: Dictionary = SimHistory.record(world).get("done", {}) if world != null else {}
	stats = done.get("stats", {})
	if stats.is_empty() and world != null:
		stats = SimBook.valley_stats(world)
	var backdrop := ArtBackdrop.new()
	for a in ["cards/great_work", "cards/book_of_the_valley", "loading"]:
		if ArtBackdrop.load_art(a) != null:
			backdrop.art = a
			break
	backdrop.bottom_shade = 0.9
	backdrop.drift_seconds = 60.0
	add_child(backdrop)
	var shade := ColorRect.new()
	shade.color = Color(0.05, 0.03, 0.01, 0.42)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var col := UiKit.vbox(UiTokens.SPACE_L)
	col.custom_minimum_size = Vector2(1180, 0)
	center.add_child(col)
	var cap := UiKit.label(tr("The Great Work is finished"), "LabelOnWood")
	cap.add_theme_font_override("font", GenesisTheme.font("serif"))
	cap.add_theme_font_size_override("font_size", 30)
	cap.add_theme_color_override("font_color", UiTokens.GOLD_BRIGHT)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(cap)
	var title := UiKit.label(tr("The valley is complete"), "TitleLabel")
	title.name = "Title"
	title.add_theme_font_size_override("font_size", 78)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var sub := UiKit.label(subtitle_text(), "LabelOnWood", true)
	sub.name = "Subtitle"
	sub.add_theme_font_override("font", GenesisTheme.font("serif"))
	sub.add_theme_font_size_override("font_size", 26)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)
	col.add_child(UiKit.gap(UiTokens.SPACE_S))
	var row := UiKit.hbox(UiTokens.SPACE_M)
	row.name = "Tiles"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for tile: Array in tiles(stats, player_id):
		row.add_child(_tile(str(tile[0]), str(tile[1])))
	col.add_child(row)
	var players: Array = stats.get("players", [])
	if players.size() > 1:
		col.add_child(_players(players))
	col.add_child(UiKit.gap(UiTokens.SPACE_M))
	var buttons := UiKit.hbox(UiTokens.SPACE_L)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_read = UiKit.button(tr("Read the Book of the Valley"), "PrimaryButton", func() -> void: read_requested.emit(), 330)
	_read.name = "Read"
	buttons.add_child(_read)
	if show_export:
		var ex := UiKit.button(tr("Export the book"), "SecondaryButton", func() -> void: export_requested.emit(), 220)
		ex.name = "Export"
		buttons.add_child(ex)
	var cont := UiKit.button(tr("Continue playing"), "SecondaryButton", back, 220)
	cont.name = "Continue"
	buttons.add_child(cont)
	col.add_child(buttons)
	UiKit.chain_focus(buttons.get_children(), true)
	for i in col.get_child_count():
		UiKit.appear(col.get_child(i) as Control, 0.25 + 0.12 * i, 16.0)


func subtitle_text() -> String:
	if world == null:
		return ""
	var done: Dictionary = SimHistory.record(world).get("done", {})
	var t: Town = world.towns.get(int(done.get("town", 0)))
	var tick := int(done.get("t", world.tick))
	var town := t.name if t != null else tr("the valley")
	return tr("%s finished the Great Work on day %d, in the %s year of the valley.") % [town, SimBook.day_of(tick),
		SimBook.ordinal(SimBook.year_of(tick))]


func _tile(value: String, caption: String) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", GenesisTheme.flat(Color(UiTokens.WOOD_DEEP, 0.82), Color(UiTokens.GOLD, 0.8), 1,
		UiTokens.RADIUS_M, Vector4(18, 12, 18, 12)))
	p.custom_minimum_size = Vector2(176, 0)
	var v := UiKit.vbox(0)
	p.add_child(v)
	var val := UiKit.label(value, "LabelOnWood")
	val.add_theme_font_override("font", GenesisTheme.font("display"))
	val.add_theme_font_size_override("font_size", 44)
	val.add_theme_color_override("font_color", UiTokens.GOLD_BRIGHT)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(val)
	var cap := UiKit.label(caption, "CaptionOnWood")
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(cap)
	return p


func _players(players: Array) -> Control:
	var p := PanelContainer.new()
	p.name = "Players"
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", GenesisTheme.flat(Color(UiTokens.WOOD_DEEP, 0.78), Color(UiTokens.GOLD_DEEP, 0.8), 1,
		UiTokens.RADIUS_M, Vector4(22, 12, 22, 12)))
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 36)
	grid.add_theme_constant_override("v_separation", 6)
	p.add_child(grid)
	for h in [tr("God"), tr("Towns"), tr("Devotees"), tr("Faith"), tr("Miracles")]:
		grid.add_child(UiKit.label(h, "CaptionOnWood"))
	var known := bool(stats.get("miracles_known", true))
	for pl: Dictionary in players:
		var name_row := UiKit.hbox(UiTokens.SPACE_S)
		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(14, 14)
		dot.color = _player_color(int(pl.get("id", 0)))
		name_row.add_child(UiKit.margin(dot, 0, 6, 0, 0))
		name_row.add_child(UiKit.label(str(pl.get("name", "")), "LabelOnWood"))
		grid.add_child(name_row)
		grid.add_child(UiKit.label(", ".join(pl.get("towns", [])), "LabelOnWood"))
		grid.add_child(UiKit.label(str(int(pl.get("devotees", 0))), "LabelOnWood"))
		grid.add_child(UiKit.label(str(int(pl.get("faith", 0))), "LabelOnWood"))
		grid.add_child(UiKit.label(str(int(pl.get("miracles", 0))) if known else "–", "LabelOnWood"))
	return p


func _player_color(id: int) -> Color:
	var session := get_node_or_null("/root/Session") if is_inside_tree() else null
	if session != null and session.has_method("player_color"):
		var c: Variant = session.call("player_color", id)
		if c is Color and c != Color.WHITE:
			return c
	return [UiTokens.GOLD, UiTokens.SKY_LIGHT, UiTokens.LEAF_LIGHT, UiTokens.BERRY_LIGHT][posmod(id - 1, 4)]


func back() -> bool:
	continue_requested.emit()
	close()
	return true


func focus_default() -> void:
	if _read != null:
		_read.grab_focus()
