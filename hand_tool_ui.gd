extends CanvasLayer
## Cosmo Skirt — hand-tool icons and the ring command (Issue #9).
##
## The two ends of the bottom band (HudView.HAND_BAND_H) always show the tool
## each hand holds (left hand left, right hand right; hand_tools.gd). Holding
## an icon for LONG_PRESS_SEC opens that hand's ring command (Seiken Densetsu
## 2 style, no screen change, the game keeps running): four tools on a circle
## around the icon. Releasing over a tool picks it and the icon changes;
## releasing anywhere else closes the ring unchanged. Both hands pick from the
## same tools and may hold the same one.
##
## Input: touch and the mouse press the icon. On keys, hold Z (left hand) or R
## (right hand); while the ring is open 1-4 pick a tool. A short press does
## nothing. Touches that start on an icon are claimed here (_input runs before
## the player's, set_input_as_handled stops them, as settings_ui.gd does for
## the gear), so the move stick and look drag never see them.
##
## Everything fades gently (Issue #50): the ring in and out over RING_FADE, an
## icon that changes dims out and the new one fades in over SLOT_FADE each.

const Settings := preload("res://settings.gd")
const HudView := preload("res://hud_view.gd")
const SfTool := preload("res://sf_tool.gd")
const HandTools := preload("res://hand_tools.gd")

signal tool_changed(hand: String, idx: int)

const LONG_PRESS_SEC := 0.4  # Hold this long to open the ring; shorter is a tap.
const RING_FADE := 0.1  # Ring appears (and vanishes) over this many seconds.
const SLOT_FADE := 0.1  # An icon dims out, then the new one fades in, each this long.
const ICON_S := 17.0  # Icon half-size in the band.
const ICON_LW := 2.2  # Stroke width of the band icons (the ring items use 1.8).
const ITEM_S := 13.0  # Icon half-size in a ring item.
const TOUCH_REPLAY_MSEC := 500
const KEY_LEFT := KEY_Z
const KEY_RIGHT := KEY_R
const COL_DISC := Color(0.0, 0.0, 0.04, 0.5)
const COL_HELD := Color(0.45, 0.85, 0.95, 0.95)
const COL_HOVER := Color(0.93, 0.95, 1.0, 0.95)
const COL_HOLD_ARC := Color(0.93, 0.95, 1.0, 0.85)

## Test hook: a non-zero size replaces the viewport size in the layout.
var vp_override := Vector2.ZERO
var ring_hand := ""  # The hand whose ring is open ("" = closed).
var hover := -1  # Item under the pointer.
var _canvas: Control
var _ptr_kind := ""  # "touch" | "mouse" | "key" while a press is held.
var _ptr_id := -1
var _ptr_hand := ""
var _press_t := 0.0
var _done := false  # The press already picked a tool (key mode): wait for release.
var _ring_a := 0.0
var _ring_drawn := ""  # Hand whose ring is drawn (stays set while fading out).
var _shown := {"left": 0, "right": 1}
var _slot_a := {"left": 1.0, "right": 1.0}
var _inset := Vector4.ZERO
var _inset_acc := 0.0
var _extra_ids: Dictionary = {}  # Further touches that began on an icon while one is held (swallowed).


func _ready() -> void:
	layer = 2  # Above the HUD (1), below the settings layer (5).
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_all)
	add_child(_canvas)
	_shown = {"left": HandTools.tool_of("left"), "right": HandTools.tool_of("right")}
	get_viewport().size_changed.connect(_canvas.queue_redraw)


func _vp() -> Vector2:
	return vp_override if vp_override.x > 0.0 else get_viewport().get_visible_rect().size


func _rects() -> Dictionary:
	var vp := _vp()
	var inset := Vector4.ZERO if vp_override.x > 0.0 else HudView.safe_inset(vp)
	return HudView.layout_rects(vp, inset)


func slot_rect(hand: String) -> Rect2:
	return _rects()["hand_l" if hand == "left" else "hand_r"]


func ring_centers(hand: String) -> PackedVector2Array:
	return HudView.ring_item_centers(slot_rect(hand), hand == "left", SfTool.COUNT)


func ring_open() -> bool:
	return ring_hand != ""


func _hand_at(p: Vector2) -> String:
	for hand in ["left", "right"]:
		if slot_rect(hand).grow(4.0).has_point(p):
			return hand
	return ""


func _begin(kind: String, id: int, hand: String) -> void:
	_ptr_kind = kind
	_ptr_id = id
	_ptr_hand = hand
	_press_t = 0.0
	_done = false
	_canvas.queue_redraw()


## Close the ring and drop the press. `commit` picks the item under the
## pointer; a cancel (focus lost, cancelled touch) never changes a tool.
func _end(commit: bool = true) -> void:
	if commit and ring_open() and not _done:
		var items := ring_centers(ring_hand)
		if hover >= 0 and hover < items.size():
			pick(ring_hand, hover)
	ring_hand = ""
	hover = -1
	_ptr_kind = ""
	_ptr_id = -1
	_ptr_hand = ""
	_press_t = 0.0
	_done = false
	_extra_ids.clear()
	_canvas.queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if _ptr_kind != "":
			_end(false)


## Make `hand` hold tool `idx` (the ring's pick; also the harness's way in).
func pick(hand: String, idx: int) -> void:
	HandTools.set_tool(hand, idx)
	tool_changed.emit(hand, HandTools.tool_of(hand))
	_done = true
	ring_hand = ""
	hover = -1


func _input(event: InputEvent) -> void:
	if Settings.ui_open:
		if _ptr_kind != "":
			_end()
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		Settings.last_touch_msec = Time.get_ticks_msec()
		if t.pressed:
			var hand := _hand_at(t.position)
			if hand == "":
				return
			if _ptr_kind != "":
				# A second finger on an icon while one is held: swallowed, so
				# it never starts a look drag. Fingers off the icons are the
				# player's (the two-finger swipe).
				_extra_ids[t.index] = true
			else:
				_begin("touch", t.index, hand)
			get_viewport().set_input_as_handled()
		elif _extra_ids.has(t.index):
			_extra_ids.erase(t.index)
			get_viewport().set_input_as_handled()
		elif _ptr_kind == "touch" and t.index == _ptr_id:
			_end(not t.canceled)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if _extra_ids.has(d.index):
			get_viewport().set_input_as_handled()
		elif _ptr_kind == "touch" and d.index == _ptr_id:
			_update_hover(d.position)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			if _ptr_kind != "" or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				return
			if Time.get_ticks_msec() - Settings.last_touch_msec <= TOUCH_REPLAY_MSEC:
				return
			var hand := _hand_at(mb.position)
			if hand != "":
				_begin("mouse", -1, hand)
				get_viewport().set_input_as_handled()
		elif _ptr_kind == "mouse":
			_end()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if _ptr_kind == "mouse":
			_update_hover((event as InputEventMouseMotion).position)
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.echo:
			return
		if k.pressed:
			if _ptr_kind == "" and (k.keycode == KEY_LEFT or k.keycode == KEY_RIGHT):
				_begin("key", int(k.keycode), "left" if k.keycode == KEY_LEFT else "right")
				get_viewport().set_input_as_handled()
			elif _ptr_kind == "key" and ring_open() and k.keycode >= KEY_1 \
					and k.keycode < KEY_1 + SfTool.COUNT:
				pick(_ptr_hand, int(k.keycode) - KEY_1)
				get_viewport().set_input_as_handled()
		elif _ptr_kind == "key" and int(k.keycode) == _ptr_id:
			_end()
			get_viewport().set_input_as_handled()


func _update_hover(p: Vector2) -> void:
	if not ring_open():
		return
	var h := HudView.ring_pick(ring_centers(ring_hand), p)
	if h != hover:
		hover = h
		_canvas.queue_redraw()


func _process(delta: float) -> void:
	var dirty := false
	if _ptr_kind != "" and not ring_open() and not _done:
		_press_t += delta
		dirty = true
		if _press_t >= LONG_PRESS_SEC:
			ring_hand = _ptr_hand
			hover = -1
			_ring_drawn = ring_hand
	var target := 1.0 if ring_open() else 0.0
	if _ring_a != target:
		_ring_a = move_toward(_ring_a, target, delta / RING_FADE)
		dirty = true
	if ring_open():
		_ring_drawn = ring_hand
	for hand in ["left", "right"]:
		var want := HandTools.tool_of(hand)
		var a: float = _slot_a[hand]
		if int(_shown[hand]) != want:
			a = maxf(a - delta / SLOT_FADE, 0.0)
			if a <= 0.0:
				_shown[hand] = want
			dirty = true
		elif a < 1.0:
			a = minf(a + delta / SLOT_FADE, 1.0)
			dirty = true
		_slot_a[hand] = a
	_inset_acc += delta
	if _inset_acc > 0.25:
		_inset_acc = 0.0
		var ins := HudView.safe_inset(_vp())
		if ins != _inset:
			_inset = ins
			dirty = true
	if dirty:
		_canvas.queue_redraw()


func _draw_all() -> void:
	var rects := _rects()
	for hand in ["left", "right"]:
		var slot: Rect2 = rects["hand_l" if hand == "left" else "hand_r"]
		var c := slot.get_center()
		SfTool.draw_icon(_canvas, int(_shown[hand]), c, ICON_S, SfTool.INK, float(_slot_a[hand]), ICON_LW)
		if _ptr_kind != "" and _ptr_hand == hand and not ring_open() and not _done:
			# Press progress: a thin arc closing around the icon.
			var f := clampf(_press_t / LONG_PRESS_SEC, 0.0, 1.0)
			var pts := PackedVector2Array()
			for i in 25:
				var a := -PI * 0.5 + TAU * f * float(i) / 24.0
				pts.append(c + Vector2(cos(a), sin(a)) * (ICON_S + 9.0))
			if f > 0.02:
				_canvas.draw_polyline(pts, SfTool.SHADE, 4.0, true)
				_canvas.draw_polyline(pts, COL_HOLD_ARC, 1.8, true)
	if _ring_a > 0.0 and _ring_drawn != "":
		_draw_ring(_ring_drawn, rects)


func _draw_ring(hand: String, rects: Dictionary) -> void:
	var slot: Rect2 = rects["hand_l" if hand == "left" else "hand_r"]
	var items := HudView.ring_item_centers(slot, hand == "left", SfTool.COUNT)
	var held := HandTools.tool_of(hand)
	var keys := _ptr_kind == "key"
	for i in items.size():
		var c := items[i]
		var hot := ring_open() and i == hover
		var rr := HudView.RING_ITEM_R * (1.15 if hot else 1.0)
		_canvas.draw_circle(c, rr, Color(COL_DISC, COL_DISC.a * _ring_a))
		if i == held:
			_canvas.draw_arc(c, rr, 0.0, TAU, 40, Color(COL_HELD, COL_HELD.a * _ring_a), 1.8, true)
		if hot:
			_canvas.draw_arc(c, rr + 3.0, 0.0, TAU, 40, Color(COL_HOVER, COL_HOVER.a * _ring_a), 1.8, true)
		SfTool.draw_icon(_canvas, i, c, ITEM_S * (1.15 if hot else 1.0), SfTool.INK, _ring_a)
		if keys:
			var f := _canvas.get_theme_default_font()
			# Inside the disc's lower right corner, so it is never cut by the
			# screen edge whatever the item's height.
			var p := c + Vector2(7.0, 17.0)
			_canvas.draw_string_outline(f, p, str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4,
				Color(SfTool.SHADE, SfTool.SHADE.a * _ring_a))
			_canvas.draw_string(f, p, str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12,
				Color(SfTool.INK, SfTool.INK.a * _ring_a))
