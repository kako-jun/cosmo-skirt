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

const HudView := preload("res://hud_view.gd")

var _mode_label: Label
var _status_label: Label
var _view: Control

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

	var title := Label.new()
	title.text = "Cosmo Skirt"
	title.add_theme_font_size_override("font_size", 22)
	root.add_child(title)

	_mode_label = _make_label(root, 16)
	_status_label = _make_label(root, 15)
	_status_label.custom_minimum_size = Vector2(290, 0)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.text = "岩に近づいて、E でコケを送り込もう。"

	var help := Label.new()
	help.text = "操作: 左スティック・WASD=移動 / 右スティック・マウス=視点 / Space・C=上昇・下降（地面では Space=ジャンプ）\nShift=ダッシュ / Q・右クリック=シフト（狙った点へ瞬間移動、芋ガス5消費） / タッチ: 左半分ドラッグ=移動、右半分ドラッグ=視点、2本指↓スワイプ=その手の道具\nV=一人称・三人称 切替 / E=コケを送る / F=芋を植える（空気30以上） / G=芋ガスで星を動かす（ガス20消費） / Esc=マウス解放"
	help.add_theme_font_size_override("font_size", 14)
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var help_pos := Control.new()
	help_pos.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help_pos.position = Vector2(178, -64)
	help_pos.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(help_pos)
	help_pos.add_child(help)

	set_stats(0.0, 0.0)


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


func _process(delta: float) -> void:
	_refresh_acc += delta
	if _refresh_acc < 0.1:
		return
	_refresh_acc = 0.0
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


func set_mode(text: String) -> void:
	_mode_label.text = text


func set_status(text: String) -> void:
	_status_label.text = text
