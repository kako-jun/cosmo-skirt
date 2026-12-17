extends Control
## Cosmo Skirt — HUD drawn layer (Issue #3).
##
## Everything here is custom-drawn in one Control so the whole HUD is
## a handful of line/text calls, refreshed at 10 Hz by hud.gd:
##   - top edge:    a long horizontal direction tape (compass grammar)
##   - right edge:  a vertical direction tape (aviation altitude-tape
##                  grammar), centred on the right edge
##   - bottom-left: a radar-style minimap (inner side up)
##   - left edge:   air / potato-gas meter bars (the numeric labels
##                  live in hud.gd, the bars are drawn here)
##
## World frame (matches sky.gdshader's inner_direction and the fill
## light in main.gd): inner = -Z (the star side), outer = +Z,
## along-the-hem = +/-X, band normal ("up" off the hem plane) = +Y.
## Azimuth 0 = facing inner, 90 = along-hem +X, 180 = outer.

const MAP_SIZE := 150.0
const MAP_SIZE_COMPACT := 96.0  # Short landscape screens (see layout_rects).
const MAP_RANGE := 48.0  # Metres from the player to the minimap rim.
const ROCK_DRAW_R := 7.0  # Display radius of the home rock on the map.

var view_forward := Vector3(0, 0, -1)
var player_pos := Vector3.ZERO
var rock_pos := Vector3.ZERO
var rock_gravity_r := 13.0
var debris_pos: Array[Vector3] = []
var air := 0.0
var gas := 0.0

var _azimuth := 0.0  # Smoothed, degrees (see header for the frame).
var _elevation := 0.0  # Smoothed, degrees above the hem plane.
var _primed := false  # First set_view snaps instead of gliding in.

# Muted cosmic palette: deep indigo panels, kinari text, cyan for the
# inner (star) side, a dull vermillion for the outer side.
const COL_EDGE := Color(0.55, 0.65, 0.88, 0.45)
const COL_TEXT := Color(0.88, 0.90, 0.96, 0.95)
const COL_DIM := Color(0.62, 0.68, 0.82, 0.8)
const COL_INNER := Color(0.45, 0.85, 0.95, 0.95)
const COL_OUTER := Color(0.95, 0.62, 0.45, 0.95)
const COL_AIR := Color(0.35, 0.80, 0.75, 0.9)
const COL_GAS := Color(0.90, 0.70, 0.35, 0.9)
const COL_ROCK := Color(0.52, 0.48, 0.55, 0.9)
const COL_DEBRIS := Color(0.60, 0.66, 0.78, 0.8)
const COL_PLAYER := Color(0.96, 0.93, 0.85, 1.0)


static func azimuth_of(fwd: Vector3) -> float:
	return wrapf(rad_to_deg(atan2(fwd.x, -fwd.z)), 0.0, 360.0)


static func elevation_of(fwd: Vector3) -> float:
	return rad_to_deg(asin(clampf(fwd.y, -1.0, 1.0)))


## Feed the current camera forward; azimuth/elevation are smoothed
## so the tapes glide instead of stepping at the refresh rate.
func set_view(fwd: Vector3) -> void:
	view_forward = fwd
	if not _primed:
		_primed = true
		# Azimuth is undefined for a straight up/down forward (and
		# atan2(0, -0) would snap it to 180); leave the default there.
		if Vector2(fwd.x, fwd.z).length() > 0.05:
			_azimuth = azimuth_of(fwd)
		_elevation = elevation_of(fwd)
		return
	if Vector2(fwd.x, fwd.z).length() > 0.05:
		_azimuth = _lerp_deg(_azimuth, azimuth_of(fwd), 0.45)
	_elevation = lerpf(_elevation, elevation_of(fwd), 0.45)


func _lerp_deg(a: float, b: float, w: float) -> float:
	var d := wrapf(b - a, -180.0, 180.0)
	return wrapf(a + d * w, 0.0, 360.0)


## The layout is a pure function of the viewport size so the harness
## can assert the elements never collide, in either orientation.
func layout_rects(vp: Vector2) -> Dictionary:
	# Compact = a landscape screen with little height (phone on its side):
	# the minimap shrinks and moves to the bottom-right, under the vertical
	# tape, so the left column (status + meters) keeps its room.
	var compact := vp.x > vp.y and vp.y < 480.0
	var htape_w := clampf(vp.x - 340.0, 220.0, 620.0)
	var htape := Rect2((vp.x - htape_w) * 0.5, 6.0, htape_w, 40.0)
	var vtape_h := (110.0 if compact else clampf(vp.y * 0.38, 150.0, 280.0))
	var vtape := Rect2(vp.x - 54.0, (vp.y - vtape_h) * 0.5, 44.0, vtape_h)
	var msize := MAP_SIZE_COMPACT if compact else MAP_SIZE
	var minimap := Rect2(16.0, vp.y - 16.0 - msize, msize, msize)
	if compact:
		minimap.position.x = vp.x - 16.0 - msize
	var meters := Rect2(16.0, 190.0, 240.0, 70.0)
	return {"htape": htape, "vtape": vtape, "minimap": minimap, "meters": meters}


func _draw() -> void:
	var vp := size
	if vp.x < 10.0 or vp.y < 10.0:
		return
	var rects := layout_rects(vp)
	var font := get_theme_default_font()
	_draw_htape(rects["htape"], font)
	_draw_vtape(rects["vtape"], font)
	_draw_minimap(rects["minimap"], font)
	_draw_meters(rects["meters"], font)


func _text(font: Font, pos: Vector2, s: String, px: int, col: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER,
		width: float = -1.0) -> void:
	draw_string(font, pos, s, align, width, px, col)


## Text with a thin dark outline, for the panel-less tapes that sit
## straight on the 3D view.
func _text_o(font: Font, pos: Vector2, s: String, px: int, col: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER,
		width: float = -1.0) -> void:
	draw_string_outline(font, pos, s, align, width, px, 3, Color(0.0, 0.0, 0.04, 0.7))
	draw_string(font, pos, s, align, width, px, col)


# ---------------------------------------------------------------------------
# Horizontal direction tape (top edge)
# ---------------------------------------------------------------------------

func _draw_htape(r: Rect2, font: Font) -> void:
	# No box: only the baseline the ticks stand on (bottom edge).
	draw_line(Vector2(r.position.x, r.end.y - 2.0), Vector2(r.end.x, r.end.y - 2.0),
		COL_DIM, 1.0)
	var cx := r.get_center().x
	var cy := r.get_center().y
	var ppd := r.size.x / 110.0  # +/-55 degrees visible.
	# Scrolling ticks: bearing a is where the world direction sits on
	# the tape; it slides opposite the view turn, compass-style.
	for step in range(-180, 180, 5):
		var a := float(step)
		var delta := wrapf(a - _azimuth, -180.0, 180.0)
		if absf(delta) > 55.0:
			continue
		var x := cx + delta * ppd
		var bearing := wrapf(a, 0.0, 360.0)
		var major := int(bearing) % 30 == 0
		var tick := 12.0 if major else (7.0 if int(bearing) % 15 == 0 else 4.0)
		draw_line(Vector2(x, r.end.y - 2.0), Vector2(x, r.end.y - 2.0 - tick),
			COL_DIM, 1.0)
		if major:
			var col := COL_TEXT
			if bearing == 0.0:
				col = COL_INNER
			elif bearing == 180.0:
				col = COL_OUTER
			_text_o(font, Vector2(x - 20.0, cy + 4.0), _cardinal_label(bearing), 16, col,
				HORIZONTAL_ALIGNMENT_CENTER, 40.0)
	# Centre caret: the direction you are actually facing.
	var caret := PackedVector2Array([
		Vector2(cx - 5.0, r.position.y + 1.0), Vector2(cx + 5.0, r.position.y + 1.0),
		Vector2(cx, r.position.y + 8.0)])
	draw_colored_polygon(caret, COL_PLAYER)
	draw_line(Vector2(cx, r.position.y + 8.0), Vector2(cx, r.end.y - 14.0),
		Color(COL_PLAYER, 0.35), 1.0)


func _cardinal_label(bearing: float) -> String:
	match int(bearing):
		0: return "内"
		90: return "裾"
		180: return "外"
		270: return "裾"
	return str(int(bearing))


# ---------------------------------------------------------------------------
# Vertical direction tape (right edge, vertically centred)
# ---------------------------------------------------------------------------

func _draw_vtape(r: Rect2, font: Font) -> void:
	# No box: only the baseline the ticks stand on (left edge).
	draw_line(Vector2(r.position.x + 2.0, r.position.y), Vector2(r.position.x + 2.0, r.end.y),
		COL_DIM, 1.0)
	var cy := r.get_center().y
	var ppx := r.size.y / 100.0  # +/-50 degrees visible.
	for step in range(-90, 91, 5):
		var a := float(step)
		var delta := a - _elevation
		if absf(delta) > 50.0:
			continue
		var y := cy - delta * ppx
		var major := int(a) % 30 == 0
		var tick := 10.0 if major else (6.0 if int(a) % 15 == 0 else 3.5)
		draw_line(Vector2(r.position.x + 2.0, y), Vector2(r.position.x + 2.0 + tick, y),
			COL_DIM, 1.0)
		if major:
			_text_o(font, Vector2(r.position.x + 13.0, y + 4.5), str(int(a)), 13,
				COL_DIM, HORIZONTAL_ALIGNMENT_LEFT, 22.0)
	_text_o(font, Vector2(r.position.x, r.position.y + 13.0), "上", 14, COL_DIM,
		HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	_text_o(font, Vector2(r.position.x, r.end.y - 4.0), "下", 14, COL_DIM,
		HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	# Centre caret + the current-elevation index line (aviation-style:
	# the scale scrolls behind this fixed centre mark).
	var caret := PackedVector2Array([
		Vector2(r.end.x - 1.0, cy - 5.0), Vector2(r.end.x - 1.0, cy + 5.0),
		Vector2(r.end.x - 8.0, cy)])
	draw_colored_polygon(caret, COL_PLAYER)
	draw_line(Vector2(r.position.x + 12.0, cy), Vector2(r.end.x - 8.0, cy),
		Color(COL_PLAYER, 0.35), 1.0)


# ---------------------------------------------------------------------------
# Minimap (bottom-left, inner side up)
# ---------------------------------------------------------------------------

func _draw_minimap(r: Rect2, font: Font) -> void:
	# No rectangle: the radar circle itself is the panel (its faint
	# disc keeps the markers readable over bright sky).
	var c := r.get_center()
	var rad := r.size.x * 0.5 - 6.0
	var scale := rad / MAP_RANGE
	draw_circle(c, rad, Color(0.02, 0.03, 0.08, 0.45))
	for frac in [0.333, 0.666, 1.0]:
		draw_arc(c, rad * frac, 0.0, TAU, 48, Color(COL_EDGE, 0.55 if frac == 1.0 else 0.30), 1.0)
	draw_line(c + Vector2(0, -rad), c + Vector2(0, rad), Color(COL_EDGE, 0.22), 1.0)
	draw_line(c + Vector2(-rad, 0), c + Vector2(rad, 0), Color(COL_EDGE, 0.22), 1.0)
	_text(font, Vector2(c.x - 12.0, c.y - rad + 13.0), "内", 14, COL_INNER,
		HORIZONTAL_ALIGNMENT_CENTER, 24.0)
	_text(font, Vector2(c.x - 12.0, c.y + rad - 3.0), "外", 14, COL_OUTER,
		HORIZONTAL_ALIGNMENT_CENTER, 24.0)

	# Home rock: filled disc + its gravity reach as a faint ring.
	# Map axes: +x = along-hem (+X), +y(down) = outer (+Z). Off-range
	# markers clamp to the rim (direction only), close enough in that
	# even the gravity ring stays inside the radar circle.
	var rock_mp := c + Vector2(rock_pos.x - player_pos.x, rock_pos.z - player_pos.z) * scale
	var rock_off := rock_mp - c
	var rock_clamp := rad - rock_gravity_r * scale
	if rock_off.length() > rock_clamp:
		rock_mp = c + rock_off.normalized() * rock_clamp
	draw_arc(rock_mp, rock_gravity_r * scale, 0.0, TAU, 40, Color(COL_INNER, 0.30), 1.0)
	draw_circle(rock_mp, ROCK_DRAW_R * scale, COL_ROCK)
	draw_arc(rock_mp, ROCK_DRAW_R * scale, 0.0, TAU, 32, COL_TEXT, 1.0)

	# Neighbour rocks (the debris field for now; real neighbours join
	# with the hem-band expansion, Issue #4). Same rim-clamp rule.
	for p in debris_pos:
		var rel := Vector2(p.x - player_pos.x, p.z - player_pos.z) * scale
		if rel.length() > rad - 3.0:
			rel = rel.normalized() * (rad - 3.0)
		draw_circle(c + rel, 2.2, COL_DEBRIS)

	# Player: a heading wedge at the centre.
	var hd := Vector2(view_forward.x, view_forward.z)
	if hd.length() < 0.05:
		hd = Vector2(0, -1)
	hd = hd.normalized()
	var perp := Vector2(-hd.y, hd.x)
	var tri := PackedVector2Array([
		c + hd * 8.0, c + perp * 4.5 - hd * 4.0, c - perp * 4.5 - hd * 4.0])
	draw_colored_polygon(tri, COL_PLAYER)
	draw_circle(c, 1.6, COL_PLAYER)


# ---------------------------------------------------------------------------
# Meter bars (left edge, under the text status block)
# ---------------------------------------------------------------------------

func _draw_meters(r: Rect2, font: Font) -> void:
	_meter(r.position + Vector2(0, 0), r.size.x, "空気", air, COL_AIR, font)
	_meter(r.position + Vector2(0, 38), r.size.x, "芋ガス", gas, COL_GAS, font)


func _meter(pos: Vector2, w: float, name: String, value: float, col: Color,
		font: Font) -> void:
	_text(font, pos + Vector2(0, 15), name, 16, COL_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 80.0)
	_text(font, pos + Vector2(0, 15), "%.0f / 100" % clampf(value, 0.0, 100.0), 16,
		COL_DIM, HORIZONTAL_ALIGNMENT_RIGHT, w)
	var bar := Rect2(pos + Vector2(0, 20), Vector2(w, 11))
	# No frame or background box: the fill shows the amount, and a thin
	# baseline flush with the fill's bottom edge marks the full length when
	# the meter is empty.
	var fill := Rect2(bar.position, Vector2(w * clampf(value, 0.0, 100.0) / 100.0, bar.size.y))
	if fill.size.x > 0.0:
		draw_rect(Rect2(bar.position + Vector2(-1, -1), fill.size + Vector2(2, 2)),
			Color(0.0, 0.0, 0.04, 0.55))
		draw_rect(fill, col)
	draw_line(Vector2(bar.position.x, bar.end.y - 0.5), Vector2(bar.end.x, bar.end.y - 0.5),
		COL_EDGE, 1.0)
