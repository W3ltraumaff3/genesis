extends TestCase
## Shared UI theme: the baked resource loads, matches what the builder makes,
## has every documented type variation, fonts and textures exist and the
## colour pairs meet contrast targets (docs/specs/ui.md §3).

const AREAS := ["ui"]


func test_theme_resource_loads() -> void:
	assert_true(ResourceLoader.exists(GenesisTheme.PATH), "genesis_theme.tres is baked")
	var th := load(GenesisTheme.PATH) as Theme
	assert_true(th != null, "theme loads as a Theme")
	assert_true(GenesisTheme.get_theme() != null, "get_theme() returns a theme")
	assert_true(th.default_font != null, "default font set")
	assert_eq(th.default_font_size, UiTokens.FONT_BODY, "default font size")


func test_theme_has_variations() -> void:
	var th := GenesisTheme.get_theme()
	for base in GenesisTheme.VARIATIONS:
		for v in GenesisTheme.VARIATIONS[base]:
			assert_eq(str(th.get_type_variation_base(v)), str(base), "variation %s" % v)


func test_baked_theme_matches_builder() -> void:
	var baked := load(GenesisTheme.PATH) as Theme
	var built := GenesisTheme.build()
	var a := Array(baked.get_type_list())
	var b := Array(built.get_type_list())
	a.sort()
	b.sort()
	assert_eq(a, b, "re-bake the theme (src/ui/theme/bake_theme.gd) after changing the builder:")
	for t in ["Button", "PrimaryButton", "MenuItem", "LineEdit", "PanelContainer"]:
		assert_eq(Array(baked.get_stylebox_list(t)).size(), Array(built.get_stylebox_list(t)).size(), "styleboxes of %s" % t)


func test_textures_and_fonts_exist() -> void:
	for n in ["panel_parchment", "panel_wood", "btn_wood_normal", "btn_gold_hover", "card_selected", "field_focus",
			"icon_check_on", "icon_knob", "separator", "menu_highlight"]:
		assert_true(GenesisTheme.tex(n) != null, "texture %s" % n)
	for role in ["title", "display", "serif", "sans", "sans_medium", "sans_bold"]:
		var f := GenesisTheme.font(role)
		assert_true(f != null and f != ThemeDB.fallback_font, "bundled font for %s" % role)


func test_contrast_meets_targets() -> void:
	assert_true(UiTokens.contrast(UiTokens.INK, UiTokens.PARCHMENT) >= 7.0, "ink on parchment (AAA)")
	assert_true(UiTokens.contrast(UiTokens.INK_SOFT, UiTokens.PARCHMENT) >= 4.5, "soft ink on parchment (AA)")
	assert_true(UiTokens.contrast(UiTokens.CREAM, UiTokens.WOOD_DARK) >= 7.0, "cream on dark wood (AAA)")
	assert_true(UiTokens.contrast(UiTokens.WOOD_DEEP, Color("#c98f2e")) >= 4.5, "text on gold buttons (AA)")
	assert_near(UiTokens.contrast(Color.WHITE, Color.BLACK), 21.0, 0.01, "contrast formula")


func test_painter_nine_patch_tiles() -> void:
	# Centre strips must repeat seamlessly: column `margin` equals column `margin + centre`.
	var r := UiPainter.parchment_panel(32, 44)
	var img: Image = r["image"]
	var m: int = r["margin"]
	var diffs := 0
	for y in range(m, m + 32):
		var a := img.get_pixel(m, y)
		var b := img.get_pixel(m + 32 - 1, y)
		var c := img.get_pixel(m + 32, y) if m + 32 < img.get_width() else b
		if absf(a.r - c.r) > 0.08:
			diffs += 1
	assert_true(diffs < 4, "parchment centre tiles horizontally (%d rows differ)" % diffs)


func test_widgets_build() -> void:
	var seg := UiSegmented.new().setup([["a", "A"], ["b", "B"]], "b")
	assert_eq(seg.value, "b")
	seg.button("a").emit_signal("pressed")
	assert_eq(seg.value, "a", "pressing a pill selects it")
	seg.select("b")
	assert_false(seg.button("a").button_pressed, "select() releases the other pills")
	assert_true(seg.button("b").button_pressed)
	seg.free()
	var cards := UiChoiceCards.new().setup([{"id": "x", "title": "X", "text": "t"}, {"id": "y", "title": "Y", "text": "t"}], "x")
	cards.select("y")
	assert_eq(cards.value, "y")
	assert_false(cards.card("x").button_pressed, "only one card selected")
	cards.free()
	var st := UiStepper.new().setup(3, 2, 4)
	st.step(5)
	assert_eq(st.value, 4, "stepper clamps")
	st.free()
	var sl := UiSliderRow.new().setup("Vol", 0.0, 1.0, 0.01, 0.5)
	assert_eq(sl.readout.text, "50 %")
	sl.free()
	assert_eq(UiKit.game_date(0), "Year 1, day 1")
	assert_eq(UiKit.game_date(1440 * 7 + 5), "Year 2, day 2")
