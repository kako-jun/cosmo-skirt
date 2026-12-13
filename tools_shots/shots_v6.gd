extends Node
## TEMPORARY screenshot harness for the Phase 1.9 kimono-suit pass.
## Instances the real main scene and saves into res://shots/:
## - shot22_kimono_back.png: TPS gameplay camera behind the avatar on
##   the rock — kimono silhouette + square back emblem readable.
## - shot23_kimono_front.png: zero-G front three-quarter close-up —
##   crossed collar, obi, illustrated face through the visor.
## - shot24_soles.png: drifting, camera low behind — boot-sole
##   thrusters glowing.
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v6.tscn

const OUT := "res://shots"

var _main: Node
var _player: CharacterBody3D
var _asteroid: Node3D
var _hud: CanvasLayer
var _cam: Camera3D


func _ready() -> void:
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_asteroid = _main.get("_asteroid")
	_hud = _main.get("_hud")
	_hud.visible = false
	_cam = Camera3D.new()
	add_child(_cam)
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
	var err := img.save_png(OUT + "/" + file_name)
	print("SHOT ", file_name, " err=", err, " size=", img.get_size())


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


func _run() -> void:
	# ---------- Shot 22: TPS back view on the rock ----------
	_asteroid.call("seed_moss")
	_asteroid.set("air", 40.0)
	_asteroid.call("plant_potato")
	var pn := Vector3(0.25, 1.0, 0.15).normalized()
	var stand := (pn + Vector3(0.38, -0.12, 0.30)).normalized()
	var sh := float(_asteroid.call("surface_height", stand))
	_aim(stand * (sh + 2.4), pn * float(_asteroid.call("surface_height", pn)), stand)
	# Settle: wait until the player rests (position stabilises).
	var prev := _player.global_position
	for i in 300:
		await get_tree().physics_frame
		if i % 20 == 0:
			if _player.global_position.distance_to(prev) < 0.002 and i > 40:
				break
			prev = _player.global_position
	var target := _player.global_position + (stand - pn) * 3.0
	_aim(_player.global_position, target, _player.get("gravity_up"))
	await _wait_real(0.6)
	_aim(_player.global_position, target, _player.get("gravity_up"))
	await _wait_real(0.3)
	var vb2: Basis = _player.get("_view_basis")
	var up2v := vb2.y
	var back_cam := _player.global_position + vb2.z * 1.55 + up2v * 0.22
	_cam.look_at_from_position(back_cam, _player.global_position + up2v * 0.05, up2v)
	_cam.current = true
	await _wait_real(0.3)
	await _snap("shot22_kimono_back.png")

	# ---------- Shot 23: front three-quarter close-up (zero-G) ----------
	_player.set("_blink_timer", 99.0)  # Keep the eyes open for the portrait.
	var pdir := Vector3(0.3, 0.25, -0.9).normalized()
	var ppos := pdir * 18.0  # Outside the 13 m gravity field: pure drift.
	_aim(ppos, Vector3.ZERO, Vector3.UP)
	_player.velocity = Vector3.ZERO
	await _wait_real(1.2)  # Let the zero-G float pose open up.
	var vb: Basis = _player.get("_view_basis")
	var face := -vb.z
	var right := vb.x
	var upv := vb.y
	var cam_pos := ppos + face * 1.45 + right * 0.45 + upv * 0.08
	_cam.look_at_from_position(cam_pos, ppos + upv * 0.02, upv)
	_cam.current = true
	await _wait_real(0.4)
	await _snap("shot23_kimono_front.png")

	# ---------- Shot 24: boot soles while drifting ----------
	# Keep thrusting toward the rock so the sole glow stays bright;
	# camera sits low and behind, looking up at the feet.
	_player.velocity = face * 5.0
	await _wait_real(0.35)
	_player.velocity = face * 5.0
	var feet := _player.global_transform * Vector3(0, -0.55, 0)
	var cam2 := feet + vb.z * 0.50 - upv * 1.20 + right * 0.15
	_cam.look_at_from_position(cam2, feet + upv * 0.10, upv)
	_cam.current = true
	await _wait_real(0.15)
	await _snap("shot24_soles.png")

	print("ALL V6 SHOTS DONE")
	get_tree().quit()
