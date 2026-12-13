extends Node
## TEMPORARY screenshot harness for the Phase 1.5 visual pass.
## Instances the real main scene and saves 3 PNGs into res://shots/:
## surface TPS, interior, and a wide sky/asteroid shot.
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v2.tscn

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
	# ---------- Shot 8: wide — whole irregular rock + sky boundary ----------
	# FPS so the astronaut's body does not block the rock; eye on the
	# sunlit (+X/+Y) side, close enough for the silhouette to read.
	_set_fps(true)
	_aim(Vector3(-10.5, 9.0, 8.5), Vector3(0, 0, 0), Vector3.UP)
	await _wait_real(0.8)
	await _snap("shot8_wide_v2.png")
	_set_fps(false)

	# ---------- Shot 6: TPS standing on the displaced surface ----------
	var n := Vector3(0.4, 0.85, 0.45).normalized()
	var h := float(_asteroid.call("surface_height", n))
	_aim(n * (h + 2.4), n * h, n)
	await _settle_on_floor()
	# Look along the surface toward a neighbouring point so the lumpy,
	# textured ground curves away in frame.
	var n2 := (n + Vector3(-0.55, 0.1, 0.35)).normalized()
	var target := n2 * float(_asteroid.call("surface_height", n2))
	_aim(_player.global_position, target, _player.get("gravity_up"))
	await _wait_real(0.3)
	await _snap("shot6_surface_v2.png")

	# ---------- Shot 7: interior, FPS, looking out of the window ----------
	_set_fps(true)
	_aim(Vector3(2.7, 0, 0), Vector3(5.8, 0.7, 0), Vector3(1, 0, 0))
	await _settle_on_floor()
	_aim(_player.global_position, Vector3(5.8, 0.7, 0), _player.get("gravity_up"))
	await _wait_real(0.3)
	await _snap("shot7_interior_v2.png")
	_set_fps(false)

	print("ALL V2 SHOTS DONE")
	get_tree().quit()
