extends Control
## Cosmo Skirt — operation cheat-sheet (Issue #53): icons and a few short
## words only, no sentences. Key caps are line-art key tops, the mouse and
## the touch screen are small line glyphs (1.8 px single-colour strokes with
## a thin dark under-stroke, no boxes — same style as the meters). Anchored
## to the right, standing on the hand-tool band (HudView.HAND_BAND_H)
## at the bottom; rows grow upward. The layout is a pure
## function of the viewport so func_check.gd can assert it never overlaps
## other HUD parts.

const HudView := preload("res://hud_view.gd")

const FONT_PX := 15
const CAP_H := 22.0
const ROW_H := 28.0
const ICON_GAP := 5.0
const ITEM_GAP := 11.0
const MARGIN := 16.0
const BAND_GAP := 6.0  # Between the sheet and the bottom band.
const INK := Color(0.93, 0.95, 1.0, 0.95)
const SHADE := Color(0.0, 0.0, 0.04, 0.7)

## icon = "cap:<text>" | "mouse" | "touch_move" | "touch_look" | "touch_tool" | "touch_hold".
const ITEMS_KEYS := [
	["cap:WASD", "移動"], ["mouse", "向き"], ["cap:Space", "上昇"], ["cap:C", "下降"],
	["cap:Shift", "走"], ["cap:Q", "シフト"], ["cap:E", "コケ"],
	["cap:F", "芋"], ["cap:G", "星"], ["cap:V", "視点切替"], ["cap:Z R", "持替"],
]
## Shown only while the mouse is captured (the gear cannot be reached then).
const ITEM_ESC := ["cap:Esc", "解除"]
const ITEMS_TOUCH := [
	["touch_move", "移動"], ["touch_look", "視点"], ["touch_tool", "道具"], ["touch_hold", "持替"],
]

const FADE := 0.2  # Same crossfade time as the other HUD text (Issue #50).

## Requested state. The drawn state (`_shown_*`) follows it through a short
## fade out / swap / fade in, so the sheet never pops.
var touch := false:
	set(v):
		if touch != v:
			touch = v
			_request_swap()

## True while the pointer is locked to the game; layout checks force it on.
var esc := false:
	set(v):
		if esc != v:
			esc = v
			_request_swap()

var _shown_touch := false
var _shown_esc := false
var _tween: Tween


func _ready() -> void:
	_shown_touch = touch
	_shown_esc = esc


## What is drawn depends on the touch flag, and on esc only without touch.
static func _look(t: bool, e: bool) -> int:
	return 0 if t else (2 if e else 1)


func _request_swap() -> void:
	var same := _look(touch, esc) == _look(_shown_touch, _shown_esc)
	var running := _tween != null and _tween.is_running()
	if not is_visible_in_tree() or (same and not running):
		_shown_touch = touch
		_shown_esc = esc
		return
	if same:
		# The request went back to what is on screen mid-fade: just fade
		# back in from the current alpha, no extra blink.
		_tween.kill()
		_tween = create_tween()
		_tween.tween_property(self, "modulate:a", 1.0, FADE * 0.5)
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 0.0, FADE * 0.5)
	_tween.tween_callback(_apply_shown)
	_tween.tween_property(self, "modulate:a", 1.0, FADE * 0.5)


func _apply_shown() -> void:
	_shown_touch = touch
	_shown_esc = esc
	queue_redraw()


func _process(_delta: float) -> void:
	var cap := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if cap != esc:
		esc = cap


var _use_requested := false


func _items() -> Array:
	var t := touch if _use_requested else _shown_touch
	var e := esc if _use_requested else _shown_esc
	if t:
		return ITEMS_TOUCH
	return ITEMS_KEYS + [ITEM_ESC] if e else ITEMS_KEYS


func _icon_w(icon: String, font: Font) -> float:
	if icon.begins_with("cap:"):
		return font.get_string_size(icon.substr(4), HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 12.0
	if icon.begins_with("touch_"):
		return 30.0
	return 16.0


func _item_w(item: Array, font: Font) -> float:
	return _icon_w(item[0], font) + ICON_GAP \
		+ font.get_string_size(item[1], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x


func _rows(width: float, font: Font) -> Array:
	var rows: Array = []
	var cur: Array = []
	var cur_w := 0.0
	var items := _items()
	for i in items.size():
		var w := _item_w(items[i], font)
		if not cur.is_empty() and cur_w + ITEM_GAP + w > width:
			rows.append(cur)
			cur = []
			cur_w = 0.0
		cur_w += (ITEM_GAP if not cur.is_empty() else 0.0) + w
		cur.append(i)
	if not cur.is_empty():
		rows.append(cur)
	return rows


func _row_w(row: Array, font: Font) -> float:
	var w := 0.0
	var items := _items()
	for k in row.size():
		w += _item_w(items[row[k]], font) + (ITEM_GAP if k > 0 else 0.0)
	return w


## The sheet's plan for a viewport: `lr` = (left, right) bound of its strip,
## `rows`, and `top`. The strip is the full width inside the safe area; where
## that would reach the vertical tape or the meters (short screens, 2+ rows)
## the bound moves clear of them.
func _plan(vp: Vector2, inset: Vector4, font: Font) -> Dictionary:
	var lr := Vector2(inset.x + MARGIN, vp.x - inset.z - MARGIN)
	var bottom := vp.y - inset.w - HudView.HAND_BAND_H - BAND_GAP
	var blocks: Dictionary = HudView.layout_rects(vp, inset)
	var vtape: Rect2 = blocks["vtape"]
	var meters: Rect2 = blocks["meters"]
	for pass_i in 3:
		var rows := _rows(maxf(lr.y - lr.x, 120.0), font)
		var widest := 0.0
		for r in rows:
			widest = maxf(widest, _row_w(r, font))
		var rect := Rect2(lr.y - widest, bottom - ROW_H * rows.size(), widest, ROW_H * rows.size())
		var hit_v := rect.intersects(vtape)
		var hit_m := rect.grow(MARGIN * 0.5).intersects(meters)
		if pass_i == 2 or not (hit_v or hit_m):
			return {"lr": lr, "rows": rows, "top": rect.position.y, "rect": rect}
		if hit_v:
			lr.y = minf(lr.y, vtape.position.x - 10.0)
		if hit_m:
			lr.x = maxf(lr.x, meters.end.x + MARGIN * 0.5)
	return {}


## Bounding rect of the sheet for a viewport and its safe-area inset.
func layout(vp: Vector2, inset: Vector4 = Vector4.ZERO) -> Rect2:
	_use_requested = true
	var plan := _plan(vp, inset, get_theme_default_font())
	_use_requested = false
	return plan["rect"]


func _draw() -> void:
	var vp := size
	if vp.x < 10.0 or vp.y < 10.0:
		return
	var font := get_theme_default_font()
	var plan := _plan(vp, HudView.safe_inset(vp), font)
	var lr: Vector2 = plan["lr"]
	var rows: Array = plan["rows"]
	var top: float = plan["top"]
	var items := _items()
	for ri in rows.size():
		var row: Array = rows[ri]
		var x := lr.y - _row_w(row, font)
		var cy := top + ROW_H * ri + ROW_H * 0.5
		for idx in row:
			var item: Array = items[idx]
			var iw := _icon_w(item[0], font)
			_draw_icon(item[0], Vector2(x, cy), iw, font)
			var tx := x + iw + ICON_GAP
			var base := Vector2(tx, cy + FONT_PX * 0.36)
			draw_string_outline(font, base, item[1], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX, 5, SHADE)
			draw_string(font, base, item[1], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX, INK)
			x = tx + font.get_string_size(item[1], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x + ITEM_GAP


func _line(a: Vector2, b: Vector2) -> void:
	draw_line(a, b, SHADE, 4.4, true)
	draw_line(a, b, INK, 1.8, true)


func _rrect(r: Rect2, radius: float) -> void:
	# Rounded outline from lines and arcs (no filled box).
	var pts := PackedVector2Array()
	var corners := [
		[Vector2(r.end.x - radius, r.position.y + radius), -PI * 0.5],
		[Vector2(r.end.x - radius, r.end.y - radius), 0.0],
		[Vector2(r.position.x + radius, r.end.y - radius), PI * 0.5],
		[Vector2(r.position.x + radius, r.position.y + radius), PI],
	]
	for c in corners:
		for k in 5:
			var a: float = c[1] + (PI * 0.5) * float(k) / 4.0
			pts.append(c[0] + Vector2(cos(a), sin(a)) * radius)
	pts.append(pts[0])
	draw_polyline(pts, SHADE, 4.4, true)
	draw_polyline(pts, INK, 1.8, true)


func _draw_icon(icon: String, c: Vector2, w: float, font: Font) -> void:
	if icon.begins_with("cap:"):
		var cap := Rect2(c.x, c.y - CAP_H * 0.5, w, CAP_H)
		# A faint dark key top keeps the letters readable on a bright scene.
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(0.0, 0.0, 0.04, 0.5)
		fill.set_corner_radius_all(4)
		fill.anti_aliasing = true
		draw_style_box(fill, cap)
		_rrect(cap, 4.0)
		var p := Vector2(c.x, c.y + 4.5)
		draw_string_outline(font, p, icon.substr(4), HORIZONTAL_ALIGNMENT_CENTER, w, 13, 2, SHADE)
		draw_string(font, p, icon.substr(4), HORIZONTAL_ALIGNMENT_CENTER, w, 13, INK)
	elif icon == "mouse":
		_rrect(Rect2(c.x + 1.0, c.y - 10.0, 14.0, 20.0), 6.0)
		_line(Vector2(c.x + 8.0, c.y - 10.0), Vector2(c.x + 8.0, c.y - 2.0))
		_line(Vector2(c.x + 1.0, c.y - 2.0), Vector2(c.x + 15.0, c.y - 2.0))
	else:
		# Touch screen glyphs: move / look tint the touched half of the
		# screen; the tool glyph is untinted with two fingers and a long
		# downward stroke, so the three read as different shapes.
		var r := Rect2(c.x + 1.0, c.y - 11.0, 28.0, 22.0)
		var mid := c.x + 15.0
		if icon == "touch_move" or icon == "touch_look":
			var hx := r.position.x if icon == "touch_move" else mid
			draw_rect(Rect2(hx, r.position.y, 14.0, 22.0), Color(INK.r, INK.g, INK.b, 0.9))
		_rrect(r, 3.0)
		if icon == "touch_hold":
			# A held finger: a dot with a ring closing around it.
			draw_circle(Vector2(mid, c.y + 1.0), 2.4, INK)
			var arc := PackedVector2Array()
			for k in 17:
				var a := TAU * 0.8 * float(k) / 16.0 - PI * 0.5
				arc.append(Vector2(mid, c.y + 1.0) + Vector2(cos(a), sin(a)) * 6.5)
			draw_polyline(arc, SHADE, 4.4, true)
			draw_polyline(arc, INK, 1.8, true)
		elif icon == "touch_tool":
			draw_circle(Vector2(mid - 3.5, c.y - 6.0), 2.0, INK)
			draw_circle(Vector2(mid + 3.5, c.y - 6.0), 2.0, INK)
			_line(Vector2(mid, c.y - 3.0), Vector2(mid, c.y + 8.0))
			_line(Vector2(mid - 4.0, c.y + 4.0), Vector2(mid, c.y + 8.0))
			_line(Vector2(mid + 4.0, c.y + 4.0), Vector2(mid, c.y + 8.0))
		else:
			_line(Vector2(mid, r.position.y), Vector2(mid, r.end.y))
