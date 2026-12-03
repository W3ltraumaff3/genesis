class_name ArtBackdrop
extends Control
## Full-screen painted backdrop for the menu, splash and loading screens:
## Flux art (res://assets/art/<name>.png) with a slow Ken Burns drift and a
## gentle mouse parallax, drifting golden motes and a vignette. When the art
## is missing it paints a stylised sunset valley so the menu still looks good.

const ART_DIR := "res://assets/art/"

## Art name ("menu", "loading") and drift settings.
var art := "menu"
var drift_seconds := 48.0
var zoom_from := 1.06
var zoom_to := 1.16
var parallax_px := 14.0
var motes := true
## 0..1 darkening on the left for menu readability (0 = none).
var left_shade := 0.0
## Darkening at the bottom (loading screen).
var bottom_shade := 0.0

var texture: Texture2D = null
var _t := 0.0
var _mouse := Vector2.ZERO
var _particles: CPUParticles2D
var _left_tex: GradientTexture2D
var _bottom_tex: GradientTexture2D
var _vignette_tex: GradientTexture2D
var _sky_tex: GradientTexture2D


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func _ready() -> void:
	texture = load_art(art)
	if motes:
		_add_motes()
	resized.connect(_on_resized)
	_on_resized()


static func load_art(name: String) -> Texture2D:
	for ext in [".png", ".jpg", ".webp"]:
		var p: String = ART_DIR + name + ext
		if ResourceLoader.exists(p):
			var t := load(p) as Texture2D
			if t != null:
				return t
	return null


func has_art() -> bool:
	return texture != null


func _process(delta: float) -> void:
	_t += delta
	var vp := get_viewport()
	if vp != null and size.x > 0:
		var m := vp.get_mouse_position() / size - Vector2(0.5, 0.5)
		_mouse = _mouse.lerp(m.clamp(Vector2(-0.5, -0.5), Vector2(0.5, 0.5)), clampf(delta * 2.0, 0.0, 1.0))
	queue_redraw()


func _on_resized() -> void:
	if _particles != null:
		_particles.position = Vector2(size.x * 0.5, size.y * 0.55)
		_particles.emission_rect_extents = Vector2(size.x * 0.55, size.y * 0.45)


## 0..1..0 over `drift_seconds` (smooth ping-pong).
func _phase() -> float:
	return 0.5 - 0.5 * cos(_t / drift_seconds * TAU)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if texture != null:
		_draw_art(r)
	else:
		_draw_painted(r)
	_draw_shades(r)


func _draw_art(r: Rect2) -> void:
	var ts := texture.get_size()
	var cover := maxf(r.size.x / ts.x, r.size.y / ts.y)
	var ph := _phase()
	var zoom := lerpf(zoom_from, zoom_to, ph)
	var draw_size := ts * cover * zoom
	var slack := draw_size - r.size
	# Drift from the right third towards the centre, plus parallax.
	var focus := Vector2(lerpf(0.62, 0.45, ph), lerpf(0.42, 0.55, ph))
	var pos := -slack * focus - _mouse * parallax_px
	draw_texture_rect(texture, Rect2(pos, draw_size), false)


## A painted sunset valley: sky gradient, sun glow, five hill layers with
## parallax, mist bands and a little village silhouette with lit windows.
func _draw_painted(r: Rect2) -> void:
	var w := r.size.x
	var h := r.size.y
	var sky := [Color("#3d4f86"), Color("#8a6aa0"), Color("#e79a6f"), Color("#f7c97f")]
	if _sky_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.24, 0.48, 0.72, 1.0])
		g.colors = PackedColorArray([sky[0], sky[1], sky[2], sky[3], sky[3]])
		_sky_tex = GradientTexture2D.new()
		_sky_tex.gradient = g
		_sky_tex.fill_to = Vector2(0, 1)
		_sky_tex.width = 4
		_sky_tex.height = 256
	draw_texture_rect(_sky_tex, r, false)
	var ph := _phase()
	var sun := Vector2(w * lerpf(0.64, 0.6, ph), h * lerpf(0.47, 0.45, ph)) - _mouse * 4.0
	for k in 10:
		var rad := h * (0.05 + 0.06 * k)
		draw_circle(sun, rad, Color(1.0, 0.86, 0.6, 0.06))
	draw_circle(sun, h * 0.045, Color("#fff1c9"))
	# Soft clouds.
	for k in 6:
		var cx := fposmod(w * (0.15 + 0.19 * k) + _t * (6.0 + k), w * 1.3) - w * 0.15
		var cy := h * (0.14 + 0.05 * (k % 3))
		for j in 5:
			draw_circle(Vector2(cx + j * h * 0.045, cy + sin(j * 1.7 + k) * h * 0.01), h * (0.03 + 0.012 * (j % 2)),
					Color(1.0, 0.85, 0.78, 0.13))
	var layers := [
		[0.50, Color("#8c7aa6"), 0.05, 1.3, 0.2],
		[0.56, Color("#6d7f9a"), 0.06, 2.1, 0.35],
		[0.63, Color("#577556"), 0.07, 3.0, 0.55],
		[0.72, Color("#45673a"), 0.08, 4.4, 0.75],
		[0.84, Color("#33502b"), 0.07, 6.0, 1.0],
	]
	var li := 0
	for L in layers:
		var base := float(L[0]) * h
		var col: Color = L[1]
		var amp := float(L[2]) * h
		var freq := float(L[3])
		var depth := float(L[4])
		var shift := (_mouse.x * parallax_px * 2.0 + (ph - 0.5) * 40.0) * depth
		var pts := PackedVector2Array()
		var steps := 64
		for s in steps + 1:
			var x := w * float(s) / steps
			var u := (x + shift) / w
			var y := base - amp * (0.55 * sin(u * freq * TAU * 0.5 + li * 1.3) + 0.3 * sin(u * freq * TAU * 1.1 + li) + 0.15 * sin(u * 23.0 + li * 2.0))
			pts.append(Vector2(x, y + _mouse.y * parallax_px * depth))
		pts.append(Vector2(w, h))
		pts.append(Vector2(0, h))
		draw_colored_polygon(pts, col)
		if li == 2:
			_draw_village(Vector2(w * 0.6 + shift, base - amp * 0.2), h)
		# Mist between layers.
		draw_rect(Rect2(0, base - amp * 0.2, w, amp * 0.9), Color(1.0, 0.88, 0.75, 0.08 * (1.0 - depth)))
		li += 1


func _draw_village(at: Vector2, h: float) -> void:
	var s := h * 0.018
	var houses := [[-6.0, 1.0], [-3.5, 1.3], [-1.0, 1.1], [1.4, 1.6], [4.0, 1.0], [6.2, 1.2]]
	for hs in houses:
		var x := at.x + float(hs[0]) * s * 1.6
		var k := float(hs[1])
		var bw := s * 1.6 * k
		var bh := s * 1.1 * k
		var y := at.y + s * 0.6
		draw_rect(Rect2(x - bw * 0.5, y - bh, bw, bh), Color("#3f3a3c"))
		draw_colored_polygon(PackedVector2Array([Vector2(x - bw * 0.62, y - bh), Vector2(x + bw * 0.62, y - bh),
				Vector2(x, y - bh - bh * 0.8)]), Color("#5b3a33"))
		draw_rect(Rect2(x - s * 0.18, y - bh * 0.6, s * 0.3, s * 0.3), Color(1.0, 0.8, 0.45, 0.9))
	# Chapel tower.
	var tx := at.x + s * 9.5
	draw_rect(Rect2(tx - s * 0.6, at.y - s * 3.6, s * 1.2, s * 4.2), Color("#4a4245"))
	draw_colored_polygon(PackedVector2Array([Vector2(tx - s * 0.8, at.y - s * 3.6), Vector2(tx + s * 0.8, at.y - s * 3.6),
			Vector2(tx, at.y - s * 5.4)]), Color("#5b3a33"))


func _gradient(stops: Array, u: float) -> Color:
	var n := stops.size() - 1
	var x := clampf(u, 0.0, 1.0) * n
	var i := mini(int(x), n - 1)
	return (stops[i] as Color).lerp(stops[i + 1], x - i)


func _draw_shades(r: Rect2) -> void:
	_ensure_shade_textures()
	if left_shade > 0.0:
		draw_texture_rect(_left_tex, Rect2(0, 0, r.size.x * 0.62, r.size.y), false)
	if bottom_shade > 0.0:
		draw_texture_rect(_bottom_tex, Rect2(0, r.size.y * 0.45, r.size.x, r.size.y * 0.55 + 1), false)
	draw_texture_rect(_vignette_tex, r, false)


## Smooth gradient overlays (drawn as textures: stacked rectangles band).
func _ensure_shade_textures() -> void:
	if _vignette_tex != null:
		return
	var shade := Color(0.1, 0.05, 0.02)
	_left_tex = _ramp(shade, left_shade, 1.6, true, false)
	_bottom_tex = _ramp(Color(0.08, 0.04, 0.01), bottom_shade, 1.5, false, true)
	var g := Gradient.new()
	g.set_color(0, Color(0.05, 0.02, 0.0, 0.0))
	g.set_color(1, Color(0.05, 0.02, 0.0, 0.42))
	g.add_point(0.62, Color(0.05, 0.02, 0.0, 0.0))
	var v := GradientTexture2D.new()
	v.gradient = g
	v.fill = GradientTexture2D.FILL_RADIAL
	v.fill_from = Vector2(0.5, 0.5)
	v.fill_to = Vector2(1.08, 1.08)
	v.width = 512
	v.height = 288
	_vignette_tex = v


## A 1D ramp: alpha `strength` at the start fading to 0 (or 0 -> strength when
## `rising`), shaped by `power`.
static func _ramp(c: Color, strength: float, power: float, horizontal: bool, rising: bool) -> GradientTexture2D:
	var g := Gradient.new()
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	for i in 17:
		var u := float(i) / 16.0
		var a := strength * pow(u if rising else 1.0 - u, power)
		offsets.append(u)
		colors.append(Color(c.r, c.g, c.b, a))
	g.offsets = offsets
	g.colors = colors
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill_from = Vector2.ZERO
	t.fill_to = Vector2(1, 0) if horizontal else Vector2(0, 1)
	t.width = 256 if horizontal else 4
	t.height = 4 if horizontal else 256
	return t


func _add_motes() -> void:
	_particles = CPUParticles2D.new()
	_particles.amount = 46
	_particles.lifetime = 9.0
	_particles.preprocess = 9.0
	_particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_particles.direction = Vector2(0.3, -1)
	_particles.spread = 40.0
	_particles.gravity = Vector2(0, -4)
	_particles.initial_velocity_min = 4.0
	_particles.initial_velocity_max = 14.0
	_particles.scale_amount_min = 1.2
	_particles.scale_amount_max = 3.2
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.85, 0.5, 0.0))
	grad.set_color(1, Color(1.0, 0.85, 0.5, 0.0))
	grad.add_point(0.25, Color(1.0, 0.88, 0.55, 0.75))
	grad.add_point(0.75, Color(1.0, 0.8, 0.45, 0.5))
	_particles.color_ramp = grad
	_particles.texture = _dot_texture()
	add_child(_particles)


static func _dot_texture() -> Texture2D:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			var d := Vector2(x - 7.5, y - 7.5).length() / 7.5
			img.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - d, 0.0, 1.0) ** 2))
	return ImageTexture.create_from_image(img)
