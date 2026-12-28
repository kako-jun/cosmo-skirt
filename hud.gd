extends CanvasLayer
## Cosmo Skirt — HUD (Issue #3): always displayed, intuitive, and the
## layout roles never change between landscape and portrait:
##   top edge    = horizontal direction tape (inner / outer / along-hem)
##   right edge  = vertical direction tape, centred, below the minimap and
##                 above the hand-tool band
##   top-left    = settings gear; under it the air / gas meter bars and
##                 the status text (mode, message; no always-on title,
##                 Issue #52)
##   top-right   = minimap (inner side up)
##   bottom      = a band (HudView.HAND_BAND_H) holding the two hand-tool
##                 icons (hand_tool_ui.gd), the operation cheat-sheet standing on it
## The tapes / minimap / meter bars are custom-drawn by hud_view.gd and
## refreshed at 10 Hz; the text labels live here. Every control ignores
## the mouse, so the HUD can never eat game input.

const Settings := preload("res://settings.gd")
const HudView := preload("res://hud_view.gd")

var _mode_label: Label
var _status_label: Label
var _help_view: Control
var _root_box: VBoxContainer
var _view: Control
var _touch_ui := false
const TOUCH_REPLAY_MSEC := 500  # Mouse events this soon after a touch are its replay.
const HelpView := preload("res://help_view.gd")

var _player: Node3D
var _asteroid: Node3D
var _refresh_acc := 0.0
var _inset := Vector4.ZERO  # Safe-area inset the status text was placed with.


func _ready() -> void:
	_view = HudView.new()
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)

	var root := VBoxContainer.new()
	# Right of the fixed top-left meter bars, level with them, under the gear
	# (hud_view.layout_rects).
	get_viewport().size_changed.connect(_place_text)
	root.add_theme_constant_override("separation", 3)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_root_box = root
	_place_text()

	_mode_label = _make_label(root, 17)
	_mode_label.custom_minimum_size = Vector2(250, 0)
	# One line, trimmed with an ellipsis: wrapping would orphan "状態:".
	_mode_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_mode_label.clip_text = true
	_mode_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status_label = _make_label(root, 17)
	_status_label.custom_minimum_size = Vector2(250, 0)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# The status block's height is capped structurally: at most 2 lines.
	_status_label.max_lines_visible = 2
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status_label.text = _phrases("[E]岩に近づいて、コケを送り込もう。")

	# Cheat-sheet (icons + short words, help_view.gd) above the bottom band,
	# right-aligned. It follows the LAST input kind (touch vs key/mouse), so a
	# touch-capable laptop still gets the key list. Start from the device.
	_touch_ui = DisplayServer.is_touchscreen_available()
	_help_view = HelpView.new()
	_help_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_help_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_view.set("touch", _touch_ui)
	add_child(_help_view)

	set_stats(0.0, 0.0)


## Switch the cheat-sheet between the touch line and the key list when the
## kind of the last input changes. Mouse events within 0.5 s of a touch are
## the touch being replayed as a click (settings_ui.gd), not a real mouse.
func _input(event: InputEvent) -> void:
	var touch := _touch_ui
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		Settings.last_touch_msec = Time.get_ticks_msec()
		touch = true
	elif event is InputEventKey or event is InputEventMouseButton \
			or event is InputEventMouseMotion:
		if Time.get_ticks_msec() - Settings.last_touch_msec > TOUCH_REPLAY_MSEC:
			touch = false
	if touch != _touch_ui:
		_touch_ui = touch
		_apply_hint()


func _apply_hint() -> void:
	_help_view.set("touch", _touch_ui)


func _make_label(parent: Control, size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


## The status column follows hud_view.layout_rects()["text"].
func _place_text() -> void:
	var vp := get_viewport().get_visible_rect().size
	_inset = HudView.safe_inset(vp)
	var text: Rect2 = (_view.call("layout_rects", vp, _inset) as Dictionary)["text"]
	_root_box.position = text.position


## Called by main.gd once the world exists.
func bind(player: Node3D, asteroid: Node3D) -> void:
	_player = player
	_asteroid = asteroid


## Screen rect the cheat-sheet occupies (for the overlap checks).
func help_rect() -> Rect2:
	var vp := get_viewport().get_visible_rect().size
	return _help_view.call("layout", vp, HudView.safe_inset(vp))


func _process(delta: float) -> void:
	_refresh_acc += delta
	if _refresh_acc < 0.1:
		return
	_refresh_acc = 0.0
	var inset := HudView.safe_inset(get_viewport().get_visible_rect().size)
	if inset != _inset:
		_place_text()  # The safe area changed (rotation, late first report).
		_help_view.queue_redraw()
	_apply_hint()
	if _player != null and is_instance_valid(_player):
		var cam := _player.get("_cam") as Camera3D
		if cam != null:
			_view.call("set_view", -cam.global_basis.z)
		_view.set("player_pos", _player.global_position)
	if _asteroid != null and is_instance_valid(_asteroid):
		_view.set("rock_pos", _asteroid.global_position)
		_view.set("rock_gravity_r", float(_asteroid.get("gravity_outer")))
		_view.set("debris_pos", _gather_debris())
	_view.queue_redraw()


func _gather_debris() -> Array[Vector3]:
	var out: Array[Vector3] = []
	var field := _asteroid.get("_debris_field") as Node3D
	if field == null:
		return out
	# Only the field orbits. Reading each instance back from MultiMesh
	# would synchronize with the render thread at every refresh (#69).
	var offsets: PackedVector3Array = _asteroid.get("_debris_offsets")
	var gt := field.global_transform
	for offset in offsets:
		out.append(gt * offset)
	return out


func set_stats(air: float, gas: float) -> void:
	if is_finite(air):
		_view.set("air", air)
	if is_finite(gas):
		_view.set("gas", gas)


const TEXT_FADE := 0.2  # Issue #50: text changes crossfade, never pop.
var _text_tweens: Dictionary = {}


## Fade the label out, swap its text, fade back in. Repeated calls with
## the same text do nothing; a newer text replaces a pending one.
func _swap_text(label: Label, text: String) -> void:
	var pending: Variant = _text_tweens.get(label)
	if pending != null and (pending as Dictionary)["text"] == text:
		return
	if pending == null and label.text == text:
		return
	if pending != null:
		(pending as Dictionary)["text"] = text  # The running tween will use it.
		return
	var st := {"text": text}
	_text_tweens[label] = st
	var tw := create_tween()
	tw.tween_property(label, "modulate:a", 0.0, TEXT_FADE * 0.5)
	tw.tween_callback(func() -> void: label.text = st["text"])
	tw.tween_property(label, "modulate:a", 1.0, TEXT_FADE * 0.5)
	tw.tween_callback(func() -> void: _text_tweens.erase(label))


func set_mode(text: String) -> void:
	_swap_text(_mode_label, text)


## Break the message at phrase boundaries (after each "。" "！" "？", with the
## spaces that follow dropped; or after the first "、" when there is none)
## so the 250-unit wrap never cuts a word in two.
func _phrases(text: String) -> String:
	var re := RegEx.new()
	re.compile("([。！？])[ \u3000]*(?=.)")
	var t := re.sub(text.strip_edges(), "$1\n", true)
	if t.contains("\n"):
		return t
	var i := t.find("、")
	return t if i < 0 else t.substr(0, i + 1) + "\n" + t.substr(i + 1)


func set_status(text: String) -> void:
	_swap_text(_status_label, _phrases(text))
