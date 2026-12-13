extends Node
## TEMPORARY functional check harness for the Phase 1.9 pass.
## Instances the real main scene and verifies, with real physics:
## landing on the shell, moss -> air growth, potato -> gas growth,
## gas burn -> asteroid movement, plus the new avatar systems (face
## variant switching, blink lid, sole-thruster material).
## Run headless:
##   godot --headless --path . res://tools_shots/func_check.tscn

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


func _wait_phys(sec: float) -> void:
	var frames := int(sec * 60.0)
	for i in frames:
		await get_tree().physics_frame


func _run() -> void:
	# --- Landing: drop the player just above the shell. ---
	# Same landing spot the Phase 1.7 harness proved (a settle-friendly
	# shoulder next to the potato patch, not the crater-rim potato dir).
	var pn := Vector3(0.25, 1.0, 0.15).normalized()
	var dir := (pn + Vector3(0.38, -0.12, 0.30)).normalized()
	var sh := float(_asteroid.call("surface_height", dir))
	_player.velocity = Vector3.ZERO
	_player.global_position = dir * (sh + 2.2)
	var i := 0
	while not _player.is_on_floor() and i < 400:
		await get_tree().physics_frame
		i += 1
	# Rest-based landing check: wait until the position is stable,
	# then compare the rest distance against surface_height at the
	# rest direction (+ capsule half height 0.6). Note: is_on_floor()
	# is spot-dependent on this shell (steep crater-rim faces can
	# wedge the capsule without a floor-classified contact — a
	# pre-existing Phase 1.5+ terrain trait, unchanged by 1.9), so it
	# is reported for information, not asserted.
	var prev := _player.global_position
	var stable := 0
	for k in 240:
		await get_tree().physics_frame
		if _player.global_position.distance_to(prev) < 0.0005:
			stable += 1
			if stable >= 20:
				break
		else:
			stable = 0
		prev = _player.global_position
	var rest_dir := (_player.global_position - _asteroid.global_position).normalized()
	var dist := _player.global_position.distance_to(_asteroid.global_position)
	var expect := float(_asteroid.call("surface_height", rest_dir)) + 0.6
	print("FUNC landing: rested=", stable >= 20, " center_dist=", snappedf(dist, 0.01),
		" expected=", snappedf(expect, 0.01), " diff=", snappedf(absf(dist - expect), 0.01),
		" (on_floor=", _player.is_on_floor(), ")")

	# --- Moss -> air. ---
	_asteroid.call("seed_moss")
	await _wait_phys(3.0)
	print("FUNC air after moss 3s: ", snappedf(float(_asteroid.get("air")), 0.01))

	# --- Potato -> gas. ---
	_asteroid.set("air", 40.0)
	_asteroid.call("plant_potato")
	await _wait_phys(3.0)
	print("FUNC gas after potato 3s: ", snappedf(float(_asteroid.get("gas")), 0.01))

	# --- Burn gas -> the rock moves. ---
	_asteroid.set("gas", 30.0)
	var before := _asteroid.global_position
	_asteroid.call("burn_gas")
	await _wait_phys(1.0)
	var moved := _asteroid.global_position.distance_to(before)
	print("FUNC rock moved in 1s: ", snappedf(moved, 0.01), " m")

	# --- Avatar systems (Phase 1.9). ---
	_player.call("set_face_variant", 1)
	var girl_ok: bool = _player.get("_locks").visible and not _player.get("_horns").visible
	_player.call("set_face_variant", 2)
	var monster_ok: bool = _player.get("_horns").visible and not _player.get("_locks").visible
	_player.call("set_face_variant", 0)
	print("FUNC face variants: girl_locks=", girl_ok, " monster_horns=", monster_ok)
	_player.call("_set_eyes_closed", true)
	var lid_on: bool = _player.get("_lid").visible
	_player.call("_set_eyes_closed", false)
	print("FUNC blink lid: visible_when_closed=", lid_on,
		" hidden_when_open=", not _player.get("_lid").visible)
	var thruster: StandardMaterial3D = _player.get("_thruster_mat")
	print("FUNC thruster mat: ", thruster != null,
		" emission=", thruster.emission if thruster != null else Color.BLACK,
		" energy=", thruster.emission_energy_multiplier if thruster != null else -1.0)
	var emblem: StandardMaterial3D = _player.get("_emblem_mat")
	print("FUNC emblem: has_texture=", emblem != null and emblem.albedo_texture != null)

	# --- Hagoromo ribbons + furisode sleeves (Phase 2.1). ---
	var hag: Array = _player.get("_hag_meshes")
	print("FUNC hagoromo: ribbons=", hag.size())
	if hag.size() == 2:
		var mesh0 := hag[0] as ArrayMesh
		var v_before := (mesh0.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		# Drift far from the rock with a steady velocity: the ribbons
		# must stream and keep moving between the two samples.
		_player.global_position = Vector3(30, 6, 0)
		_player.velocity = Vector3(-4.0, 1.0, 0.0)
		await _wait_phys(0.5)
		_player.velocity = Vector3(-4.0, 1.0, 0.0)
		await _wait_phys(0.1)
		var v_after := (mesh0.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		var moved_max := 0.0
		if v_before.size() == v_after.size():
			for vi in v_before.size():
				moved_max = maxf(moved_max, v_before[vi].distance_to(v_after[vi]))
		print("FUNC hagoromo: verts_per_ribbon=", v_after.size(),
			" max_vertex_move_in_0.1s=", snappedf(moved_max, 0.001))
	var slv_l: Node3D = _player.get("_sleeve_l")
	var slv_r: Node3D = _player.get("_sleeve_r")
	print("FUNC sleeves: l=", slv_l != null, " r=", slv_r != null,
		" ang_l=", slv_l.rotation if slv_l != null else Vector3.ZERO,
		" ang_r=", slv_r.rotation if slv_r != null else Vector3.ZERO)

	print("FUNC CHECK DONE")
	get_tree().quit()
