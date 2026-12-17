extends Node
## Hand tools (Issue #9) shots: the two icons in the bottom band, and a hand's
## ring command open.
## Usage: godot --path . --resolution WxH res://tools_shots/shots_tool9.tscn -- NAME [touch] [ring_l|ring_r] [key]
## -> shots/tool9/NAME.jpg   ("key" opens the ring by the Z / R key, with digits)

const OUT := "res://shots/tool9"

var _main: Node
var _player: CharacterBody3D
var _asteroid: Node3D


func _ready() -> void:
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_asteroid = _main.get("_asteroid")
	_run()


func _wait_real(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _snap(file_name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var err := img.save_jpg(OUT + "/" + file_name, 0.9)
	print("SHOT ", file_name, " err=", err, " size=", img.get_size())


func _run() -> void:
	_asteroid.set("drift_velocity", Vector3.ZERO)
	_asteroid.set("air", 55.0)
	_asteroid.set("gas", 35.0)
	_player.velocity = Vector3.ZERO
	var cpn := Vector3(0.25, 1.0, 0.15).normalized()
	var cdir := (cpn + Vector3(0.38, -0.12, 0.30)).normalized()
	var csh := float(_asteroid.call("surface_height", cdir))
	_player.global_position = _asteroid.global_position + cdir * (csh + 2.2)
	var prev := _player.global_position
	var stable := 0
	for k in 300:
		await get_tree().physics_frame
		if _player.global_position.distance_to(prev) < 0.0005:
			stable += 1
			if stable >= 20:
				break
		else:
			stable = 0
		prev = _player.global_position
	_player.set("_pitch", 0.0)
	await _wait_real(0.8)
	var args := OS.get_cmdline_user_args()
	var hud = _main.get("_hud")
	var hui: Node = _main.get("_hand_ui")
	if "touch" in args:
		hud.set("_touch_ui", true)
		hud.call("_apply_hint")
		await _wait_real(0.8)
	var hand := ""
	if "ring_l" in args:
		hand = "left"
	elif "ring_r" in args:
		hand = "right"
	if hand != "":
		var slot: Rect2 = hui.call("slot_rect", hand)
		if "key" in args:
			var k := InputEventKey.new()
			k.keycode = KEY_Z if hand == "left" else KEY_R
			k.pressed = true
			hui.call("_input", k)
		else:
			var t := InputEventScreenTouch.new()
			t.index = 3
			t.position = slot.get_center()
			t.pressed = true
			hui.call("_input", t)
		await _wait_real(0.7)
		var items: PackedVector2Array = hui.call("ring_centers", hand)
		var d := InputEventScreenDrag.new()
		d.index = 3
		d.position = items[2]
		hui.call("_input", d)
		await _wait_real(0.3)
	await _snap(String(args[0]) + ".jpg")
	get_tree().quit()
