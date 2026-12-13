extends Node
## Screenshot harness for the Issue #1 controls remake.
## Instances the real main scene and takes:
##  - shot32: the player walking on the rock's surface in TPS under
##    the transparent-ground model. Staged like the proven Phase 1.7
##    TPS shot: stand on the shoulder by the potato patch, aim along
##    the surface toward the patch (yaw/pitch set in the facet frame
##    with the player's own derivation math), then walk forward.
##  - shot33: the uchumushi-field shift — the player drifts off the
##    rock and shifts; snapped a few frames later so the additive
##    streak and the mote burst still hang in space.
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v10.tscn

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


func _wait_phys(sec: float) -> void:
	for i in int(sec * 60.0):
		await get_tree().physics_frame


func _snap(file_name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(OUT + "/" + file_name)
	var sum := 0.0
	var cnt := 0
	var sz := img.get_size()
	for y in range(0, sz.y, 12):
		for x in range(0, sz.x, 12):
			var px := img.get_pixel(x, y)
			sum += 0.333 * (px.r + px.g + px.b)
			cnt += 1
	print("SHOT ", file_name, " err=", err, " size=", sz,
		" mean_lum=", snappedf(sum / maxf(cnt, 1.0), 0.001))


func _run() -> void:
	_hud.visible = false
	_asteroid.set("drift_velocity", Vector3.ZERO)

	# --- shot32: walking on the surface (transparent ground, TPS). ---
	_asteroid.call("seed_moss")
	_asteroid.set("air", 40.0)
	_asteroid.call("plant_potato")
	var pn := Vector3(0.25, 1.0, 0.15).normalized()
	var dir := (pn + Vector3(0.38, -0.12, 0.30)).normalized()
	var sh := float(_asteroid.call("surface_height", dir))
	_player.velocity = Vector3.ZERO
	_player.global_position = _asteroid.global_position + dir * (sh + 1.2)
	await _wait_phys(2.0)  # Land, settle, facet rebase finishes.
	var target := _asteroid.global_position \
		+ pn * float(_asteroid.call("surface_height", pn)) + pn * 0.2
	var fwd := (target - _player.global_position).normalized()
	var fb: Basis = _player.get("_facet_basis")
	var l := (fb.inverse() * fwd).normalized()
	_player.set("_pitch", asin(clampf(l.y, -1.0, 1.0)))
	_player.set("_yaw", atan2(-l.x, -l.z))
	_player.call("set_input_override", Vector3(0, 0, -1), true)
	await _wait_phys(0.3)  # Stride + hagoromo stream develop.
	await _wait_real(0.6)  # TPS camera settles behind the avatar.
	print("SHOT32 player=", _player.global_position,
		" cam=", (_player.get("_cam") as Camera3D).global_position)
	await _snap("shot32_controls_surface.png")
	_player.call("set_input_override", Vector3.ZERO, false)
	_player.velocity = Vector3.ZERO

	# --- shot33: the shift, caught while the streak is alive. ---
	_player.global_position = Vector3(17.0, 4.0, 3.0)
	_player.velocity = Vector3.ZERO
	await _wait_phys(0.5)  # Drift mode; camera settles.
	_asteroid.set("gas", 30.0)
	var ok: bool = _player.call("perform_shift")
	await get_tree().physics_frame
	await get_tree().physics_frame
	print("SHOT33 shift booked=", ok, " count=", _player.get("shift_count"),
		" pos=", _player.global_position)
	await _snap("shot33_shift.png")

	print("ALL SHOTS DONE")
	get_tree().quit()
