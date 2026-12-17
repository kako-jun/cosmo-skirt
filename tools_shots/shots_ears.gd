extends Node
## Screenshot harness for the helmet cat ears (Issue #43).
##   xvfb-run -a godot --path . --resolution 960x720 res://tools_shots/shots_ears.tscn -- after|before
## "before" hides the ears. Output: shots/ears_<tag>_<view>.png
const OUT := "res://shots"
var _main: Node
var _player: CharacterBody3D
var _asteroid: Node3D
var _tag := "after"
var _cam: Camera3D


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
	_run()


func _wait_real(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _snap(name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/ears_%s_%s.png" % [OUT, _tag, name])
	print("SHOT ", name)


## Camera around the helmet: yaw 0 = looking at the face, 90 = side, 180 = back.
func _orbit(yaw_deg: float, dist: float, cy := 0.45) -> void:
	var rig: Node3D = _player.get("_rig")
	var b: Basis = rig.global_transform.basis
	var c: Vector3 = rig.global_position + b * Vector3(0, cy, 0)
	var y := deg_to_rad(yaw_deg)
	var off := b * Vector3(sin(y), 0.22, -cos(y)) * dist
	_cam.global_position = c + off
	_cam.look_at(c, b * Vector3.UP)


func _run() -> void:
	_asteroid.set("drift_velocity", Vector3.ZERO)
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
	await _wait_real(0.8)
	await _snap("ground_tps")
	_cam = Camera3D.new()
	_cam.top_level = true
	_player.add_child(_cam)
	_cam.make_current()
	for v in [["front", 0.0, 1.6, 0.45], ["side", 90.0, 1.6, 0.45], ["back", 180.0, 1.6, 0.45],
			["diag", 35.0, 1.6, 0.45], ["zoom_front", 20.0, 0.75, 0.62], ["zoom_back", 160.0, 0.75, 0.62],
			["zoom_side", 90.0, 0.75, 0.62]]:
		_orbit(v[1], v[2], v[3])
		await _wait_real(0.3)
		await _snap(v[0])
	# Flight (zero-G), seen from the side.
	_player.global_position = _asteroid.global_position + Vector3(0, 80, 0)
	_player.velocity = Vector3(3, 0, 2)
	await _wait_real(2.0)
	_orbit(35.0, 1.6)
	await _wait_real(0.2)
	await _snap("flight")
	get_tree().quit()
