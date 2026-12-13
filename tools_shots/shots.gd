extends Node
## TEMPORARY screenshot harness for the Cosmo Skirt Phase 1 prototype.
## Not part of the game: it instances the real main scene, drives the
## player / asteroid from code, and saves viewport PNGs into res://shots/.
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots.tscn

const OUT := "res://shots"

var _main: Node
var _player: CharacterBody3D
var _asteroid: Node3D
var _hud: CanvasLayer


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_asteroid = _main.get("_asteroid")
	_hud = _main.get("_hud")
	_run()


func _wait_real(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _settle_on_floor(max_frames: int = 300) -> void:
	var i := 0
	while not _player.is_on_floor() and i < max_frames:
		await get_tree().physics_frame
		i += 1
	for j in 6:
		await get_tree().physics_frame
	print("settled: on_floor=", _player.is_on_floor(), " pos=", _player.global_position)


## Teleport the player and set its view basis (mirrors player.gd's math).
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
	# ---------- Shot 1: half-star sky boundary, drifting ----------
	_hud.visible = false
	_set_fps(false)
	_aim(Vector3(20, 2.5, 0), Vector3(0, 0.5, 0), Vector3.UP)
	await _wait_real(0.8)
	await _snap("shot1_sky.png")

	# ---------- Shot 5: FPS from the astronaut's eyes ----------
	_set_fps(true)
	_aim(Vector3(16, 2, 0), Vector3(0, 0, 0), Vector3.UP)
	await _wait_real(0.6)
	await _snap("shot5_fps.png")
	_set_fps(false)

	# ---------- Shot 2: TPS on the surface, looking toward the window ----------
	var n := Vector3(1.0, 0.75, 0.55).normalized()
	_aim(n * 7.6, Vector3(5.5, 0.7, 0), n)
	await _settle_on_floor()
	_aim(_player.global_position, Vector3(5.5, 0.7, 0), _player.get("gravity_up"))
	await _wait_real(0.3)
	await _snap("shot2_surface.png")

	# ---------- Shot 3: interior, FPS (room is too small for the TPS rig) ----------
	_set_fps(true)
	_aim(Vector3(2.7, 0, 0), Vector3(5.8, 0.7, 0), Vector3(1, 0, 0))
	await _settle_on_floor()
	_aim(_player.global_position, Vector3(5.8, 0.7, 0), _player.get("gravity_up"))
	await _wait_real(0.3)
	await _snap("shot3_interior.png")
	_set_fps(false)

	# ---------- Shot 4: ecosystem loop + HUD ----------
	_hud.visible = true
	_aim(Vector3(24, 4, 0), Vector3(0, 0, 0), Vector3.UP)  # park far away, drifting
	_hud.call("set_status", _asteroid.call("seed_moss"))
	Engine.time_scale = 8.0
	await _wait_real(2.6)  # air ~ +2/s * 8 * 2.6 ~= 41
	_hud.call("set_status", _asteroid.call("plant_potato"))
	await _wait_real(2.2)  # gas ~ +1.5/s * 8 * 2.2 ~= 26
	Engine.time_scale = 1.0
	print("ECO air=", _asteroid.get("air"), " gas=", _asteroid.get("gas"),
		" moss=", _asteroid.get("moss_seeded"), " potato=", _asteroid.get("potato_planted"))

	var pn := Vector3(0.25, 1.0, 0.15).normalized()
	var patch_pos := pn * 6.1
	var n2 := Vector3(0.85, 0.72, 0.38).normalized()
	_aim(n2 * 7.6, patch_pos, n2)
	await _settle_on_floor()
	_aim(_player.global_position, patch_pos, _player.get("gravity_up"))
	await _wait_real(0.3)
	await _snap("shot4_hud.png")

	print("ALL SHOTS DONE")
	get_tree().quit()
