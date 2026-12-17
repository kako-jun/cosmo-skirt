extends Control
## Cosmo Skirt — HUD drawn layer (Issue #3).
##
## Everything here is custom-drawn in one Control so the whole HUD is
## a handful of line/text calls, refreshed at 10 Hz by hud.gd:
##   - top edge:    a long horizontal direction tape (compass grammar)
##   - right edge:  a vertical direction tape (aviation altitude-tape
##                  grammar), centred on the right edge
##   - top-right:   a radar-style minimap (inner side up)
##   - top-left:    the settings gear (settings_ui.gd), meters below it
##   - left edge:   air / potato-gas meter bars (the numeric labels
##                  live in hud.gd, the bars are drawn here)
##
## World frame (matches sky.gdshader's inner_direction and the fill
## light in main.gd): inner = -Z (the star side), outer = +Z,
## along-the-hem = +/-X, band normal ("up" off the hem plane) = +Y.
## Azimuth 0 = facing inner, 90 = along-hem +X, 180 = outer.

const MAP_SIZE := 150.0
const MAP_SIZE_COMPACT := 96.0  # Short landscape screens (see layout_rects).
const MAP_SIZE_NARROW := 112.0  # Portrait phones (width under 480).
const TEXT_W := 250.0  # Status text column (hud.gd): width, and height of mode + 2 lines.
const TEXT_H := 82.0
const HAND_BAND_H := 64.0  # Bottom band (UI units): the two hand-tool icons.
const HAND_SLOT := 56.0  # Square tap area of one hand's icon, inside the band.
const HAND_SLOT_MARGIN := 10.0  # From the safe edge to the slot.
const RING_R := 90.0  # Ring command: icon centre to item centres.
const RING_STEP_DEG := 32.0  # Angle between items, from straight up toward the screen centre.
const RING_ITEM_R := 22.0  # Drawn radius of one ring item.
const RING_HIT_R := 30.0  # A finger within this of an item centre picks it.
const GEAR_SIZE := 52.0  # Settings gear tap area, UI units (settings_ui.gd).
const GEAR_MARGIN := 8.0
const GEAR_TOP := 6.0
const MAP_RANGE := 48.0  # Metres from the player to the minimap rim.
const METER_COL_W := 22.0
const METER_GAP := 8.0
const METER_W := METER_COL_W * 2.0 + METER_GAP
const METER_BAR_W := 10.0
const METER_BAR_H := 96.0
const ROCK_DRAW_R := 7.0  # Display radius of the home rock on the map.

var view_forward := Vector3(0, 0, -1)
var player_pos := Vector3.ZERO
var rock_pos := Vector3.ZERO
var rock_gravity_r := 13.0
var debris_pos: Array[Vector3] = []
var air := 0.0
var gas := 0.0
var _air_d := 0.0  # Smoothed copies the meters actually draw.
var _gas_d := 0.0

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
static func layout_rects(vp: Vector2, inset: Vector4 = Vector4.ZERO) -> Dictionary:
	# `inset` = safe-area inset (left, top, right, bottom): every block is
	# placed inside the safe rect, so a notch never covers the HUD.
	# Compact = a landscape screen with little height (phone on its side):
	# the minimap shrinks.
	var x0 := inset.x
	var y0 := inset.y
	var x1 := vp.x - inset.z
	var y1 := vp.y - inset.w
	var compact := vp.x > vp.y and vp.y < 480.0
	var gear := Rect2(x0 + GEAR_MARGIN, y0 + GEAR_TOP, GEAR_SIZE, GEAR_SIZE)
	var msize := MAP_SIZE_COMPACT if compact else (MAP_SIZE_NARROW if vp.x < 480.0 else MAP_SIZE)
	var minimap := Rect2(x1 - 16.0 - msize, y0 + 6.0, msize, msize)
	# The bottom band holds the two hand-tool icons (left hand at the left
	# end, right hand at the right end); no other block enters it.
	var band := Rect2(x0, y1 - HAND_BAND_H, x1 - x0, HAND_BAND_H)
	var slot_y := band.position.y + (HAND_BAND_H - HAND_SLOT) * 0.5
	var hand_l := Rect2(x0 + HAND_SLOT_MARGIN, slot_y, HAND_SLOT, HAND_SLOT)
	var hand_r := Rect2(x1 - HAND_SLOT_MARGIN - HAND_SLOT, slot_y, HAND_SLOT, HAND_SLOT)
	# The top tape sits in the strip between the gear and the minimap,
	# centred on the screen when it fits there.
	var strip_l := gear.end.x + 10.0
	var strip_r := minimap.position.x - 10.0
	var htape_w := clampf(vp.x - 340.0, 150.0, 620.0)
	htape_w = minf(htape_w, strip_r - strip_l)
	var htape_x := clampf((x0 + x1 - htape_w) * 0.5, strip_l, strip_r - htape_w)
	var htape := Rect2(htape_x, y0 + 6.0, htape_w, 40.0)
	# The vertical tape is centred on the right edge, below the minimap and
	# above the band.
	var vtape_h := (110.0 if compact else clampf(vp.y * 0.38, 150.0, 280.0))
	var vtape_y := maxf((y0 + y1 - vtape_h) * 0.5, minimap.end.y + 8.0)
	vtape_y = minf(vtape_y, band.position.y - 8.0 - vtape_h)
	var vtape := Rect2(x1 - 54.0, vtape_y, 44.0, vtape_h)
	# Top-left under the gear, left of the text column.
	var meters := Rect2(x0 + 16.0, gear.end.y + 8.0, METER_W, METER_BAR_H + 30.0)
	# The status text column sits right of the meters, level with them; where
	# the minimap reaches over it (narrow portrait) it moves below the minimap.
	var text := Rect2(meters.end.x + 14.0, meters.position.y, TEXT_W, TEXT_H)
	if text.end.x + 10.0 > minimap.position.x:
		text.position.y = maxf(text.position.y, minimap.end.y + 8.0)
	return {"gear": gear, "htape": htape, "vtape": vtape, "minimap": minimap,
		"meters": meters, "text": text, "band": band, "hand_l": hand_l, "hand_r": hand_r,
		"ring_l": ring_rect(hand_l, true), "ring_r": ring_rect(hand_r, false)}


## Centres of the four ring-command items around a hand icon `slot`: on a
## circle of RING_R, the first straight above the icon, the rest fanning
## toward the screen centre (right of the icon for the left hand, left of it
## for the right hand) down to just below the icon's own height.
static func ring_item_centers(slot: Rect2, left_hand: bool, count: int = 4) -> PackedVector2Array:
	var c := slot.get_center()
	var sgn := 1.0 if left_hand else -1.0
	var out := PackedVector2Array()
	for i in count:
		var a := deg_to_rad(RING_STEP_DEG * float(i))
		out.append(c + Vector2(sgn * sin(a), -cos(a)) * RING_R)
	return out


## Everything the open ring covers: the icon and all items. It overlaps the
## cheat-sheet, the tapes and the text only while the ring is open.
static func ring_rect(slot: Rect2, left_hand: bool) -> Rect2:
	var r := slot
	for p in ring_item_centers(slot, left_hand):
		r = r.merge(Rect2(p - Vector2.ONE * RING_ITEM_R, Vector2.ONE * RING_ITEM_R * 2.0))
	return r


## Index of the ring item under `p`, or -1.
static func ring_pick(centers: PackedVector2Array, p: Vector2) -> int:
	var best := -1
	var best_d := RING_HIT_R
	for i in centers.size():
		var d := centers[i].distance_to(p)
		if d <= best_d:
			best_d = d
			best = i
	return best


## Safe-area inset (left, top, right, bottom) in viewport units from the
## display's safe area (notch, status bar, rounded corners). Zero when the
## platform reports nothing usable (Web usually returns an empty/zero rect).
static func safe_inset(vp: Vector2) -> Vector4:
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var win := Vector2(DisplayServer.window_get_size())
	if safe.size.x <= 0.0 or safe.size.y <= 0.0 or win.x <= 0.0 or win.y <= 0.0:
		return Vector4.ZERO
	if safe.end.x > win.x + 1.0 or safe.end.y > win.y + 1.0:
		return Vector4.ZERO  # The safe area must lie inside the window.
	var s := Vector2(vp.x / win.x, vp.y / win.y)
	var l := maxf(safe.position.x, 0.0) * s.x
	var t := maxf(safe.position.y, 0.0) * s.y
	var r := maxf(win.x - safe.end.x, 0.0) * s.x
	var b := maxf(win.y - safe.end.y, 0.0) * s.y
	if l + r >= vp.x * 0.5 or t + b >= vp.y * 0.5:
		return Vector4.ZERO  # Implausible rect: ignore it.
	return Vector4(l, t, r, b)


func _process(delta: float) -> void:
	# Ease the shown amounts toward the real ones (no sudden jumps).
	# Non-finite targets are ignored so one bad value cannot freeze the bars.
	var w := 1.0 - exp(-4.0 * delta)
	var ta := clampf(air, 0.0, 100.0) if is_finite(air) else _air_d
	var tg := clampf(gas, 0.0, 100.0) if is_finite(gas) else _gas_d
	if not is_finite(_air_d):
		_air_d = 0.0
	if not is_finite(_gas_d):
		_gas_d = 0.0
	if absf(ta - _air_d) > 0.01 or absf(tg - _gas_d) > 0.01:
		_air_d = lerpf(_air_d, ta, w)
		_gas_d = lerpf(_gas_d, tg, w)
		queue_redraw()
	elif _air_d != ta or _gas_d != tg:
		_air_d = ta  # Close enough: snap to the target and stop.
		_gas_d = tg
		queue_redraw()


func _draw() -> void:
	var vp := size
	if vp.x < 10.0 or vp.y < 10.0:
		return
	var rects := layout_rects(vp, safe_inset(vp))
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
	# Centre caret + the current-elevation index line (aviation-style:
	# the scale scrolls behind this fixed centre mark).
	var caret := PackedVector2Array([
		Vector2(r.end.x - 1.0, cy - 5.0), Vector2(r.end.x - 1.0, cy + 5.0),
		Vector2(r.end.x - 8.0, cy)])
	draw_colored_polygon(caret, COL_PLAYER)
	draw_line(Vector2(r.position.x + 12.0, cy), Vector2(r.end.x - 8.0, cy),
		Color(COL_PLAYER, 0.35), 1.0)


# ---------------------------------------------------------------------------
# Minimap (top-right, inner side up)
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
# Meter bars (top-left, fixed): two vertical bars, no words or numbers;
# a small icon under each bar says which one it is.
# ---------------------------------------------------------------------------

func _draw_meters(r: Rect2, _font: Font) -> void:
	_meter(r.position, _air_d, COL_AIR, true)
	_meter(r.position + Vector2(METER_COL_W + METER_GAP, 0.0), _gas_d, COL_GAS, false)


func _meter(pos: Vector2, value: float, col: Color, is_air: bool) -> void:
	var cx := pos.x + METER_COL_W * 0.5
	var bottom := pos.y + METER_BAR_H
	var h := METER_BAR_H * clampf(value, 0.0, 100.0) / 100.0
	# No frame or background box: the fill shows the amount (a thin dark
	# halo keeps it readable), and a baseline under it marks where it starts.
	if h >= 0.5:
		var fill := Rect2(cx - METER_BAR_W * 0.5, bottom - h, METER_BAR_W, h)
		draw_rect(Rect2(fill.position - Vector2(1, 1), fill.size + Vector2(2, 2)),
			Color(0.0, 0.0, 0.04, 0.55))
		draw_rect(fill, col)
	draw_line(Vector2(pos.x, bottom + 0.5), Vector2(pos.x + METER_COL_W, bottom + 0.5),
		COL_EDGE, 1.0)
	# One short tick at the very top marks the full length (no frame).
	var tx := cx + METER_BAR_W * 0.5 + 2.0
	draw_line(Vector2(tx, pos.y + 0.5), Vector2(tx + 4.0, pos.y + 0.5), Color(0.0, 0.0, 0.04, 0.7), 3.0)
	draw_line(Vector2(tx, pos.y + 0.5), Vector2(tx + 4.0, pos.y + 0.5), COL_TEXT, 1.2)
	var ic := Vector2(cx, bottom + 17.0)
	if is_air:
		_icon_air(ic, col)
	else:
		_icon_potato(ic, col)


func _outlined(pts: PackedVector2Array, col: Color) -> void:
	draw_polyline(pts, Color(0.0, 0.0, 0.04, 0.7), 4.0)
	draw_polyline(pts, col, 1.8)


## Air = a bubble: a circle with a small glint.
func _icon_air(c: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var a := TAU * i / 24.0
		pts.append(c + Vector2(cos(a), sin(a)) * 9.5)
	_outlined(pts, col)
	# Glint arc (thicker) plus a small bubble beside it, so it still reads
	# as a bubble when the icon is shown small.
	var g := PackedVector2Array()
	for i in 5:
		var a := deg_to_rad(190.0 + 45.0 * i)
		g.append(c + Vector2(cos(a), sin(a)) * 5.8)
	draw_polyline(g, Color(0.0, 0.0, 0.04, 0.7), 4.5)
	draw_polyline(g, col, 2.6)
	var sb := PackedVector2Array()
	for i in 13:
		var a2 := TAU * i / 12.0
		sb.append(c + Vector2(6.0, -9.5) + Vector2(cos(a2), sin(a2)) * 2.6)
	_outlined(sb, col)


## Potato gas = a lumpy potato with two eyes and three short wisps of gas rising from it.
func _icon_potato(c: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var a := TAU * i / 24.0
		var rr := 1.0 + 0.12 * sin(a * 3.0 + 0.8)
		pts.append(c + Vector2(cos(a) * 10.5, sin(a) * 7.5) * rr)
	_outlined(pts, col)
	for e in [Vector2(-3.5, -1.5), Vector2(3.0, 1.5)]:
		draw_circle(c + e, 1.4, col)
	for dx in [-5.0, 0.0, 5.0]:
		var w := PackedVector2Array([c + Vector2(dx, -9.5), c + Vector2(dx + 1.8, -12.0),
			c + Vector2(dx - 1.0, -14.5)])
		_outlined(w, col)
