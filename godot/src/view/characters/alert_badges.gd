class_name AlertBadges
extends RefCounted
## Small UI badges drawn above villagers who need attention: a parchment
## disc with a coloured ring, a dark outline and a simple pictogram (sick:
## red cross, hungry: bowl, leaving: open door with an arrow, homeless: roof
## outline with a red exclamation mark). Painted procedurally once and cached.

const SIZE := 128
const KINDS: Array[String] = ["healer", "food", "leaving", "cottage"]
const RING := {"healer": Color("#c83a32"), "food": Color("#d98a2b"), "leaving": Color("#7a5aa0"), "cottage": Color("#3f6fb0")}
const PARCHMENT := Color("#f6e7c4")
const INK := Color("#3a2616")
const RED := Color("#c8302a")

static var _cache: Dictionary = {}


static func texture(kind: String) -> Texture2D:
	if not _cache.has(kind):
		_cache[kind] = ImageTexture.create_from_image(paint(kind))
	return _cache[kind]


static func paint(kind: String) -> Image:
	var img := Image.create(SIZE, SIZE, true, Image.FORMAT_RGBA8)
	var ring: Color = RING.get(kind, Color("#888888"))
	var c := Vector2(SIZE, SIZE) * 0.5
	for y in SIZE:
		for x in SIZE:
			var p := Vector2(x + 0.5, y + 0.5)
			var r := p.distance_to(c)
			var col := Color(0, 0, 0, 0)
			col = _over(col, INK, _cov(r - 62.0))
			col = _over(col, ring, _cov(r - 58.5))
			col = _over(col, PARCHMENT, _cov(r - 49.0))
			var q := p - c   # pictogram space, y down
			var ink := _picto(kind, q)
			col = _over(col, ink[0], ink[1])
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return img


## [colour, coverage] of the pictogram at q (pixels from the centre).
static func _picto(kind: String, q: Vector2) -> Array:
	match kind:
		"healer":
			var d := minf(_box(q, Vector2(9, 27), 3.0), _box(q, Vector2(27, 9), 3.0))
			return [RED, _cov(d)]
		"food":
			# Bowl: lower half disc with a rim, three wisps of steam.
			var bowl := maxf(q.distance_to(Vector2(0, 2)) - 27.0, -(q.y - 4.0))
			var rim := _seg(q, Vector2(-30, 4), Vector2(30, 4), 3.5)
			var steam := INF
			for i in 3:
				var x := -12.0 + 12.0 * i
				steam = minf(steam, _seg(q, Vector2(x, -8), Vector2(x + 4, -16), 2.6))
				steam = minf(steam, _seg(q, Vector2(x + 4, -16), Vector2(x, -24), 2.6))
			return [INK, _cov(minf(minf(bowl, rim), steam))]
		"leaving":
			# Open door frame with an arrow walking out of it.
			var frame := minf(minf(_seg(q, Vector2(-26, 26), Vector2(-26, -26), 3.2), _seg(q, Vector2(-26, -26), Vector2(4, -26), 3.2)),
				_seg(q, Vector2(4, -26), Vector2(4, -6), 3.2))
			frame = minf(frame, _seg(q, Vector2(-26, 26), Vector2(4, 26), 3.2))
			var arrow := minf(_seg(q, Vector2(-10, 6), Vector2(28, 6), 4.0),
				minf(_seg(q, Vector2(28, 6), Vector2(16, -6), 4.0), _seg(q, Vector2(28, 6), Vector2(16, 18), 4.0)))
			var c_arrow := _cov(arrow)
			if c_arrow > 0.0:
				return [RING["leaving"], maxf(c_arrow, 0.0)]
			return [INK, _cov(frame)]
		"cottage":
			# Roof and walls in outline, a red exclamation mark beside them.
			var roof := minf(_seg(q, Vector2(-30, -2), Vector2(-8, -24), 3.4), _seg(q, Vector2(-8, -24), Vector2(14, -2), 3.4))
			var walls := minf(minf(_seg(q, Vector2(-24, -4), Vector2(-24, 24), 3.2), _seg(q, Vector2(8, -4), Vector2(8, 24), 3.2)),
				_seg(q, Vector2(-24, 24), Vector2(8, 24), 3.2))
			var bang := minf(_seg(q, Vector2(26, -22), Vector2(26, 8), 4.2), q.distance_to(Vector2(26, 20)) - 4.6)
			var cb := _cov(bang)
			if cb > 0.0:
				return [RED, cb]
			return [INK, _cov(minf(roof, walls))]
	return [INK, 0.0]


static func _cov(d: float) -> float:
	return clampf(0.5 - d, 0.0, 1.0)


static func _seg(p: Vector2, a: Vector2, b: Vector2, w: float) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return p.distance_to(a + ab * t) - w


static func _box(p: Vector2, half: Vector2, r: float) -> float:
	var d := p.abs() - half + Vector2(r, r)
	return Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length() + minf(maxf(d.x, d.y), 0.0) - r


static func _over(dst: Color, src: Color, a: float) -> Color:
	if a <= 0.0:
		return dst
	var out_a := a + dst.a * (1.0 - a)
	var rgb := (Color(src.r, src.g, src.b) * a + Color(dst.r, dst.g, dst.b) * dst.a * (1.0 - a)) / maxf(out_a, 1e-6)
	return Color(rgb.r, rgb.g, rgb.b, out_a)
