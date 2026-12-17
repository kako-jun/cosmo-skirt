extends CanvasLayer
## Cosmo Skirt — HUD (Issue #3): always displayed, intuitive, and the
## layout roles never change between landscape and portrait:
##   top edge    = horizontal direction tape (inner / outer / along-hem)
##   right edge  = vertical direction tape, centred, clear of the
##                 bottom-right operation area
##   left edge   = status: title, mode, message, air / gas meters
##   bottom-left = minimap (inner side up)
## The tapes / minimap / meter bars are custom-drawn by hud_view.gd and
## refreshed at 10 Hz; the text labels live here. Every control ignores
## the mouse, so the HUD can never eat game input.

const Settings := preload("res://settings.gd")
const HudView := preload("res://hud_view.gd")

var _mode_label: Label
var _status_label: Label
var _help_label: Label
var _root_box: VBoxContainer
var _view: Control
var _touch_ui := false
var _help_keys := ""
const TOUCH_REPLAY_MSEC := 500  # Mouse events this soon after a touch are its replay.
const HELP_KEYS_SHORT := "WASD=移動 / マウス=視点 / Space=上昇 / Shift=ダッシュ / E=コケ / F=芋 / G=ガス / V=視点切替"
const HELP_MAX_LINES := 4
const HELP_TOUCH := "左半分ドラッグ=移動 / 右半分ドラッグ=視点 / 2本指↓スワイプ=その手の道具"

var _player: Node3D
var _asteroid: Node3D
var _refresh_acc := 0.0


func _ready() -> void:
	_view = HudView.new()
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)

	var root := VBoxContainer.new()
	root.position = Vector2(16, 46)
	root.add_theme_constant_override("separation", 3)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_root_box = root

	var title := Label.new()
	title.text = "Cosmo Skirt"
	title.add_theme_font_size_override("font_size", 26)
	root.add_child(title)

	_mode_label = _make_label(root, 17)
	_status_label = _make_label(root, 17)
	_status_label.custom_minimum_size = Vector2(310, 0)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# The meter bars are drawn at a fixed y (hud_view layout), so the
	# status block's height is capped structurally: at most 2 lines.
	_status_label.max_lines_visible = 2
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status_label.text = "岩に近づいて、E でコケを送り込もう。"

	# Cheat-sheet along the bottom, right of the minimap. Its rect is
	# fitted to the viewport in _layout_help() so the text wraps
	# inside the screen in portrait too, instead of running off-edge.
	_help_label = Label.new()
	# Hint text follows the LAST input kind (touch vs key/mouse), so a
	# touch-capable laptop still gets the key list. Start from the device.
	_touch_ui = DisplayServer.is_touchscreen_available()
	_help_label.text = "操作: 左スティック・WASD=移動 / 右スティック・マウス=視点 / Space・C=上昇・下降（地面では Space=ジャンプ）\nShift=ダッシュ / Q・右クリック=シフト（狙った点へ瞬間移動、芋ガス5消費） / タッチ: 左半分ドラッグ=移動、右半分ドラッグ=視点、2本指↓スワイプ=その手の道具\nV=一人称・三人称 切替 / E=コケを送る / F=芋を植える（空気30以上） / G=芋ガスで星を動かす（ガス20消費） / Esc=マウス解放"
	_help_keys = _help_label.text
	_help_label.add_theme_font_size_override("font_size", 15)
	_apply_hint()
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_help_label)
	_layout_help()  # Fit it now, not at the first 10 Hz tick.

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
	# The full key list is ~330 chars: on a short or narrow screen it would
	# run into the status / meters, so those get the short form.
	var vp := get_viewport().get_visible_rect().size
	var t := HELP_TOUCH
	if not _touch_ui:
		t = HELP_KEYS_SHORT if (vp.y < 480.0 or vp.x < 600.0) else _help_keys
	if _help_label.text != t:
		_swap_text(_help_label, t)
	_layout_help()


func _make_label(parent: Control, size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


## Called by main.gd once the world exists.
func bind(player: Node3D, asteroid: Node3D) -> void:
	_player = player
	_asteroid = asteroid


## Fit the cheat-sheet to the space right of the minimap: measure the
## wrapped height at the available width and anchor it to the bottom.
func _layout_help() -> void:
	var vp := get_viewport().get_visible_rect().size
	# Stay clear of the minimap, which is bottom-left (or bottom-right when
	# compact; see hud_view.layout_rects).
	var map: Rect2 = (_view.call("layout_rects", vp) as Dictionary)["minimap"]
	var left := 16.0
	var right := vp.x - 16.0
	if map.position.x < vp.x * 0.5:
		left = map.end.x + 12.0
	else:
		right = map.position.x - 12.0
	var w := maxf(right - left, 120.0)
	# Let the label measure its own wrapped height (the real font, whatever
	# it is) instead of a separately measured guess.
	_help_label.max_lines_visible = HELP_MAX_LINES
	_help_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_help_label.size = Vector2(w, 0.0)
	var h := _help_label.get_combined_minimum_size().y + 2.0
	_help_label.position = Vector2(left, vp.y - 10.0 - h)
	_help_label.size = Vector2(w, h)


func _process(delta: float) -> void:
	_refresh_acc += delta
	if _refresh_acc < 0.1:
		return
	_refresh_acc = 0.0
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
	for ch in field.get_children():
		var mmi := ch as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null:
			continue
		var mm := mmi.multimesh
		var gt := field.global_transform
		for i in mm.instance_count:
			out.append(gt * mm.get_instance_transform(i).origin)
	return out


func set_stats(air: float, gas: float) -> void:
	_view.set("air", air)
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


func set_status(text: String) -> void:
	_swap_text(_status_label, text)
