extends CanvasLayer
## Cosmo Skirt — Phase 1 HUD: ecosystem meters, mode readout, status line,
## and a controls cheat-sheet. Plain labels on purpose for the prototype.

var _air_label: Label
var _gas_label: Label
var _mode_label: Label
var _status_label: Label


func _ready() -> void:
	var root := VBoxContainer.new()
	root.position = Vector2(16, 12)
	root.add_theme_constant_override("separation", 4)
	add_child(root)

	var title := Label.new()
	title.text = "Cosmo Skirt — Phase 1"
	title.add_theme_font_size_override("font_size", 22)
	root.add_child(title)

	_air_label = _make_label(root, 18)
	_gas_label = _make_label(root, 18)
	_mode_label = _make_label(root, 16)
	_status_label = _make_label(root, 16)
	_status_label.text = "岩に近づいて、E でコケを送り込もう。"

	var help := Label.new()
	help.text = "操作: 左スティック・WASD=移動 / 右スティック・マウス=視点 / Space・C=上昇・下降（地面では Space=ジャンプ）\nShift=ダッシュ / Q・右クリック=シフト（狙った点へ瞬間移動、芋ガス5消費） / タッチ: 左半分ドラッグ=移動、右半分ドラッグ=視点、2本指↓スワイプ=その手の道具\nV=一人称・三人称 切替 / E=コケを送る / F=芋を植える（空気30以上） / G=芋ガスで星を動かす（ガス20消費） / Esc=マウス解放"
	help.add_theme_font_size_override("font_size", 14)
	var help_pos := Control.new()
	help_pos.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help_pos.position = Vector2(16, -64)
	add_child(help_pos)
	help_pos.add_child(help)

	set_stats(0.0, 0.0)


func _make_label(parent: Control, size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l


func set_stats(air: float, gas: float) -> void:
	_air_label.text = "空気: %.0f / 100" % air
	_gas_label.text = "芋ガス: %.0f / 100" % gas


func set_mode(text: String) -> void:
	_mode_label.text = text


func set_status(text: String) -> void:
	_status_label.text = text
