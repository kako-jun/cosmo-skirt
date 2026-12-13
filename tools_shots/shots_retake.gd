extends Node
## TEMPORARY retake harness: re-shoots shot2 (window on the surface) and
## shot4 (HUD + greenery) with the subject offset from the TPS centre so
## the astronaut's body does not occlude it. See shots.gd for the main run.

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


## Aim so `subject` sits beside the astronaut instead of behind the body:
## aim at a point offset sideways from the subject.
func _aim_offset(subject: Vector3, side: float) -> void:
	var pos := _player.global_position
	var up: Vector3 = _player.get("gravity_up")
	var fwd0 := (subject - pos).normalized()
	var right := up.cross(-fwd0).normalized()
	_aim(pos, subject + right * side, up)


func _snap(file_name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(OUT + "/" + file_name)
	print("SHOT ", file_name, " err=", err, " size=", img.get_size())


func _run() -> void:
	# ---------- Shot 2 retake: stand close to the window, offset aim ----------
	_hud.visible = false
	var win_exit := Vector3(5.94, 0.76, 0)
	var n := Vector3(0.99, 0.51, 0.22).normalized()
	_aim(n * 7.4, win_exit, n)
	await _settle_on_floor()
	_aim_offset(win_exit, 1.1)
	await _wait_real(0.3)
	await _snap("shot2_surface.png")

	# ---------- Shot 4 retake: eco loop, patch beside the astronaut ----------
	_hud.visible = true
	_aim(Vector3(24, 4, 0), Vector3(0, 0, 0), Vector3.UP)
	_hud.call("set_status", _asteroid.call("seed_moss"))
	Engine.time_scale = 8.0
	await _wait_real(2.2)
	_hud.call("set_status", _asteroid.call("plant_potato"))
	await _wait_real(1.8)
	Engine.time_scale = 1.0
	print("ECO air=", _asteroid.get("air"), " gas=", _asteroid.get("gas"))

	var pn := Vector3(0.25, 1.0, 0.15).normalized()
	var patch_pos := pn * 6.1
	var n2 := Vector3(0.85, 0.72, 0.38).normalized()
	_aim(n2 * 7.6, patch_pos, n2)
	await _settle_on_floor()
	_aim_offset(patch_pos, 1.4)
	await _wait_real(0.3)
	await _snap("shot4_hud.png")

	print("RETAKES DONE")
	get_tree().quit()
