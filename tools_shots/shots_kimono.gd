extends Node
## Screenshot harness for the kimono flutter (Issue #42). Chest close-ups.
##   xvfb-run -a godot --path . --resolution 960x720 res://tools_shots/shots_kimono.tscn -- <tag>
## Output: shots/kimono_<tag>_<pose>.png (run once on main as "before", once here as "after").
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
	get_viewport().get_texture().get_image().save_png("%s/kimono_%s_%s.png" % [OUT, _tag, name])
	print("SHOT ", name)


func _orbit(yaw_deg: float, dist: float) -> void:
	var rig: Node3D = _player.get("_rig")
	var b: Basis = rig.global_transform.basis
	var c: Vector3 = rig.global_position + b * Vector3(0, 0.15, 0)
	var y := deg_to_rad(yaw_deg)
	_cam.global_position = c + b * Vector3(sin(y), 0.18, -cos(y)) * dist
	_cam.look_at(c, b * Vector3.UP)


func _follow(seconds: float, name: String) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		_orbit(-25.0, 1.5)
		await get_tree().process_frame
	await _snap(name)


func _place(h: float) -> void:
	var cpn := Vector3(0.25, 1.0, 0.15).normalized()
	var cdir := (cpn + Vector3(0.38, -0.12, 0.30)).normalized()
	_player.velocity = Vector3.ZERO
	_player.global_position = _asteroid.global_position + cdir * (float(_asteroid.call("surface_height", cdir)) + h)


func _run() -> void:
	_asteroid.set("drift_velocity", Vector3.ZERO)
	_place(2.2)
	for k in 200:
		await get_tree().physics_frame
	_cam = Camera3D.new()
	_cam.top_level = true
	_player.add_child(_cam)
	_cam.make_current()
	await _follow(1.0, "rest")
	_player.call("perform_dash")
	await _follow(0.12, "dash0")
	await _follow(0.12, "dash1")
	await _follow(0.12, "dash2")
	await _wait_real(1.0)
	_place(3.0)
	for k in 240:
		await get_tree().physics_frame
		if _player.is_on_floor() and k > 5:
			break
	await _follow(0.1, "land")
	_player.global_position = _asteroid.global_position + Vector3(0, 80, 0)
	_player.velocity = Vector3(3, 0, 2)
	await _follow(2.5, "flight0")
	await _follow(0.35, "flight1")
	get_tree().quit()
