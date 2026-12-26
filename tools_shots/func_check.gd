extends Node
## Functional check harness (kept current per pass; Issue #1 latest).
## Instances the real main scene and verifies, with real physics:
## landing on the shell, moss -> air growth, potato -> gas growth,
## gas burn -> asteroid movement, the avatar systems (face variant
## switching, blink lid, sole-thruster material, hagoromo, sleeves),
## and the Issue #1 controls (transparent-ground facet, dash,
## uchumushi-field shift, touch zones / tool swipe).
## Run headless:
##   godot --headless --path . res://tools_shots/func_check.tscn

var _main: Node
var _player: CharacterBody3D
var _asteroid: Node3D
var _fails: Array = []  # Labels of failed `_ok` checks; any entry makes the exit code 1.


func _ready() -> void:
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_asteroid = _main.get("_asteroid")
	_run()


## Record a pass/fail check as an `ok=` value; a failure sets the exit code.
func _ok(label: String, cond: bool) -> void:
	print("FUNC ok ", label, " ok=", cond)
	if not cond:
		_fails.append(label)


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
	await _wait_phys(0.15)  # The lid wash fades in over BLINK_FADE (Issue #50).
	var lid_on: bool = _player.get("_lid").visible
	_player.call("_set_eyes_closed", false)
	await _wait_phys(0.15)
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

	# --- Front cloth + mask (this pass): the overlap panels are
	# static; the collar ribbons must be live (vertices move between
	# samples — the player is still drifting from the hagoromo check);
	# the black mask frame must exist with its annulus vertex count.
	var panels: Array = _player.get("_front_panel_meshes")
	var ribbons: Array = _player.get("_ribbon_meshes")
	print("FUNC front: panels=", panels.size(), " ribbons=", ribbons.size())
	if ribbons.size() == 2:
		# The headless renderer does not mirror streamed GPU updates in
		# surface_get_arrays(). Sample the actual position buffers instead.
		var paths: Array = _player.get("_ribbon_paths")
		var rib_before: Array[PackedVector3Array] = []
		for path in paths:
			var positions: PackedVector3Array = path["vertices"]
			rib_before.append(positions.duplicate())
		await _wait_phys(0.35)
		for si in 2:
			var ra: PackedVector3Array = paths[si]["vertices"]
			var rb: PackedVector3Array = rib_before[si]
			var rmove := 0.0
			if rb.size() == ra.size():
				for vi in rb.size():
					rmove = maxf(rmove, rb[vi].distance_to(ra[vi]))
			print("FUNC front ribbon ", si, ": verts=", ra.size(),
				" max_vertex_move_in_0.35s=", snappedf(rmove, 0.001))
	var mask_mi: MeshInstance3D = _player.get("_mask_mi")
	var mask_verts := 0
	if mask_mi != null and mask_mi.mesh != null:
		mask_verts = (mask_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	print("FUNC mask: present=", mask_mi != null, " verts=", mask_verts)

	# --- Chin framing (Phase 2.5): the mask hole's bottom edge must
	# be pulled in to 45 deg of polar angle (vs 50 at the top),
	# and each variant's face patch / lid must carry its pitch.
	if mask_mi != null and mask_mi.mesh != null:
		var mv := (mask_mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		var axis := Vector3.FORWARD
		var u := Vector3.RIGHT
		var w := axis.cross(u).normalized()
		var edge_bottom := 999.0
		var edge_top := 0.0
		for vi in 41:  # Ring 0 = the hole edge, 41 verts (segs 40 + wrap).
			var d := mv[vi].normalized()
			var polar := rad_to_deg(acos(clampf(d.dot(axis), -1.0, 1.0)))
			var down := d.dot(w) / maxf(sin(deg_to_rad(polar)), 0.001)
			if down > 0.9:
				edge_bottom = minf(edge_bottom, polar)
			if down < -0.9:
				edge_top = maxf(edge_top, polar)
		print("FUNC mask lip: edge_bottom_deg=", snappedf(edge_bottom, 0.01),
			" edge_top_deg=", snappedf(edge_top, 0.01))
	var patch_mi: MeshInstance3D = _player.get("_face_patch")
	var lid_mi: MeshInstance3D = _player.get("_lid")
	for fi in 3:
		_player.call("set_face_variant", fi)
		print("FUNC face pitch ", fi, ": patch_rot_x_deg=",
			snappedf(rad_to_deg(patch_mi.rotation.x), 0.01),
			" lid_rot_x_deg=", snappedf(rad_to_deg(lid_mi.rotation.x), 0.01))
	_player.call("set_face_variant", 0)

	# --- HUD (Issue #3): tapes, minimap, meters. ---
	await _check_hud()

	# --- Controls remake (Issue #1): transparent ground, dash, shift, touch. ---
	await _check_controls()

	print("FUNC CHECK DONE")
	print("FUNC summary: failed=", _fails)
	get_tree().quit(1 if not _fails.is_empty() else 0)


func _touch(idx: int, pos: Vector2, pressed: bool) -> InputEventScreenTouch:
	var t := InputEventScreenTouch.new()
	t.index = idx
	t.position = pos
	t.pressed = pressed
	return t


func _drag(idx: int, pos: Vector2, rel: Vector2) -> InputEventScreenDrag:
	var d := InputEventScreenDrag.new()
	d.index = idx
	d.position = pos
	d.relative = rel
	return d


func _check_controls() -> void:
	# Back to the rock; settle onto the surface — at the same
	# settle-friendly shoulder the landing check above proved. The
	# rock is still drifting from the burn test (it eases off over
	# ~20 s), which would keep a resting player's global position
	# permanently unstable, so stop the rock first.
	_asteroid.set("drift_velocity", Vector3.ZERO)
	_player.call("set_input_override", Vector3.ZERO, false)
	_player.velocity = Vector3.ZERO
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
	print("FUNC controls: settled=", stable >= 20,
		" in_gravity=", _player.get("in_gravity"),
		" facet_active=", _player.get("_facet_active"))

	# Let any facet rebase from the landing finish, then level the
	# view (pitch 0 = looking along the surface, not into the rock).
	await _wait_phys(1.0)
	_player.set("_pitch", 0.0)

	# Facet deadband: walk forward 0.5 s. The surface normal rotates
	# ~0.3 rad in that span — inside the 0.45 rebase threshold, so the
	# facet up (and with it the camera) must not move AT ALL, while the
	# player still covers ground and stays glued to the surface.
	var facet0: Vector3 = _player.get("_facet_up")
	_player.call("set_input_override", Vector3(0, 0, -1), true)
	var walk_start := _player.global_position
	await _wait_phys(0.5)
	var facet_ang := facet0.angle_to(_player.get("_facet_up"))
	var walked := _player.global_position.distance_to(walk_start)
	await _wait_phys(1.0)
	var wdir := (_player.global_position - _asteroid.global_position).normalized()
	var gap := _player.global_position.distance_to(_asteroid.global_position) \
		- float(_asteroid.call("surface_height", wdir))
	print("FUNC facet: angle_change_in_0.5s=", snappedf(facet_ang, 0.001),
		" walked_0.5s=", snappedf(walked, 0.01),
		" surface_gap_after_1.5s=", snappedf(gap, 0.01), " (capsule rest ~0.63 on the smoothed shell)")
	_player.call("set_input_override", Vector3.ZERO, false)
	_player.velocity = Vector3.ZERO
	await _wait_phys(0.3)

	# Ground dash: with forward held, a dashed 0.4 s must clearly
	# out-travel plain walking (~1.5 m) — the burst is sustained on
	# the ground so the walk lerp cannot eat it.
	_player.call("set_input_override", Vector3(0, 0, -1), true)
	var gd_start := _player.global_position
	var gd_ok: bool = _player.call("perform_dash")
	await _wait_phys(0.4)
	var gd_dist := _player.global_position.distance_to(gd_start)
	print("FUNC ground dash: ok=", gd_ok, " dist_in_0.4s=", snappedf(gd_dist, 0.01),
		" (plain walk ~1.5)")
	_player.call("set_input_override", Vector3.ZERO, false)
	_player.velocity = Vector3.ZERO
	await _wait_phys(0.3)

	# Facet rebase, proven: walk ~9 m (~75 deg of surface normal)
	# from a fresh spot far from the window. The facet MUST move
	# with the normal this time (it is not a no-op), and after the
	# walk stops it must settle inside the settle angle.
	_player.velocity = Vector3.ZERO
	var ldir := Vector3(-0.85, 0.35, -0.39).normalized()
	var lsh := float(_asteroid.call("surface_height", ldir))
	_player.global_position = _asteroid.global_position + ldir * (lsh + 1.2)
	await _wait_phys(1.5)
	var lup: Vector3 = _player.get("gravity_up")
	var lfwd_want := Vector3(-1.0, -0.3, -0.5)
	var lfwd := (lfwd_want - lup * lfwd_want.dot(lup)).normalized()
	var lfb: Basis = _player.get("_facet_basis")
	var ll := (lfb.inverse() * lfwd).normalized()
	_player.set("_pitch", asin(clampf(ll.y, -1.0, 1.0)))
	_player.set("_yaw", atan2(-ll.x, -ll.z))
	await _wait_phys(1.0)  # Any landing rebase finishes.
	var facet_start: Vector3 = _player.get("_facet_up")
	var view_fwd_start := -(_player.get("_view_basis") as Basis).z.normalized()
	_player.call("set_input_override", Vector3(0, 0, -1), true)
	await _wait_phys(2.2)
	_player.call("set_input_override", Vector3.ZERO, false)
	_player.velocity = Vector3.ZERO
	var facet_end: Vector3 = _player.get("_facet_up")
	await _wait_phys(1.2)  # Rebase settles while standing.
	var settle_ang := (_player.get("_facet_up") as Vector3).angle_to(_player.get("gravity_up"))
	var lgap := _player.global_position.distance_to(_asteroid.global_position) \
		- float(_asteroid.call("surface_height",
			(_player.global_position - _asteroid.global_position).normalized()))
	var view_fwd_end := -(_player.get("_view_basis") as Basis).z.normalized()
	print("FUNC facet rebase: facet_moved=", snappedf(facet_start.angle_to(facet_end), 0.01),
		" rad, settle_angle_after_stop=", snappedf(settle_ang, 0.001),
		" surface_gap=", snappedf(lgap, 0.01),
		" view_dir_drift_across_rebase=", snappedf(view_fwd_start.angle_to(view_fwd_end), 0.001),
		" rad (look direction must survive rebases)")

	# Dash in open drift: burst displacement + cooldown gate.
	_player.global_position = Vector3(30, 6, 0)
	_player.velocity = Vector3.ZERO
	await _wait_phys(0.2)
	_player.call("set_input_override", Vector3(0, 0, -1), true)
	var dash_start := _player.global_position
	var dash_ok: bool = _player.call("perform_dash")
	var dash_again: bool = _player.call("perform_dash")
	await _wait_phys(0.4)
	var dash_dist := _player.global_position.distance_to(dash_start)
	print("FUNC dash: ok=", dash_ok, " second_blocked=", not dash_again,
		" dist_in_0.4s=", snappedf(dash_dist, 0.01))
	_player.call("set_input_override", Vector3.ZERO, false)
	_player.velocity = Vector3.ZERO

	# Shift in open drift: no-hit aim ray -> full-range teleport,
	# potato gas is charged, cooldown engages.
	await _wait_phys(0.3)  # Let the TPS camera settle behind the player.
	_asteroid.set("gas", 30.0)
	var shift_start := _player.global_position
	var shift_ok: bool = _player.call("perform_shift")
	await _wait_phys(0.2)
	var shift_dist := _player.global_position.distance_to(shift_start)
	print("FUNC shift: ok=", shift_ok, " dist=", snappedf(shift_dist, 0.01),
		" gas_after=", snappedf(float(_asteroid.get("gas")), 0.01),
		" count=", _player.get("shift_count"),
		" second_blocked=", not _player.call("perform_shift"))
	_player.velocity = Vector3.ZERO

	# Surface-aimed shift: drift 16 m out, look straight at the rock,
	# shift — the player must stop SHORT of the surface (never inside
	# the rock), having actually arrived in the gravity field.
	await _wait_phys(1.2)  # Shift cooldown (1 s) clears.
	var adir := Vector3(0.3, 0.8, 0.2).normalized()
	_player.global_position = adir * 16.0
	_player.velocity = Vector3.ZERO
	var aback := adir
	var aright := Vector3.UP.cross(aback)
	if aright.length() < 0.001:
		aright = Vector3(0, 0, -1)
	aright = aright.normalized()
	var aup := aback.cross(aright).normalized()
	_player.set("_view_basis", Basis(aright, aup, aback))
	await _wait_phys(0.6)  # TPS camera settles behind the player.
	_asteroid.set("gas", 30.0)
	var count_before: int = _player.get("shift_count")
	var aim_ok: bool = _player.call("perform_shift")
	await _wait_phys(0.2)
	var acd := _player.global_position.distance_to(_asteroid.global_position)
	var asurf := float(_asteroid.call("surface_height",
		(_player.global_position - _asteroid.global_position).normalized()))
	print("FUNC shift aimed: ok=", aim_ok,
		" count_delta=", int(_player.get("shift_count")) - count_before,
		" center_dist=", snappedf(acd, 0.01),
		" clearance_over_surface=", snappedf(acd - asurf, 0.01), " (must be > 0.2)")
	_player.velocity = Vector3.ZERO

	# Gas-starved shift: refused at booking, nothing moves or counts.
	await _wait_phys(1.2)  # Cooldown clears.
	_asteroid.set("gas", 2.0)
	var starved_pos := _player.global_position
	var starved_count: int = _player.get("shift_count")
	var starved_ok: bool = _player.call("perform_shift")
	await _wait_phys(0.2)
	print("FUNC shift starved: booked=", starved_ok,
		" count_delta=", int(_player.get("shift_count")) - starved_count,
		" moved=", snappedf(_player.global_position.distance_to(starved_pos), 0.01))

	# Execution-time gas recheck: book with a full tank, then drain
	# it BEFORE the next physics frame executes the booking — the
	# shift must abort free (no move, no count, tank untouched).
	_player.global_position = Vector3(30, 6, 0)
	_player.velocity = Vector3.ZERO
	await _wait_phys(0.3)  # TPS camera settles behind the player.
	_asteroid.set("gas", 30.0)
	var drain_pos := _player.global_position
	var drain_count: int = _player.get("shift_count")
	var drain_booked: bool = _player.call("perform_shift")
	_asteroid.set("gas", 2.0)
	await _wait_phys(0.2)
	print("FUNC shift drained: booked=", drain_booked,
		" count_delta=", int(_player.get("shift_count")) - drain_count,
		" moved=", snappedf(_player.global_position.distance_to(drain_pos), 0.01),
		" gas_after=", snappedf(float(_asteroid.get("gas")), 0.01),
		" (uncharged: a 5.0 fare would show <= 0; +0.3 is passive potato gas at 1.5/s)")
	_player.velocity = Vector3.ZERO

	# Touch: left-half drag is the move stick; a two-finger downward
	# swipe on the right half fires the right hand's tool (stub).
	var vp := _player.get_viewport().get_visible_rect().size
	# The headless viewport is a 64x64 dummy where the hand icons would cover
	# the whole width; lay them out as on a real screen for the swipe.
	(_main.get("_hand_ui") as Node).set("vp_override", Vector2(1280, 720))
	_player.call("_input", _touch(0, Vector2(vp.x * 0.25, vp.y * 0.5), true))
	_player.call("_input", _drag(0, Vector2(vp.x * 0.25 + 60, vp.y * 0.5), Vector2(60, 0)))
	var stick: Vector2 = _player.get("_touch_move")
	_player.call("_input", _touch(0, Vector2(vp.x * 0.25 + 60, vp.y * 0.5), false))
	print("FUNC touch move stick: x=", snappedf(stick.x, 0.01), " (expect ~0.67)")
	_player.call("_input", _touch(1, Vector2(vp.x * 0.75, vp.y * 0.40), true))
	_player.call("_input", _touch(2, Vector2(vp.x * 0.80, vp.y * 0.42), true))
	_player.call("_input", _drag(1, Vector2(vp.x * 0.75, vp.y * 0.40 + 110), Vector2(0, 110)))
	_player.call("_input", _drag(2, Vector2(vp.x * 0.80, vp.y * 0.42 + 110), Vector2(0, 110)))
	_player.call("_input", _touch(1, Vector2(vp.x * 0.75, vp.y * 0.40 + 110), false))
	_player.call("_input", _touch(2, Vector2(vp.x * 0.80, vp.y * 0.42 + 110), false))
	print("FUNC touch tool swipe: count=", _player.get("tool_use_count"),
		" hand=", _player.get("last_tool_hand"))
	(_main.get("_hand_ui") as Node).set("vp_override", Vector2.ZERO)


## Hand tools (Issue #9): state, long press, ring pick, claim, fades, keys.
func _check_hand_tools() -> void:
	var hui: Node = _main.get("_hand_ui")
	var HT = load("res://hand_tools.gd")
	var SF = load("res://sf_tool.gd")
	var hvs = load("res://hud_view.gd")
	print("FUNC tools: count=", SF.COUNT, " names=", SF.NAMES, " start_left=", HT.tool_of("left"),
		" start_right=", HT.tool_of("right"), " (all held from the start)")
	# The settings popup the gear test opened must not own input here.
	# (The gear test queued a click that opens it a frame later.)
	var setui := _settings_ui()
	for k in 3:
		await get_tree().process_frame
	if setui != null:
		setui.call("close_popup")
	hui.set("vp_override", Vector2(800, 360))
	var sl: Rect2 = hui.call("slot_rect", "left")
	var sr: Rect2 = hui.call("slot_rect", "right")
	var changes := []
	hui.connect("tool_changed", func(h: String, i: int) -> void: changes.append([h, i]))
	# Touch long press on the left icon, drag onto item 3, release: left holds 3.
	var lc: Vector2 = sl.get_center()
	hui.call("_input", _touch(11, lc, true))
	var claimed: bool = hui.get("_ptr_kind") == "touch"
	await _wait_phys(0.1)
	var open_early: bool = hui.call("ring_open")
	await _wait_phys(0.45)
	var open_held: bool = hui.call("ring_open")
	var items: PackedVector2Array = hui.call("ring_centers", "left")
	hui.call("_input", _drag(11, items[3], Vector2.ZERO))
	var hov: int = hui.get("hover")
	await _wait_phys(0.2)
	var ring_a_open := float(hui.get("_ring_a"))
	hui.call("_input", _touch(11, items[3], false))
	print("FUNC tools long press: claimed=", claimed, " open_at_0.1s=", open_early, " open_at_0.55s=", open_held,
		" hover=", hov, " ring_alpha_open=", snappedf(ring_a_open, 0.01), " left_now=", HT.tool_of("left"),
		" right_untouched=", HT.tool_of("right"), " changes=", changes)
	_ok("long press opens only after the threshold, drag+release picks", claimed and not open_early and open_held \
		and hov == 3 and HT.tool_of("left") == 3 and HT.tool_of("right") == 1 and changes == [["left", 3]])
	await _wait_phys(0.05)
	var fade_mid := float(hui.get("_slot_a")["left"])
	await _wait_phys(0.5)
	print("FUNC tools fades: ring_closed=", not hui.call("ring_open"), " ring_alpha_after=", snappedf(float(hui.get("_ring_a")), 0.01),
		" slot_alpha_mid=", snappedf(fade_mid, 0.01), " icon_shown_left=", hui.get("_shown")["left"],
		" slot_alpha_end=", snappedf(float(hui.get("_slot_a")["left"]), 0.01), " (icon dims out then in, no pop)")
	# A short tap opens nothing and changes nothing.
	var before: int = HT.tool_of("right")
	hui.call("_input", _touch(12, sr.get_center(), true))
	await _wait_phys(0.1)
	hui.call("_input", _touch(12, sr.get_center(), false))
	print("FUNC tools tap: ring_open=", hui.call("ring_open"), " right_unchanged=", HT.tool_of("right") == before)
	_ok("short tap changes nothing", not hui.call("ring_open") and HT.tool_of("right") == before)
	# Release away from every item closes the ring and changes nothing; the
	# same tool can be held in both hands (right picks what left holds).
	hui.call("_input", _touch(13, sr.get_center(), true))
	await _wait_phys(0.5)
	var open_r: bool = hui.call("ring_open")
	var ri: PackedVector2Array = hui.call("ring_centers", "right")
	hui.call("_input", _drag(13, ri[0] + Vector2(0, -80), Vector2.ZERO))
	var hov_away: int = hui.get("hover")
	hui.call("_input", _touch(13, ri[0] + Vector2(0, -80), false))
	var unchanged: bool = HT.tool_of("right") == before
	hui.call("_input", _touch(14, sr.get_center(), true))
	await _wait_phys(0.5)
	hui.call("_input", _drag(14, ri[3], Vector2.ZERO))
	hui.call("_input", _touch(14, ri[3], false))
	print("FUNC tools release: open=", open_r, " hover_away=", hov_away, " away_keeps_tool=", unchanged,
		" same_tool_both_hands=", HT.tool_of("left") == 3 and HT.tool_of("right") == 3)
	_ok("release off every item keeps the tool", open_r and hov_away == -1 and unchanged)
	_ok("both hands can hold the same tool", HT.tool_of("left") == 3 and HT.tool_of("right") == 3)
	# Claim: a press on an icon is the HUD's; a press elsewhere is not.
	hui.call("_input", _touch(15, sl.end + Vector2(200, -20), true))
	var elsewhere: bool = hui.get("_ptr_kind") == ""
	hui.call("_input", _touch(15, sl.end + Vector2(200, -20), false))
	hui.call("_input", _touch(16, sr.get_center(), true))
	var claimed_r: bool = hui.get("_ptr_kind") == "touch"
	hui.call("_input", _touch(16, sr.get_center(), false))
	print("FUNC tools claim: icon_claimed=", claimed_r, " elsewhere_not_claimed=", elsewhere)
	_ok("icon touch claimed, other touch not", claimed_r and elsewhere)
	# Keys: hold Z, wait, press 2 -> left holds tool 1; release Z.
	var kz := InputEventKey.new()
	kz.keycode = KEY_Z
	kz.pressed = true
	hui.call("_input", kz)
	await _wait_phys(0.5)
	var open_key: bool = hui.call("ring_open")
	var k2 := InputEventKey.new()
	k2.keycode = KEY_2
	k2.pressed = true
	hui.call("_input", k2)
	var after_key: int = HT.tool_of("left")
	var closed_on_pick: bool = not hui.call("ring_open")
	var kzu := InputEventKey.new()
	kzu.keycode = KEY_Z
	kzu.pressed = false
	hui.call("_input", kzu)
	print("FUNC tools keys: open_after_hold=", open_key, " left_after_key_2=", after_key, " closed_on_pick=", closed_on_pick,
		" idle_after_release=", hui.get("_ptr_kind") == "")
	_ok("Z hold opens the ring, key 2 picks tool 1", open_key and after_key == 1 and closed_on_pick and hui.get("_ptr_kind") == "")
	# The two-finger swipe uses the hand's current tool (names its tool).
	print("FUNC tools swipe: names=", SF.tool_name(HT.tool_of("right")), "/", SF.tool_name(HT.tool_of("left")))
	hui.set("vp_override", Vector2.ZERO)
	# Pure ring geometry at 800x360 (left hand): items on a circle of RING_R.
	var gl: PackedVector2Array = hvs.ring_item_centers(sl, true, 4)
	var on_circle := true
	for g in gl:
		on_circle = on_circle and absf(g.distance_to(sl.get_center()) - hvs.RING_R) < 0.01
	_ok("ring items on a circle of RING_R", on_circle)
	print("FUNC tools ring geometry: on_circle=", on_circle, " item0_above=", gl[0].x == sl.get_center().x and gl[0].y < sl.get_center().y,
		" fan_toward_centre=", gl[3].x > gl[0].x)
	HT.set_tool("left", 0)
	HT.set_tool("right", 1)
	if setui != null:
		setui.call("close_popup")
	await _check_hand_events()


## The same checks through the real input path (Input.parse_input_event, as
## settings_ui.gd replays clicks): the hand-tool layer must see icon touches
## and keys before the player does.
func _real_touch(idx: int, pos: Vector2, pressed: bool, canceled: bool = false) -> void:
	var t := InputEventScreenTouch.new()
	t.index = idx
	t.position = get_viewport().get_final_transform() * pos
	t.pressed = pressed
	t.canceled = canceled
	Input.parse_input_event(t)


func _real_drag(idx: int, pos: Vector2) -> void:
	var d := InputEventScreenDrag.new()
	d.index = idx
	d.position = get_viewport().get_final_transform() * pos
	Input.parse_input_event(d)


func _real_key(code: Key, pressed: bool) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.physical_keycode = code
	k.pressed = pressed
	Input.parse_input_event(k)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _check_hand_events() -> void:
	var hui: Node = _main.get("_hand_ui")
	var HT = load("res://hand_tools.gd")
	hui.set("vp_override", Vector2(800, 360))
	HT.set_tool("left", 0)
	HT.set_tool("right", 1)
	var sl: Rect2 = hui.call("slot_rect", "left")
	var sr: Rect2 = hui.call("slot_rect", "right")
	var away := Vector2(400, 100)
	# (ii)+(iii) A touch on the left icon is the HUD's and never reaches the
	# player, which comes later in the input order; one away from the icons does.
	_real_touch(21, sl.get_center(), true)
	await _frames(3)
	var claimed: bool = hui.get("_ptr_kind") == "touch"
	var leaked: bool = not (_player.get("_touches") as Dictionary).is_empty()
	print("FUNC input icon touch: hud_claimed=", claimed, " player_touches=", _player.get("_touches"))
	_ok("real touch on an icon is claimed and does not leak to the player", claimed and not leaked)
	# A second finger on the other icon is swallowed too (no look drag starts).
	_real_touch(22, sr.get_center(), true)
	await _frames(3)
	var swallowed: bool = (hui.get("_extra_ids") as Dictionary).has(22) and (_player.get("_touches") as Dictionary).is_empty()
	_ok("second finger on an icon is swallowed, nothing reaches the player", swallowed)
	# A second finger away from the icons still reaches the player.
	_real_touch(23, away, true)
	await _frames(3)
	var reached: bool = (_player.get("_touches") as Dictionary).has(23)
	_ok("second finger away from the icons reaches the player", reached)
	_real_touch(23, away, false)
	_real_touch(22, sr.get_center(), false)
	_real_touch(21, sl.get_center(), false)
	await _frames(3)
	_ok("all presses released: hud idle, no leftovers", hui.get("_ptr_kind") == "" \
		and (hui.get("_extra_ids") as Dictionary).is_empty() and (_player.get("_touches") as Dictionary).is_empty())
	# A cancelled touch while hovering an item closes without changing anything.
	_real_touch(24, sr.get_center(), true)
	await _wait_phys(0.5)
	var ri: PackedVector2Array = hui.call("ring_centers", "right")
	_real_drag(24, ri[2])
	await _frames(3)
	var hov_c: int = hui.get("hover")
	_real_touch(24, ri[2], false, true)
	await _frames(3)
	print("FUNC input cancel: hovered=", hov_c, " right_now=", HT.tool_of("right"))
	_ok("cancelled touch over an item closes without a pick", hov_c == 2 and HT.tool_of("right") == 1 and not hui.call("ring_open"))
	# Z held through the real key path: opens, 3 picks, release ends it.
	_real_key(KEY_Z, true)
	await _wait_phys(0.5)
	var open_z: bool = hui.call("ring_open")
	_real_key(KEY_3, true)
	await _frames(3)
	var picked: int = HT.tool_of("left")
	_real_key(KEY_3, false)
	_real_key(KEY_Z, false)
	await _frames(3)
	print("FUNC input keys: open=", open_z, " left_after_3=", picked)
	_ok("real key Z hold opens the ring and 3 picks tool 2", open_z and picked == 2 and hui.get("_ptr_kind") == "")
	# Losing focus with the ring open (Z still held) closes it, no pick.
	_real_key(KEY_Z, true)
	await _wait_phys(0.5)
	var open_f: bool = hui.call("ring_open")
	hui.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var closed_f: bool = not hui.call("ring_open") and hui.get("_ptr_kind") == ""
	_real_key(KEY_Z, false)
	await _frames(2)
	_ok("focus loss closes the ring without a pick", open_f and closed_f and HT.tool_of("left") == 2)
	hui.set("vp_override", Vector2.ZERO)
	HT.set_tool("left", 0)
	HT.set_tool("right", 1)


func _settings_ui() -> Node:
	for n in _main.get_children():
		if n.has_method("open_popup"):
			return n
	return null


func _check_hud() -> void:
	var hud = _main.get("_hud")
	var view = hud.get("_view") if hud != null else null
	print("FUNC hud: view_present=", view != null)
	if view == null:
		return
	# Direction math against the world frame (inner = -Z, outer = +Z,
	# along-hem = +/-X, up = +Y), via the view script's static helpers.
	var hv = load("res://hud_view.gd")
	print("FUNC hud azimuth: inner=", snappedf(float(hv.azimuth_of(Vector3(0, 0, -1))), 0.01),
		" hem_plus=", snappedf(float(hv.azimuth_of(Vector3(1, 0, 0))), 0.01),
		" outer=", snappedf(float(hv.azimuth_of(Vector3(0, 0, 1))), 0.01),
		" hem_minus=", snappedf(float(hv.azimuth_of(Vector3(-1, 0, 0))), 0.01))
	print("FUNC hud elevation: up=", snappedf(float(hv.elevation_of(Vector3(0, 1, 0))), 0.01),
		" level=", snappedf(float(hv.elevation_of(Vector3(0, 0, -1))), 0.01),
		" down=", snappedf(float(hv.elevation_of(Vector3(0, -1, 0))), 0.01))
	# Gear tap area: a touch on the top-left gear is claimed by the settings
	# layer (so it never reaches the look/move zones); a point away from the gear is not.
	var sui0 := _settings_ui()
	var vp_t := get_viewport().get_visible_rect().size
	var gr: Rect2 = sui0.call("gear_rect", Vector4.ZERO)
	var gear_pos: Vector2 = sui0.get("_gear").position
	sui0.call("_input", _touch(7, gr.get_center(), true))
	var claimed_gear: bool = (sui0.get("_touch_ids") as Dictionary).has(7)
	sui0.call("_input", _touch(7, gr.get_center(), false))
	sui0.call("_input", _touch(8, Vector2(gr.end.x + 400.0, 32.0), true))
	var claimed_old: bool = (sui0.get("_touch_ids") as Dictionary).has(8)
	sui0.call("_input", _touch(8, Vector2(gr.end.x + 400.0, 32.0), false))
	print("FUNC hud gear tap: control_at_gear_rect=", gear_pos == gr.position, " claimed_top_left=", claimed_gear,
		" claimed_elsewhere_top=", claimed_old, " (viewport ", vp_t, ")")
	# Layout: all HUD blocks (incl. the reserved bottom band) must never
	# overlap, in every layout, without and with a safe-area inset. The inset
	# (left 30, top 40, right 30, bottom 20 = notch + rounded corners) is
	# applied as is on landscape; on a phone under 480 wide in portrait the
	# side insets are 0 (real portrait phones have none; the 250-wide status
	# column cannot fit a 360 screen minus 60).
	var vps := [Vector2(1280, 720), Vector2(720, 1280), Vector2(800, 360),
		Vector2(360, 800), Vector2(933, 420), Vector2(420, 933), Vector2(667, 360)]
	for vp in vps:
		for with_inset in [false, true]:
			var inset := Vector4.ZERO
			if with_inset:
				inset = Vector4(30, 40, 30, 20) if vp.x >= 480.0 else Vector4(0, 40, 0, 20)
			var r: Dictionary = view.call("layout_rects", vp, inset)
			var sui := _settings_ui()
			var gear_same: bool = sui.call("gear_rect", inset) == r["gear"]
			var pop: Rect2 = sui.call("popup_rect", vp, inset, sui.get("_panel").get_combined_minimum_size())
			var popup_ok := Rect2(Vector2.ZERO, vp).encloses(pop) and not pop.intersects(r["gear"] as Rect2)
			# Opening the popup dims the HUD, so the popup only has to be on screen
			# and clear of the gear (it is not checked against the other blocks).
			var safe := Rect2(Vector2(inset.x, inset.y), vp - Vector2(inset.x + inset.z, inset.y + inset.w))
			var hv_node = hud.get("_help_view")
			var keys := ["htape", "vtape", "minimap", "meters", "gear", "help", "text", "band"]
			r["text"] = Rect2((r["text"] as Rect2).position, Vector2(250.0, 82.0))
			var in_screen := true
			for k in ["htape", "vtape", "minimap", "meters", "gear", "text", "band"]:
				in_screen = in_screen and safe.grow(0.01).encloses(r[k] as Rect2)
			# Worst case: the Esc item is shown; both input kinds, with and without inset.
			hv_node.set("esc", true)
			var help_ok := true
			var overlaps := false
			var hit := []
			var help_by_kind := {}
			for tch in [false, true]:
				hv_node.set("touch", tch)
				var hr2: Rect2 = hv_node.call("layout", vp, inset)
				r["help"] = hr2
				help_by_kind[tch] = hr2
				help_ok = help_ok and safe.grow(0.01).encloses(hr2)
				for i in keys.size():
					for j in range(i + 1, keys.size()):
						if (r[keys[i]] as Rect2).intersects(r[keys[j]] as Rect2):
							overlaps = true
							hit.append(keys[i] + "/" + keys[j])
			if with_inset and vp == Vector2(800, 360):
				var hk: Rect2 = help_by_kind[false]
				var tx: Rect2 = r["text"]
				print("FUNC hud help keys 800x360 inset: rows=", int(hk.size.y / 28.0), " top=", hk.position.y,
					" rect=", hk, " text_rect=", Rect2(tx.position, Vector2(250.0, 81.0)),
					" gap_to_text_bottom=", hk.position.y - (tx.position.y + 81.0), " gap_to_meters=", hk.position.x - (r["meters"] as Rect2).end.x)
			hv_node.set("touch", false)
			hv_node.set("esc", false)
			# Hand-tool icons: inside the band, inside the safe area, clear of
			# every other block and of each other. The open ring (icon plus the
			# four items) must stay on screen and the two rings must not meet;
			# it may cover the other blocks, but only while it is open.
			var sl: Rect2 = r["hand_l"]
			var sr: Rect2 = r["hand_r"]
			var band_r: Rect2 = r["band"]
			var slot_hits := []
			for sk in ["hand_l", "hand_r"]:
				if not band_r.encloses(r[sk] as Rect2):
					slot_hits.append(sk + "/outside_band")
				for ok in ["htape", "vtape", "minimap", "meters", "gear", "text"]:
					if (r[sk] as Rect2).intersects(r[ok] as Rect2):
						slot_hits.append(sk + "/" + ok)
				for tch2 in [false, true]:
					if (r[sk] as Rect2).intersects(help_by_kind[tch2] as Rect2):
						slot_hits.append(sk + "/help")
			if sl.intersects(sr):
				slot_hits.append("hand_l/hand_r")
			var ring_in := safe.grow(0.01).encloses(r["ring_l"] as Rect2) and safe.grow(0.01).encloses(r["ring_r"] as Rect2)
			var ring_apart := not (r["ring_l"] as Rect2).intersects(r["ring_r"] as Rect2)
			var centers_l: PackedVector2Array = view.call("ring_item_centers", sl, true, 4)
			var items_apart := true
			for ia in 4:
				for ib in range(ia + 1, 4):
					items_apart = items_apart and centers_l[ia].distance_to(centers_l[ib]) > 2.0 * hv.RING_ITEM_R
				items_apart = items_apart and centers_l[ia].distance_to(sl.get_center()) > hv.RING_ITEM_R + 20.0
			print("FUNC hud hand slots ", int(vp.x), "x", int(vp.y), " inset=", inset, ": slot_clear=", slot_hits.is_empty(),
				" hits=", slot_hits, " ring_in_screen=", ring_in, " rings_apart=", ring_apart, " ring_items_apart=", items_apart,
				" slot_l=", sl, " slot_r=", sr, " ring_l=", r["ring_l"], " ring_r=", r["ring_r"])
			print("FUNC hud layout ", int(vp.x), "x", int(vp.y), " inset=", inset, ": overlaps=", overlaps, " hits=", hit,
				" band_clear=", not hit.any(func(h): return h.contains("band")),
				" gear_same=", gear_same, " popup_ok=", popup_ok, " help_in_screen=", help_ok,
				" blocks_in_screen=", in_screen, " band=", r["band"], " help_keys=", help_by_kind[false], " help_touch=", help_by_kind[true], " htape=", r["htape"],
				" vtape=", r["vtape"], " minimap=", r["minimap"], " gear=", r["gear"], " meters=", r["meters"], " text=", r["text"])
	await _check_hand_tools()
	# Live feed: after a second of play the view must hold the rock's
	# position, all 9 debris rocks for the minimap, and finite angles.
	# The rock is still easing off its burn-test drift here and the
	# HUD refreshes at 10 Hz, so the tracked position may lag the
	# rock's true position by up to ~0.2 m — tolerance 0.3.
	await _wait_phys(1.0)
	var dp: Array = view.get("debris_pos")
	var az := float(view.get("_azimuth"))
	var el := float(view.get("_elevation"))
	print("FUNC hud live: debris_on_map=", dp.size(),
		" azimuth=", snappedf(az, 0.01), " elevation=", snappedf(el, 0.01),
		" finite=", is_finite(az) and is_finite(el),
		" rock_tracked=", (view.get("rock_pos") as Vector3).distance_to(_asteroid.global_position) < 0.3)
	# The label column (variable height) must stay clear of the drawn
	# meter bars — asserted with a real 2-line status message (the
	# asteroid's own seed_moss reply), not just the 1-line default.
	hud.call("set_status", "コケはもう送り込み済みだ。空気が増えるのを待とう。")
	for i in 3:
		await get_tree().process_frame
	var root_box = hud.get("_root_box")
	# The text column (the longest real mode line + a 2-line message) must
	# clear every other HUD block in every layout, incl. the cheat-sheet.
	hud.call("set_mode", "状態: 地面モード（歩行中）")
	hud.call("set_status", "芋ガスを燃やした！ 星ごとゆっくり動き出す…")
	# _swap_text fades out, swaps, fades in (TEXT_FADE): wait for the swap.
	var want_status: String = hud.call("_phrases", "芋ガスを燃やした！ 星ごとゆっくり動き出す…")
	for i in 60:
		await get_tree().process_frame
		if (hud.get("_status_label") as Label).text == want_status:
			break
	# (main.gd refreshes the mode line itself every frame; its text is one of
	# the two real mode lines, both measured below.)
	var mode_now: String = (hud.get("_mode_label") as Label).text
	print("FUNC hud text swapped: status=", (hud.get("_status_label") as Label).text == want_status,
		" mode_is_real=", mode_now in ["状態: 地面モード（歩行中）", "状態: 漂い中（無重力）"])
	# Every real message, split at phrases: each line must fit the 250 width.
	var f: Font = (hud.get("_status_label") as Label).get_theme_default_font()
	var msgs := ["[E]岩に近づいて、コケを送り込もう。", "コケはもう送り込み済みだ。空気が増えるのを待とう。",
		"コケを送り込んだ。岩が空気を作り始める…", "芋はもう植えてある。ガスが溜まるのを待とう。",
		"空気が足りない（12 / 30）。先にコケで空気を増やそう。", "芋を植えた。芋畑がガスを作り始める…",
		"芋ガスが足りない（5 / 20）。", "芋ガスを燃やした！ 星ごとゆっくり動き出す…",
		"状態: 地面モード（歩行中）", "状態: 漂い中（無重力）"]
	for m in msgs:
		var pr: String = hud.call("_phrases", m)
		var widest := 0.0
		for ln in pr.split("\n"):
			widest = maxf(widest, f.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x)
		print("FUNC hud msg width: ", pr.replace("\n", " / "), " lines=", pr.split("\n").size(),
			" widest=", snappedf(widest, 1.0), " fits=", widest <= 250.0 and pr.split("\n").size() <= 2)
	# The tool messages main.gd writes: every hand x tool, "used" and "swapped".
	var SFm = load("res://sf_tool.gd")
	var tool_msgs_ok := true
	var tool_widest := 0.0
	for hl in ["左手", "右手"]:
		for ti in SFm.COUNT:
			for tm in [hl + "の" + SFm.tool_name(ti) + "を使った（仮）。", hl + "を" + SFm.tool_name(ti) + "に持ち替えた。"]:
				var tp: String = hud.call("_phrases", tm)
				for ln2 in tp.split("\n"):
					tool_widest = maxf(tool_widest, f.get_string_size(ln2, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x)
				tool_msgs_ok = tool_msgs_ok and tp.split("\n").size() <= 2
	tool_msgs_ok = tool_msgs_ok and tool_widest <= 250.0
	print("FUNC hud tool messages (2 hands x 4 tools x used/swapped): widest=", snappedf(tool_widest, 1.0))
	_ok("tool messages fit 250 wide, 2 lines", tool_msgs_ok)
	var box_r := Rect2(root_box.position, root_box.size)
	var box_measured: Vector2 = root_box.size
	var HudViewRef = load("res://hud_view.gd")
	for vp2 in [Vector2(1280, 720), Vector2(720, 1280), Vector2(800, 360),
			Vector2(360, 800), Vector2(933, 420), Vector2(420, 933), Vector2(667, 360)]:
		var rr: Dictionary = view.call("layout_rects", vp2)
		box_r.position = (rr["text"] as Rect2).position
		var text_in: bool = Rect2(Vector2.ZERO, vp2).encloses(box_r) and box_r.size.x <= HudViewRef.TEXT_W and box_r.size.y <= HudViewRef.TEXT_H
		rr["help"] = hud.get("_help_view").call("layout", vp2)
		var hit := []
		for k in ["htape", "vtape", "minimap", "meters", "gear", "help", "band"]:
			if box_r.intersects(rr[k] as Rect2):
				hit.append(k)
		print("FUNC hud text column ", int(vp2.x), "x", int(vp2.y), ": rect=", box_r,
			" in_screen_and_within_reserved=", text_in, " clear=", hit.is_empty(), " hits=", hit)
	# Same, with the measured size of the real column, with and without inset.
	var meas_ok := true
	var meas_hits := []
	for vp3 in [Vector2(1280, 720), Vector2(720, 1280), Vector2(800, 360),
			Vector2(360, 800), Vector2(933, 420), Vector2(420, 933), Vector2(667, 360)]:
		for ins in [Vector4.ZERO, (Vector4(30, 40, 30, 20) if vp3.x >= 480.0 else Vector4(0, 40, 0, 20))]:
			var r3: Dictionary = view.call("layout_rects", vp3, ins)
			var b3 := Rect2((r3["text"] as Rect2).position, box_measured)
			var sf := Rect2(Vector2(ins.x, ins.y), vp3 - Vector2(ins.x + ins.z, ins.y + ins.w))
			meas_ok = meas_ok and sf.grow(0.01).encloses(b3)
			for k in ["htape", "vtape", "minimap", "meters", "gear", "band"]:
				if b3.intersects(r3[k] as Rect2):
					meas_hits.append(str(int(vp3.x)) + "x" + str(int(vp3.y)) + ":" + k)
			for tch in [false, true]:
				hud.get("_help_view").set("touch", tch)
				if b3.intersects(hud.get("_help_view").call("layout", vp3, ins) as Rect2):
					meas_hits.append(str(int(vp3.x)) + "x" + str(int(vp3.y)) + ":help")
	hud.get("_help_view").set("touch", false)
	print("FUNC hud text measured: size_positive=", box_measured.x > 0.0 and box_measured.y > 0.0, " size=", box_measured, " in_safe_area=", meas_ok, " clear=", meas_hits.is_empty(), " hits=", meas_hits)
	var vp_now := get_viewport().get_visible_rect().size
	if vp_now.x < 200.0:
		print("FUNC hud help: skipped (dummy headless viewport ", vp_now, ")")
	else:
		var hr: Rect2 = hud.call("help_rect")
		print("FUNC hud help: rect=", hr, " viewport=", vp_now,
			" within=", Rect2(Vector2.ZERO, vp_now).grow(1.0).encloses(hr))
