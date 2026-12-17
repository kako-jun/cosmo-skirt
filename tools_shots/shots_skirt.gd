extends Node
## Screenshot harness for the waist skirt (Issue #41). TPS camera.
##   xvfb-run -a godot --path . --resolution 960x720 res://tools_shots/shots_skirt.tscn -- after
##   xvfb-run -a godot --path . --resolution 960x720 res://tools_shots/shots_skirt.tscn -- before
## "before" hides the skirt mesh (everything else identical).
## Output: shots/skirt_<tag>_<pose>.png

const OUT := "res://shots"
var _main: Node
var _player: CharacterBody3D
var _asteroid: Node3D
var _tag := "after"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_tag = args[0]
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_asteroid = _main.get("_asteroid")
	if _tag == "before":
		_player.get("_skirt").instance.visible = false
	_run()


func _wait_real(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _snap(pose: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/skirt_%s_%s.png" % [OUT, _tag, pose])
	print("SHOT ", pose)


func _settle() -> void:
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


func _place(h: float) -> void:
	var cpn := Vector3(0.25, 1.0, 0.15).normalized()
	var cdir := (cpn + Vector3(0.38, -0.12, 0.30)).normalized()
	var csh := float(_asteroid.call("surface_height", cdir))
	_player.velocity = Vector3.ZERO
	_player.global_position = _asteroid.global_position + cdir * (csh + h)


func _run() -> void:
	_asteroid.set("drift_velocity", Vector3.ZERO)
	_place(2.2)
	await _settle()
	_player.set("_pitch", -0.15)
	await _wait_real(1.0)
	await _snap("ground")
	# Dash: frames during the dash.
	_player.call("perform_dash")
	for i in 3:
		await _wait_real(0.12)
		await _snap("dash%d" % i)
	await _wait_real(1.0)
	# Landing: drop from a height, snap right after touchdown.
	_place(3.0)
	var landed := false
	for k in 240:
		await get_tree().physics_frame
		if _player.is_on_floor() and k > 5:
			landed = true
			break
	await _wait_real(0.1)
	await _snap("land")
	# Zero-G flight: far from the asteroid, drifting.
	_player.global_position = _asteroid.global_position + Vector3(0, 80, 0)
	_player.velocity = Vector3(3, 0, 2)
	await _wait_real(2.5)
	await _snap("flight0")
	await _wait_real(0.3)
	await _snap("flight1")
	get_tree().quit()
