extends CanvasLayer
## Cosmo Skirt — settings gear + popup (Issue #30).
##
## A gear icon sits permanently in the top-left corner (clear of the HUD,
## see hud_view.layout_rects). Pressing it opens a popup below the gear,
## right on top of the running game — no scene change, the
## 3D keeps running behind it. The popup holds the camera-inversion toggles
## and a close button. While it is open Settings.ui_open is true and
## player.gd / main.gd ignore look, move and key input; on PC the pointer is
## released so the popup can be clicked, and closing it does NOT re-capture
## the pointer (click the game view to resume, as after Esc).
##
## Touch: player.gd's own touch zones read raw touch events, so this layer
## claims touches that start on the gear or while the popup is open
## (_input runs before the player's, set_input_as_handled stops them), and
## replays them as mouse clicks, because the project turns touch->mouse
## emulation off.

const Settings := preload("res://settings.gd")
const HudView := preload("res://hud_view.gd")

const GEAR_SIZE := HudView.GEAR_SIZE  # UI units; ~45+ CSS px on phones (see main.gd UI scale)
const GEAR_MARGIN := HudView.GEAR_MARGIN
const GEAR_TOP := HudView.GEAR_TOP
const POPUP_GAP := 8.0  # Between the gear and the popup panel.

const COL_PANEL := Color(0.03, 0.05, 0.11, 0.97)
const COL_EDGE := Color(0.55, 0.65, 0.88, 0.55)
const COL_TEXT := Color(0.88, 0.90, 0.96, 0.95)
const COL_GEAR_OUTLINE := Color(0.0, 0.0, 0.04, 0.7)

var _gear: Control
var _overlay: Control
var _popup_root: Control
var _panel: PanelContainer
var _chk_y: CheckButton
var _chk_x: CheckButton
var _touch_ids: Dictionary = {}  # Touch indices claimed by this layer.


func _ready() -> void:
	layer = 5
	Settings.load_settings()

	_gear = Control.new()
	_gear.size = Vector2(GEAR_SIZE, GEAR_SIZE)
	_gear.mouse_filter = Control.MOUSE_FILTER_STOP
	_gear.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_gear.draw.connect(_draw_gear)
	_gear.gui_input.connect(_on_gear_input)
	add_child(_gear)

	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.visible = false
	_overlay.modulate.a = 0.0
	_overlay.gui_input.connect(_on_overlay_input)
	add_child(_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.02, 0.35)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(dim)

	_popup_root = Control.new()
	_popup_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_popup_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_popup_root)

	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_PANEL
	sb.border_color = COL_EDGE
	sb.set_border_width_all(1)
	sb.set_content_margin_all(20)
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_popup_root.add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.custom_minimum_size = Vector2(300, 0)
	_panel.add_child(box)

	var title := Label.new()
	title.text = "設定"
	title.add_theme_font_size_override("font_size", 26)
	box.add_child(title)

	_chk_y = _make_toggle(box, "視点の上下を反転")
	_chk_y.toggled.connect(_on_invert_y)
	_chk_x = _make_toggle(box, "視点の左右を反転")
	_chk_x.toggled.connect(_on_invert_x)

	var close := Button.new()
	close.text = "閉じる"
	close.custom_minimum_size = Vector2(0, 56)
	close.add_theme_font_size_override("font_size", 20)
	close.focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover", "pressed"]:
		var bs := StyleBoxFlat.new()
		bs.bg_color = Color(0.10, 0.14, 0.26, 0.95) if state != "pressed" else Color(0.18, 0.24, 0.42, 0.95)
		bs.border_color = COL_EDGE
		bs.set_border_width_all(1)
		close.add_theme_stylebox_override(state, bs)
	close.pressed.connect(close_popup)
	box.add_child(close)

	get_viewport().size_changed.connect(_layout)
	_layout()


func _make_toggle(parent: Control, text: String) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.custom_minimum_size = Vector2(0, 56)
	c.add_theme_font_size_override("font_size", 20)
	c.focus_mode = Control.FOCUS_NONE
	parent.add_child(c)
	return c


func _layout() -> void:
	var vp := get_viewport().get_visible_rect().size
	var inset := _safe_inset(vp)
	_gear.position = gear_rect(inset).position
	_panel.reset_size()
	_panel.position = popup_rect(vp, inset, _panel.size).position


## Pure placement (also used by tools_shots/func_check.gd): the gear sits in
## the top-left corner, inside the safe-area inset (left, top, right, bottom).
static func gear_rect(inset: Vector4) -> Rect2:
	return Rect2(inset.x + GEAR_MARGIN, inset.y + GEAR_TOP, GEAR_SIZE, GEAR_SIZE)


## The popup hangs under the gear from its left edge, kept on screen.
static func popup_rect(vp: Vector2, inset: Vector4, panel_size: Vector2) -> Rect2:
	var g := gear_rect(inset)
	return Rect2(
		Vector2(clampf(g.position.x, 0.0, maxf(vp.x - panel_size.x, 0.0)),
			clampf(g.end.y + POPUP_GAP, 0.0, maxf(vp.y - panel_size.y, 0.0))),
		panel_size)


## Insets (left, top, right, bottom) in viewport pixels from the display's
## safe area (notch, status bar, rounded corners). Falls back to zero when the
## platform reports nothing usable (Web usually returns an empty/zero rect).
func _safe_inset(vp: Vector2) -> Vector4:
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var win := Vector2(DisplayServer.window_get_size())
	if safe.size.x <= 0.0 or safe.size.y <= 0.0 or win.x <= 0.0 or win.y <= 0.0:
		return Vector4.ZERO
	var s := Vector2(vp.x / win.x, vp.y / win.y)
	var l := maxf(safe.position.x, 0.0) * s.x
	var t := maxf(safe.position.y, 0.0) * s.y
	var r := maxf(win.x - safe.end.x, 0.0) * s.x
	var b := maxf(win.y - safe.end.y, 0.0) * s.y
	if l + r >= vp.x * 0.5 or t + b >= vp.y * 0.5:
		return Vector4.ZERO  # Implausible rect: ignore it.
	return Vector4(l, t, r, b)


func _draw_gear() -> void:
	# Glyph only (no button frame or background). The control keeps its full
	# GEAR_SIZE as an invisible tap area. A thin dark outline keeps the glyph
	# readable over a bright sky.
	var c := Rect2(Vector2.ZERO, _gear.size).get_center()
	for pass_i in 2:
		var o := 2.5 if pass_i == 0 else 0.0
		var col := COL_GEAR_OUTLINE if pass_i == 0 else COL_TEXT
		_gear.draw_arc(c, 9.5, 0.0, TAU, 28, col, 3.5 + o * 2.0, true)
		for i in 8:
			var a := TAU * float(i) / 8.0
			var dir := Vector2(cos(a), sin(a))
			_gear.draw_line(c + dir * (9.5 - o), c + dir * (14.5 + o), col, 4.0 + o * 2.0, true)
		_gear.draw_circle(c, 3.5 + o, col)


func _on_gear_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			open_popup()


func _on_overlay_input(event: InputEvent) -> void:
	# A click on the dimmed area outside the panel closes the popup.
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT \
				and not _panel.get_global_rect().has_point(mb.position):
			close_popup()


func open_popup() -> void:
	if Settings.ui_open:
		return
	_chk_y.set_pressed_no_signal(Settings.invert_y)
	_chk_x.set_pressed_no_signal(Settings.invert_x)
	Settings.ui_open = true
	_fade_overlay(true)
	# PC: release the pointer lock so the popup can be clicked.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_popup() -> void:
	if not Settings.ui_open:
		return
	Settings.ui_open = false
	_fade_overlay(false)
	Settings.save_settings()


const FADE_SECONDS := 0.2  # Issue #50: no abrupt UI open/close.
var _fade_tween: Tween


## Input state flips at once (Settings.ui_open); only the look fades.
func _fade_overlay(show_it: bool) -> void:
	if _fade_tween != null:
		_fade_tween.kill()
	# While fading out it must not swallow taps meant for the game.
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP if show_it else Control.MOUSE_FILTER_IGNORE
	if show_it:
		_overlay.visible = true
	_fade_tween = create_tween()
	_fade_tween.tween_property(_overlay, "modulate:a", 1.0 if show_it else 0.0, FADE_SECONDS) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if not show_it:
		_fade_tween.tween_callback(func() -> void: _overlay.visible = false)


func _on_invert_y(on: bool) -> void:
	Settings.invert_y = on
	Settings.save_settings()


func _on_invert_x(on: bool) -> void:
	Settings.invert_x = on
	Settings.save_settings()


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if Settings.ui_open and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			close_popup()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		Settings.last_touch_msec = Time.get_ticks_msec()
	var pos := Vector2.ZERO
	var idx := -1
	var pressed := false
	var released := false
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		pos = t.position
		idx = t.index
		pressed = t.pressed
		released = not t.pressed
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if _touch_ids.has(d.index):
			get_viewport().set_input_as_handled()
		return
	else:
		return
	if pressed:
		var on_gear := Rect2(_gear.position, _gear.size).has_point(pos)
		if not (Settings.ui_open or on_gear):
			return
		_touch_ids[idx] = true
		get_viewport().set_input_as_handled()
		_replay_mouse(pos, true)
	elif released and _touch_ids.has(idx):
		_touch_ids.erase(idx)
		get_viewport().set_input_as_handled()
		_replay_mouse(pos, false)


## Replay a claimed touch as a left mouse click at the same point.
func _replay_mouse(pos: Vector2, down: bool) -> void:
	# `pos` is in UI units (already through the content scale); the injected
	# events go through the same window->viewport transform again, so give
	# them in window pixels or they would land at pos / scale.
	pos = get_viewport().get_final_transform() * pos
	var m := InputEventMouseMotion.new()
	m.position = pos
	m.global_position = pos
	Input.parse_input_event(m)
	var b := InputEventMouseButton.new()
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = down
	b.position = pos
	b.global_position = pos
	b.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	Input.parse_input_event(b)
