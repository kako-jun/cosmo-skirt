extends RefCounted
## Cosmo Skirt — the placeholder SF tools (Issue #9). Four tools every hand
## can pick from; they have no function yet beyond "used" (main.gd reports
## it). Each has a working name and a line-art icon (1.8 px single-colour
## stroke over a thin dark under-stroke, no frame, no text — same style as
## the meters and the cheat-sheet).

const COUNT := 4
const NAMES := ["光刃", "引力輪", "反射鏡", "噴射筒"]
const INK := Color(0.93, 0.95, 1.0, 0.95)
const SHADE := Color(0.0, 0.0, 0.04, 0.7)


static func tool_name(idx: int) -> String:
	return NAMES[clampi(idx, 0, COUNT - 1)]


## Draw tool `idx` centred on `c`, `s` UI units from the centre to the
## edge of the icon, on the canvas item `ci` (call from its draw pass).
static func draw_icon(ci: CanvasItem, idx: int, c: Vector2, s: float,
		col: Color = INK, alpha: float = 1.0, lw: float = 1.8) -> void:
	var ink := Color(col, col.a * alpha)
	var shade := Color(SHADE, SHADE.a * alpha)
	match clampi(idx, 0, COUNT - 1):
		0:  # Light blade: a diagonal blade, a cross guard, a short grip.
			_seg(ci, c, s, Vector2(-0.1, 0.1), Vector2(0.85, -0.85), ink, shade, lw)
			_seg(ci, c, s, Vector2(-0.7, 0.1), Vector2(-0.1, 0.7), ink, shade, lw)
			_seg(ci, c, s, Vector2(-0.4, 0.4), Vector2(-0.85, 0.85), ink, shade, lw)
		1:  # Gravity ring: two rings and a tick at the top.
			_poly(ci, _circle(c, s * 0.85), ink, shade, lw)
			_poly(ci, _circle(c, s * 0.38), ink, shade, lw)
			_seg(ci, c, s, Vector2(0.0, -0.85), Vector2(0.0, -1.1), ink, shade, lw)
		2:  # Reflector: a diamond with a glint.
			var d := PackedVector2Array([c + Vector2(0, -0.95) * s, c + Vector2(0.7, 0) * s,
				c + Vector2(0, 0.95) * s, c + Vector2(-0.7, 0) * s, c + Vector2(0, -0.95) * s])
			_poly(ci, d, ink, shade, lw)
			_seg(ci, c, s, Vector2(-0.22, -0.1), Vector2(0.1, -0.5), ink, shade, lw)
		3:  # Thruster tube: a short tube and three flame strokes.
			var t := PackedVector2Array([c + Vector2(-0.9, -0.32) * s, c + Vector2(0.25, -0.32) * s,
				c + Vector2(0.25, 0.32) * s, c + Vector2(-0.9, 0.32) * s, c + Vector2(-0.9, -0.32) * s])
			_poly(ci, t, ink, shade, lw)
			_seg(ci, c, s, Vector2(0.45, -0.22), Vector2(0.95, -0.4), ink, shade, lw)
			_seg(ci, c, s, Vector2(0.45, 0.0), Vector2(1.05, 0.0), ink, shade, lw)
			_seg(ci, c, s, Vector2(0.45, 0.22), Vector2(0.95, 0.4), ink, shade, lw)


static func _seg(ci: CanvasItem, c: Vector2, s: float, a: Vector2, b: Vector2,
		ink: Color, shade: Color, lw: float) -> void:
	ci.draw_line(c + a * s, c + b * s, shade, lw + 2.6, true)
	ci.draw_line(c + a * s, c + b * s, ink, lw, true)


static func _poly(ci: CanvasItem, pts: PackedVector2Array, ink: Color, shade: Color, lw: float) -> void:
	ci.draw_polyline(pts, shade, lw + 2.6, true)
	ci.draw_polyline(pts, ink, lw, true)


static func _circle(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 33:
		var a := TAU * i / 32.0
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts
