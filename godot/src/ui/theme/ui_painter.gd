class_name UiPainter
extends RefCounted
## Paints the theme's textures (parchment panels, wood buttons, icons) into
## Images. Run by src/ui/theme/bake_theme.gd, which saves them as PNGs under
## src/ui/theme/textures/ (committed). Nine-patch images are built so their
## centre and edge strips tile seamlessly: noise is periodic with the centre
## size and every shape is a function of the distance to the rectangle edge.

const T := preload("res://src/ui/theme/ui_tokens.gd")


## Signed distance from `p` to a rounded rectangle (negative inside).
static func sd_round_rect(p: Vector2, rect: Rect2, radius: float) -> float:
	var c := rect.get_center()
	var half := rect.size * 0.5 - Vector2(radius, radius)
	var q := (p - c).abs() - half
	var outside := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length()
	return outside + minf(maxf(q.x, q.y), 0.0) - radius


static func _seamless(size_px: int, freq: float, seed_value: int, octaves: int = 4) -> Image:
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	return n.get_seamless_image(size_px, size_px, false, false, 0.1, true)


static func _sample(img: Image, x: float, y: float) -> float:
	var w := img.get_width()
	var h := img.get_height()
	return img.get_pixel(posmod(int(x), w), posmod(int(y), h)).r


static func _blend(dst: Color, src: Color) -> Color:
	var a := src.a + dst.a * (1.0 - src.a)
	if a <= 0.0001:
		return Color(0, 0, 0, 0)
	var rgb := (Color(src.r, src.g, src.b) * src.a + Color(dst.r, dst.g, dst.b) * dst.a * (1.0 - src.a)) / a
	return Color(rgb.r, rgb.g, rgb.b, a)


static func _aa(d: float) -> float:
	## Coverage for a shape edge at signed distance d (1 inside, 0 outside).
	return clampf(0.5 - d, 0.0, 1.0)


## Parchment panel nine-patch. `margin` = patch margin (shadow + frame).
## Returns {image, margin}.
static func parchment_panel(center: int = 128, margin: int = 44, shadow: int = 14, radius: float = 14.0,
		paper: Color = T.PARCHMENT, frame: Color = T.WOOD_DARK, line: Color = T.GOLD_DEEP, seed_value: int = 11) -> Dictionary:
	var size := center + margin * 2
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var grain := _seamless(center, 0.045, seed_value, 5)
	var fibres := _seamless(center, 0.22, seed_value + 7, 2)
	var rect := Rect2(shadow, shadow - 3, size - shadow * 2, size - shadow * 2)
	for y in size:
		for x in size:
			var p := Vector2(x + 0.5, y + 0.5)
			var col := Color(0, 0, 0, 0)
			# Soft drop shadow (offset down).
			var ds := sd_round_rect(p - Vector2(0, 4), rect, radius)
			if ds > -radius:
				var sa := T.SHADOW.a * pow(clampf(1.0 - ds / float(shadow), 0.0, 1.0), 1.8)
				col = Color(T.SHADOW.r, T.SHADOW.g, T.SHADOW.b, sa)
			var d := sd_round_rect(p, rect, radius)
			var cover := _aa(d)
			if cover > 0.0:
				var g := _sample(grain, x - margin, y - margin)
				var f := _sample(fibres, x - margin, y - margin)
				var depth := -d
				var c := paper.lerp(T.PARCHMENT_LIGHT, clampf((g - 0.5) * 0.9, 0.0, 1.0))
				c = c.darkened(clampf((0.5 - g) * 0.16, 0.0, 0.1))
				c = c.darkened(clampf((f - 0.62) * 0.18, 0.0, 0.05))
				# Warm burnt edge just inside the frame.
				var burn := clampf(1.0 - (depth - 4.0) / 18.0, 0.0, 1.0)
				c = c.lerp(T.PARCHMENT_EDGE, burn * burn * 0.55)
				# Wood frame (3 px) with a lighter inner bevel.
				if depth < 3.5:
					var fc := frame.lerp(T.WOOD_LIGHT, clampf((depth - 2.0) * 0.6, 0.0, 0.5))
					c = c.lerp(fc, clampf(3.5 - depth, 0.0, 1.0))
				# Thin gold rule inset.
				var rule := 1.0 - clampf(absf(depth - 8.0) - 0.4, 0.0, 1.0)
				c = c.lerp(line, rule * 0.75)
				col = _blend(col, Color(c.r, c.g, c.b, cover))
			img.set_pixel(x, y, col)
	return {"image": img, "margin": margin}


## Dark wood panel nine-patch (side bars, HUD bars, menu column).
static func wood_panel(center: int = 128, margin: int = 36, shadow: int = 12, radius: float = 12.0, alpha: float = 0.94,
		seed_value: int = 5) -> Dictionary:
	var size := center + margin * 2
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var grain := _seamless(center, 0.02, seed_value, 4)
	var streak := _seamless(center, 0.09, seed_value + 3, 3)
	var rect := Rect2(shadow, shadow - 3, size - shadow * 2, size - shadow * 2)
	for y in size:
		for x in size:
			var p := Vector2(x + 0.5, y + 0.5)
			var col := Color(0, 0, 0, 0)
			var ds := sd_round_rect(p - Vector2(0, 4), rect, radius)
			if ds > -radius:
				col = Color(0, 0, 0, 0.5 * pow(clampf(1.0 - ds / float(shadow), 0.0, 1.0), 1.8))
			var d := sd_round_rect(p, rect, radius)
			var cover := _aa(d)
			if cover > 0.0:
				var g := _sample(grain, (x - margin) * 0.35, y - margin)
				var s := _sample(streak, (x - margin) * 0.25, (y - margin) * 1.0)
				var c := T.WOOD_DARK.lerp(T.WOOD, clampf(g * 0.8 + (s - 0.5) * 0.6, 0.0, 1.0))
				c = c.darkened(0.18)
				var depth := -d
				if depth < 3.0:
					c = c.lerp(T.WOOD_DEEP, clampf(3.0 - depth, 0.0, 1.0) * 0.9)
				var rule := 1.0 - clampf(absf(depth - 6.5) - 0.4, 0.0, 1.0)
				c = c.lerp(T.GOLD_DEEP, rule * 0.55)
				col = _blend(col, Color(c.r, c.g, c.b, cover * alpha))
			img.set_pixel(x, y, col)
	return {"image": img, "margin": margin}


## Plank button nine-patch. kind: wood, gold, berry, paper. state: normal,
## hover, pressed, disabled. Returns {image, margin}.
static func plank_button(kind: String, state: String, center: int = 128, height: int = 48) -> Dictionary:
	var margin := 14
	var w := center + margin * 2
	var img := Image.create(w, height, false, Image.FORMAT_RGBA8)
	var grain := _seamless(center, 0.03, 21 + kind.length(), 4)
	var base: Color
	var top: Color
	var border: Color
	match kind:
		"gold":
			base = Color("#c98f2e")
			top = Color("#f2c766")
			border = Color("#6e4614")
		"berry":
			base = Color("#8e3324")
			top = Color("#c2573f")
			border = Color("#4a160d")
		"paper":
			base = T.PARCHMENT_DARK
			top = T.PARCHMENT_LIGHT
			border = T.WOOD
		_:
			base = Color("#5e3819")
			top = Color("#8d5a2c")
			border = T.WOOD_DEEP
	var press := 0.0
	var rim := border
	match state:
		"hover":
			base = base.lerp(top, 0.3)
			top = top.lerp(Color(1.0, 0.9, 0.66), 0.14)
			rim = T.GOLD_BRIGHT if kind != "gold" else Color("#fff0c0")
		"pressed":
			base = base.darkened(0.15)
			top = top.darkened(0.2)
			press = 1.0
		"disabled":
			var grey := func(c: Color) -> Color:
				var l := c.get_luminance()
				return c.lerp(Color(l, l * 0.97, l * 0.92), 0.75)
			base = grey.call(base)
			top = grey.call(top)
			rim = grey.call(border)
	var shadow_h := 4.0 - press * 3.0
	var rect := Rect2(2, 1 + press, w - 4, height - 6)
	for y in height:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			var col := Color(0, 0, 0, 0)
			var ds := sd_round_rect(p - Vector2(0, shadow_h), rect, 8.0)
			if ds < 3.0 and state != "disabled":
				col = Color(0, 0, 0, 0.42 * clampf(1.0 - ds / 3.0, 0.0, 1.0))
			var d := sd_round_rect(p, rect, 8.0)
			var cover := _aa(d)
			if cover > 0.0:
				var v := clampf((p.y - rect.position.y) / rect.size.y, 0.0, 1.0)
				var c := top.lerp(base, smoothstep(0.0, 0.85, v))
				var g := _sample(grain, (x - margin) * 0.3, (y - 1) * 2.2)
				if kind != "paper":
					c = c.darkened(clampf((g - 0.45) * 0.35, -0.08, 0.12))
				else:
					c = c.darkened(clampf((g - 0.5) * 0.1, -0.03, 0.04))
				var depth := -d
				# Inner top highlight and bottom shade.
				if p.y - rect.position.y < 3.0 and depth > 1.5:
					c = c.lerp(Color(1, 0.96, 0.85), 0.22 * (1.0 - press))
				if rect.end.y - p.y < 4.0 and depth > 1.5:
					c = c.darkened(0.14)
				if depth < 2.0:
					c = c.lerp(rim, clampf(2.0 - depth, 0.0, 1.0))
				col = _blend(col, Color(c.r, c.g, c.b, cover * (0.8 if state == "disabled" else 1.0)))
			img.set_pixel(x, y, col)
	return {"image": img, "margin": margin}


## Selectable card nine-patch: paper card, gold frame when selected.
static func card(state: String, center: int = 96, margin: int = 24) -> Dictionary:
	var size := center + margin * 2
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var grain := _seamless(center, 0.05, 31, 4)
	var rect := Rect2(5, 4, size - 10, size - 10)
	var fill := T.PARCHMENT_LIGHT
	var edge := T.PARCHMENT_EDGE
	var width := 1.5
	match state:
		"hover":
			edge = T.GOLD
			width = 2.0
		"selected":
			fill = Color("#fbefcf")
			edge = T.GOLD_DEEP
			width = 3.0
		"disabled":
			fill = T.PARCHMENT_DARK
			edge = T.PARCHMENT_EDGE
	for y in size:
		for x in size:
			var p := Vector2(x + 0.5, y + 0.5)
			var col := Color(0, 0, 0, 0)
			var ds := sd_round_rect(p - Vector2(0, 2), rect, 10.0)
			if ds < 5.0:
				col = Color(0.2, 0.1, 0.0, 0.18 * clampf(1.0 - ds / 5.0, 0.0, 1.0))
			var d := sd_round_rect(p, rect, 10.0)
			var cover := _aa(d)
			if cover > 0.0:
				var g := _sample(grain, x - margin, y - margin)
				var c := fill.darkened(clampf((0.5 - g) * 0.08, -0.03, 0.05))
				var depth := -d
				if state == "selected":
					c = c.lerp(T.GOLD_BRIGHT, clampf(1.0 - depth / 22.0, 0.0, 1.0) * 0.25)
				if depth < width:
					c = c.lerp(edge, clampf(width - depth + 0.5, 0.0, 1.0))
				col = _blend(col, Color(c.r, c.g, c.b, cover))
			img.set_pixel(x, y, col)
	return {"image": img, "margin": margin}


## Inset field (LineEdit, OptionButton, progress groove).
static func field(state: String, center: int = 64, margin: int = 12) -> Dictionary:
	var size := center + margin * 2
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var rect := Rect2(1, 1, size - 2, size - 2)
	var fill := Color("#fffaf0")
	var edge := T.PARCHMENT_EDGE.darkened(0.15)
	match state:
		"focus":
			edge = T.GOLD_DEEP
		"hover":
			edge = T.WOOD_LIGHT
		"disabled":
			fill = T.PARCHMENT_DARK.lightened(0.2)
		"dark":
			fill = Color("#2b1a0c")
			edge = Color("#1a0f06")
	for y in size:
		for x in size:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := sd_round_rect(p, rect, 7.0)
			var cover := _aa(d)
			var col := Color(0, 0, 0, 0)
			if cover > 0.0:
				var depth := -d
				var c := fill
				# Inner top shadow (inset look).
				var from_top := p.y - rect.position.y
				c = c.darkened(clampf(1.0 - from_top / 5.0, 0.0, 1.0) * (0.12 if state != "dark" else 0.3))
				var w := 2.0 if state == "focus" else 1.2
				if depth < w:
					c = c.lerp(edge, clampf(w - depth + 0.5, 0.0, 1.0))
				col = Color(c.r, c.g, c.b, cover)
			img.set_pixel(x, y, col)
	return {"image": img, "margin": margin}


## Gold progress fill (horizontal gradient-free, vertical sheen).
static func progress_fill(center: int = 64, margin: int = 8, height: int = 24) -> Dictionary:
	var w := center + margin * 2
	var img := Image.create(w, height, false, Image.FORMAT_RGBA8)
	var rect := Rect2(1, 1, w - 2, height - 2)
	for y in height:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := sd_round_rect(p, rect, 6.0)
			var cover := _aa(d)
			var v := (p.y - rect.position.y) / rect.size.y
			var c := Color("#f7d27a").lerp(Color("#b57e26"), smoothstep(0.1, 1.0, v))
			if v < 0.3:
				c = c.lerp(Color("#fff3c8"), (0.3 - v) * 1.2)
			if -d < 1.2:
				c = c.lerp(Color("#7a5314"), 0.6)
			img.set_pixel(x, y, Color(c.r, c.g, c.b, cover))
	return {"image": img, "margin": margin}


## Horizontal glow strip used behind hovered main-menu items.
static func menu_highlight(w: int = 256, h: int = 48) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var u := float(x) / float(w - 1)
			var v := float(y) / float(h - 1)
			var a := 0.0
			a = smoothstep(0.0, 0.18, u) * (1.0 - smoothstep(0.55, 1.0, u))
			a *= 1.0 - pow(absf(v - 0.5) * 2.0, 3.0)
			var c := T.GOLD.lerp(T.GOLD_BRIGHT, 0.4)
			img.set_pixel(x, y, Color(c.r, c.g, c.b, a * 0.32))
	# A thin gold line at the left.
	for y in range(int(h * 0.2), int(h * 0.8)):
		for x in 3:
			img.set_pixel(x, y, Color(T.GOLD_BRIGHT.r, T.GOLD_BRIGHT.g, T.GOLD_BRIGHT.b, 0.95 - x * 0.3))
	return img


## Ornamental separator: a thin gold rule fading out at both ends with a
## small diamond in the middle.
static func separator(w: int = 512, h: int = 14) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var cy := float(h) * 0.5
	for y in h:
		for x in w:
			var u := float(x) / float(w - 1)
			var fade := smoothstep(0.0, 0.3, u) * smoothstep(1.0, 0.7, u)
			var line_a := clampf(1.0 - absf(y + 0.5 - cy) / 0.9, 0.0, 1.0) * fade
			var dx := absf(x + 0.5 - w * 0.5)
			var dy := absf(y + 0.5 - cy)
			var diamond := clampf(5.5 - (dx + dy), 0.0, 1.0)
			var a := maxf(line_a * 0.85, diamond)
			img.set_pixel(x, y, Color(T.GOLD_DEEP.r, T.GOLD_DEEP.g, T.GOLD_DEEP.b, a))
	return img


# --- icons (drawn with signed distances, 2x supersampled by size) ----------------------

static func _icon(size: int, shade: Callable) -> Image:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			img.set_pixel(x, y, shade.call(Vector2(x + 0.5, y + 0.5), float(size)))
	return img


static func check_icon(checked: bool, radio: bool = false, disabled: bool = false, size: int = 28) -> Image:
	return _icon(size, func(p: Vector2, s: float) -> Color:
		var r := Rect2(3, 3, s - 6, s - 6)
		var d := sd_round_rect(p, r, (s - 6) * 0.5 if radio else 6.0)
		var cover := _aa(d)
		if cover <= 0.0:
			return Color(0, 0, 0, 0)
		var fill := Color("#fffaf0") if not disabled else T.PARCHMENT_DARK
		var edge := T.WOOD if not disabled else T.INK_FAINT
		var c := fill
		if checked:
			c = T.GOLD.lerp(T.GOLD_BRIGHT, clampf(1.0 - (p.y - 3.0) / (s - 6.0), 0.0, 1.0) * 0.6)
			if disabled:
				c = T.PARCHMENT_EDGE
		if -d < 1.8:
			c = c.lerp(edge, clampf(2.3 + d, 0.0, 1.0))
		if checked:
			var mark := 0.0
			if radio:
				mark = _aa((p - Vector2(s, s) * 0.5).length() - s * 0.17)
			else:
				# Tick: two segments.
				var a := Vector2(s * 0.27, s * 0.52)
				var b := Vector2(s * 0.44, s * 0.68)
				var e := Vector2(s * 0.74, s * 0.33)
				var dist := minf(_seg(p, a, b), _seg(p, b, e)) - s * 0.075
				mark = _aa(dist)
			c = c.lerp(T.WOOD_DEEP, mark)
		return Color(c.r, c.g, c.b, cover))


static func _seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var pa := p - a
	var ba := b - a
	var h := clampf(pa.dot(ba) / ba.dot(ba), 0.0, 1.0)
	return (pa - ba * h).length()


## Toggle switch (pill with a knob), 48 x 26.
static func switch_icon(on: bool) -> Image:
	var w := 48
	var h := 26
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rect := Rect2(1, 1, w - 2, h - 2)
	var knob_c := Vector2(w - 13.0 if on else 13.0, h * 0.5)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := sd_round_rect(p, rect, (h - 2) * 0.5)
			var col := Color(0, 0, 0, 0)
			var cover := _aa(d)
			if cover > 0.0:
				var c := T.LEAF if on else Color("#b9a27c")
				c = c.darkened(clampf(1.0 - (p.y - 1.0) / 6.0, 0.0, 1.0) * 0.25)
				if -d < 1.2:
					c = c.lerp(T.WOOD_DARK, 0.7)
				col = Color(c.r, c.g, c.b, cover)
			var kd := (p - knob_c).length() - 9.5
			var kc := _aa(kd)
			if kc > 0.0:
				var k := Color("#fffaf0").lerp(T.PARCHMENT_DARK, clampf((p.y - knob_c.y + 9.0) / 18.0, 0.0, 1.0))
				if -kd < 1.2:
					k = k.lerp(T.WOOD, 0.6)
				col = _blend(col, Color(k.r, k.g, k.b, kc))
			img.set_pixel(x, y, col)
	return img


## Chevron arrow (down, up, left, right).
static func arrow_icon(dir: String, color: Color = T.INK_SOFT, size: int = 20) -> Image:
	return _icon(size, func(p: Vector2, s: float) -> Color:
		var q := p
		match dir:
			"up":
				q = Vector2(p.x, s - p.y)
			"left":
				q = Vector2(p.y, p.x)
			"right":
				q = Vector2(p.y, s - p.x)
		var a := Vector2(s * 0.28, s * 0.38)
		var b := Vector2(s * 0.5, s * 0.62)
		var e := Vector2(s * 0.72, s * 0.38)
		var dist := minf(_seg(q, a, b), _seg(q, b, e)) - s * 0.07
		return Color(color.r, color.g, color.b, _aa(dist)))


## Slider grabber: a gold coin with a dark rim.
static func knob_icon(hover: bool, size: int = 26) -> Image:
	return _icon(size, func(p: Vector2, s: float) -> Color:
		var c0 := Vector2(s, s) * 0.5
		var d := (p - c0).length() - (s * 0.5 - 2.0)
		var cover := _aa(d)
		if cover <= 0.0:
			var sh := (p - c0 - Vector2(0, 1.5)).length() - (s * 0.5 - 1.0)
			return Color(0, 0, 0, 0.35 * _aa(sh))
		var v := (p.y - 2.0) / (s - 4.0)
		var c := Color("#fbe199").lerp(Color("#b8822b"), v)
		if hover:
			c = c.lightened(0.12)
		if -d < 2.0:
			c = c.lerp(T.WOOD_DEEP, clampf(2.5 + d, 0.0, 1.0))
		var inner := absf((p - c0).length() - s * 0.2) - 0.8
		c = c.lerp(Color("#9a6a20"), _aa(inner) * 0.6)
		return Color(c.r, c.g, c.b, cover))


## Close cross.
static func close_icon(color: Color = T.INK_SOFT, size: int = 22) -> Image:
	return _icon(size, func(p: Vector2, s: float) -> Color:
		var m := s * 0.27
		var dist := minf(_seg(p, Vector2(m, m), Vector2(s - m, s - m)), _seg(p, Vector2(s - m, m), Vector2(m, s - m))) - s * 0.065
		return Color(color.r, color.g, color.b, _aa(dist)))


## Padlock (password-protected games).
static func lock_icon(color: Color = T.INK_SOFT, size: int = 20) -> Image:
	return _icon(size, func(p: Vector2, s: float) -> Color:
		var body := sd_round_rect(p, Rect2(s * 0.2, s * 0.45, s * 0.6, s * 0.45), 2.0)
		var arc_c := Vector2(s * 0.5, s * 0.45)
		var ring := absf((p - arc_c).length() - s * 0.2) - s * 0.06
		if p.y > arc_c.y:
			ring = 99.0
		var a := maxf(_aa(body), _aa(ring))
		return Color(color.r, color.g, color.b, a))
