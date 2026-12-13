extends Node
## TEMPORARY screenshot harness for the Phase 1.6 quality pass.
## Instances the real main scene and saves 3 PNGs into res://shots/:
## close surface TPS with vegetation + pebbles, wide sky/galaxy, interior.
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v3.tscn

const OUT := "res://shots"

var _main: Node
var _player: CharacterBody3D
var _asteroid: Node3D
var _hud: CanvasLayer


func _ready() -> void:
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_asteroid = _main.get("_asteroid")
	_hud = _main.get("_hud")
	_hud.visible = false
	_run()


func _wait_real(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _settle_on_floor(max_frames: int = 400) -> void:
	var i := 0
	while not _player.is_on_floor() and i < max_frames:
		await get_tree().physics_frame
		i += 1
	for j in 6:
		await get_tree().physics_frame
	print("settled: on_floor=", _player.is_on_floor(), " pos=", _player.global_position)


func _aim(from_pos: Vector3, target: Vector3, up_hint: Vector3) -> void:
	_player.velocity = Vector3.ZERO
	_player.global_position = from_pos
	var fwd := (target - from_pos).normalized()
	var back := -fwd
	var right := up_hint.cross(back)
	if right.length() < 0.001:
		right = Vector3(0, 0, -1)
	right = right.normalized()
	var up2 := back.cross(right).normalized()
	_player.set("_view_basis", Basis(right, up2, back))


func _set_fps(on: bool) -> void:
	_player.set("_fps", on)
	_player.get("_body").visible = not on


func _snap(file_name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(OUT + "/" + file_name)
	print("SHOT ", file_name, " err=", err, " size=", img.get_size())


func _run() -> void:
	# ---------- Shot 10: wide — new sky / galaxy band + rock ----------
	_set_fps(true)
	_aim(Vector3(8.0, 3.5, 11.0), Vector3(0, 0.5, -6.0), Vector3.UP)
	await _wait_real(0.9)
	_aim(_player.global_position, Vector3(0, 0.5, -6.0), Vector3.UP)
	await _wait_real(0.3)
	await _snap("shot10_wide_v3.png")
	_set_fps(false)

	# ---------- Shot 9: close surface TPS — vegetation + pebbles ----------
	_asteroid.call("seed_moss")
	_asteroid.set("air", 40.0)
	_asteroid.call("plant_potato")
	var pn := Vector3(0.25, 1.0, 0.15).normalized()
	var stand := (pn + Vector3(0.38, -0.12, 0.30)).normalized()
	var sh := float(_asteroid.call("surface_height", stand))
	_aim(stand * (sh + 2.4), pn * float(_asteroid.call("surface_height", pn)), stand)
	await _settle_on_floor()
	# Re-aim now that the smoothed up has converged to the local radial.
	var target := pn * float(_asteroid.call("surface_height", pn)) + pn * 0.2
	_aim(_player.global_position, target, _player.get("gravity_up"))
	await _wait_real(0.6)
	_aim(_player.global_position, target, _player.get("gravity_up"))
	await _wait_real(0.3)
	await _snap("shot9_surface_v3.png")

	# ---------- Shot 11: interior, FPS, looking out of the window ----------
	_set_fps(true)
	_aim(Vector3(2.7, 0, 0), Vector3(5.8, 0.7, 0), Vector3(1, 0, 0))
	await _settle_on_floor()
	_aim(_player.global_position, Vector3(5.8, 0.7, 0), _player.get("gravity_up"))
	await _wait_real(0.6)
	_aim(_player.global_position, Vector3(5.8, 0.7, 0), _player.get("gravity_up"))
	await _wait_real(0.3)
	await _snap("shot11_interior_v3.png")
	_set_fps(false)

	print("ALL V3 SHOTS DONE")
	get_tree().quit()
