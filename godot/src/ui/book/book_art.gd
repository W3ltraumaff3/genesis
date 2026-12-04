class_name BookArt
extends RefCounted
## Art for the finale and the book (docs/specs/ui.md §12): card art from
## res://assets/art/cards/<id>.png by a list of candidate ids (great_work,
## book_of_the_valley are made in GPU queue item C1), and a painted
## fallback while a file is missing.


## The first card art that exists among `ids`, else null.
static func card(ids: Array) -> Texture2D:
	for id in ids:
		var t := UiIcons.card_art(str(id))
		if t != null:
			return t
	return null


## A picture for a page: the card art (cropped to fill) or a painted plate.
static func plate(ids: Array, min_size: Vector2, glyph: String = "scroll") -> Control:
	var t := card(ids)
	if t != null:
		var r := TextureRect.new()
		r.texture = t
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		r.custom_minimum_size = min_size
		r.clip_contents = true
		r.name = "Art"
		r.set_meta("art", true)
		return r
	return Painted.new().setup(min_size, glyph)


## Parchment plate with a warm gradient, a gold frame and a glyph.
class Painted extends Control:
	var glyph := "scroll"
	var _tex: Texture2D

	func setup(min_size: Vector2, glyph_name: String) -> Painted:
		custom_minimum_size = min_size
		glyph = glyph_name
		name = "Art"
		set_meta("art", false)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		return self

	func _ready() -> void:
		_tex = UiIcons.glyph(glyph if UiIcons.has_glyph(glyph) else "scroll", 128)
		resized.connect(queue_redraw)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var top := Color("#e9c98a")
		var bottom := Color("#b9824a")
		var steps := 24
		for i in steps:
			var y0 := r.size.y * float(i) / steps
			draw_rect(Rect2(0, y0, r.size.x, r.size.y / steps + 1.0), top.lerp(bottom, float(i) / (steps - 1)))
		# Distant hills.
		var hills := PackedVector2Array()
		hills.append(Vector2(0, r.size.y))
		for i in 13:
			var x := r.size.x * i / 12.0
			hills.append(Vector2(x, r.size.y * (0.68 + 0.08 * sin(i * 1.7))))
		hills.append(Vector2(r.size.x, r.size.y))
		draw_colored_polygon(hills, Color("#7a5a32", 0.55))
		draw_rect(r.grow(-6), Color(UiTokens.GOLD, 0.9), false, 2.0)
		if _tex != null:
			var s := minf(r.size.x, r.size.y) * 0.42
			draw_texture_rect(_tex, Rect2(r.get_center() - Vector2(s, s) * 0.5, Vector2(s, s)), false, Color(1, 1, 1, 0.85))
