extends Node
## Issue #34: TPS camera acceptance test (headless, real input).
##   CLIP_TICKS=60 godot --headless --path . res://tools_shots/clip_camtrack.tscn
## Env: CLIP_TICKS = physics rate (60/30/10); CLIP_CSV=path writes the start/stop time series;
##      CLIP_HARDSTOP=1 makes the avatar halt in one frame at release (walking speed);
##      CLIP_HARDSTOP=dash does the same after a dash (peak speed is printed);
##      CLIP_ONLY_START=1 stops after the start/stop test; CLIP_ONLY_GIN=1 runs only the
##      gravity in/out scenarios.
## Prints CAMS (start/stop response) and CAMT lines per scenario: min clearance above the
## visual shell, min distance to the avatar eye (true = the eye the camera code used;
## read = eye re-read after the frame), max camera acceleration / jerk, horizon rate / accel.
var _p: CharacterBody3D
var _a: Node3D
var _cam: Camera3D
var _tick := 60
var _st := {}
var _skip := 0  # Frames to ignore after a teleport (the camera cuts, which is not a camera motion).


func _ready() -> void:
	_tick = int(OS.get_environment("CLIP_TICKS")) if OS.get_environment("CLIP_TICKS") != "" else 60
	Engine.physics_ticks_per_second = _tick
	var m: Node = load("res://main.tscn").instantiate()
	add_child(m)
	await get_tree().process_frame
	await get_tree().process_frame
	_p = m.get("_player")
	_a = m.get("_asteroid")
	_cam = _p.get("_cam")
	await _run()
	get_tree().quit()


func _cut() -> void:
	_p.set("_cam_ready", false)
	_skip = 4


func _tp(d: Vector3) -> void:
	_cut()
	for k in _st:
		(_st[k]["pc"] as Array).clear()
		(_st[k]["up"] as Array).clear()
	_p.velocity = Vector3.ZERO
	_p.set("_facet_active", false)
	_p.global_position = _a.global_position + d * (float(_a.call("surface_height", d)) + 1.0)


func _rec(tag: String) -> void:
	if _skip > 0:
		_skip -= 1
		for kk in _st:
			(_st[kk]["pc"] as Array).clear()
			(_st[kk]["up"] as Array).clear()
		return
	var cp := _cam.global_position
	var rel := cp - _a.global_position
	var prel := _p.global_position - _a.global_position
	var s: Dictionary = _st.get(tag, {"clr": 99.0, "dist": 99.0, "acc": 0.0, "jerk": 0.0, "n": 0, "pc": [], "up": [], "hr": 0.0, "ha": 0.0})
	if prel.length() > 6.5 and _p.get("in_gravity") and rel.normalized().angle_to(Vector3(5.5, 0.7, 0.0).normalized()) > 0.35:
		s["clr"] = minf(s["clr"], rel.length() - float(_a.call("surface_height", rel.normalized())))
	s["dist"] = minf(s["dist"], cp.distance_to(_p.global_position + (_p.get("_smooth_up") as Vector3) * 0.45))
	s["dtrue"] = minf(s.get("dtrue", 99.0), (_p.get("_cam_final_pos") as Vector3).distance_to(_p.get("_cam_eye_last")))
	var pa: Array = s["pc"]
	pa.append(rel)
	var dt := 1.0 / float(_tick)
	var n := pa.size()
	if n >= 4:
		var v2: Vector3 = (pa[n - 1] - pa[n - 2]) / dt
		var v1: Vector3 = (pa[n - 2] - pa[n - 3]) / dt
		var v0: Vector3 = (pa[n - 3] - pa[n - 4]) / dt
		var a1 := (v2 - v1) / dt
		var a0 := (v1 - v0) / dt
		s["acc"] = maxf(s["acc"], a1.length())
		s["jerk"] = maxf(s["jerk"], (a1 - a0).length() / dt)
		pa.pop_front()
	var ua: Array = s["up"]
	ua.append(_cam.global_transform.basis.y)
	if ua.size() >= 3:
		var r1 := (ua[ua.size() - 1] as Vector3).angle_to(ua[ua.size() - 2]) / dt
		var r0 := (ua[ua.size() - 2] as Vector3).angle_to(ua[ua.size() - 3]) / dt
		s["hr"] = maxf(s["hr"], r1)
		s["ha"] = maxf(s["ha"], absf(r1 - r0) / dt)
		ua.pop_front()
	s["n"] += 1
	_st[tag] = s


func _fr(sec: float, tag: String) -> void:
	for i in int(sec * _tick):
		await get_tree().physics_frame
		_rec(tag)


func _key(code: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _run() -> void:
	var w := Vector3(5.5, 0.7, 0.0).normalized()
	# Start / stop response on a quiet stretch (CAMS).
	_tp(Vector3(-0.3, 0.9, 0.3).normalized())
	await _fr(1.5, "settle")
	_st.erase("settle")
	_p.set("_pitch", 0.0)
	await _fr(1.5, "settle")
	_st.erase("settle")
	var csv: FileAccess = null
	if OS.get_environment("CLIP_CSV") != "":
		csv = FileAccess.open(OS.get_environment("CLIP_CSV"), FileAccess.WRITE)
		csv.store_line("t,avatar_speed,cam_speed,cam_error_vs_target")
	_p.call("set_input_override", Vector3(0, 0, -1), true)
	var t := 0.0
	var prev_c: Vector3 = _cam.global_position
	var prev_p: Vector3 = _p.global_position
	var t90 := -1.0
	var vmax := 0.0
	var stop_t := -1.0
	var astop := -1.0
	var over := 0.0
	var dir := Vector3.ZERO
	var stopped := false
	var ptrace := []
	var dashed := false
	for k in int(3.5 * _tick):
		if OS.get_environment("CLIP_HARDSTOP") == "dash" and not stopped and not dashed and t >= 1.0:
			dashed = true
			_p.call("perform_dash")
		if not stopped and t >= 1.5:
			_p.call("set_input_override", Vector3.ZERO, false)
			stopped = true
			stop_t = t
			if OS.get_environment("CLIP_HARDSTOP") != "":
				_p.velocity = Vector3.ZERO  # Avatar halts in one frame (worst case for a stop tail).
		await get_tree().physics_frame
		t += 1.0 / _tick
		var c: Vector3 = _cam.global_position
		var pp: Vector3 = _p.global_position
		var cs := (c - prev_c).length() * _tick
		var ps := (pp - prev_p).length() * _tick
		vmax = maxf(vmax, ps)
		if not stopped and t90 < 0.0 and ps > 3.0 and cs >= 0.9 * ps:
			t90 = t
		var want: Vector3 = _p.get("_cam_want_prev")
		var err := (_p.get("_cam_pos") as Vector3).distance_to(want)
		if stopped and ps > 0.01:
			dir = (pp - prev_p).normalized()
		if stopped:
			over = maxf(over, ((_p.get("_cam_pos") as Vector3) - want).dot(dir))
			if astop < 0.0 and ps < 0.05:
				astop = t
			ptrace.append([t, pp, err, (_p.get("_cam_pos") as Vector3), want])
		if csv != null:
			csv.store_line("%.3f,%.3f,%.3f,%.4f" % [t, ps, cs, err])
		prev_c = c
		prev_p = pp
	_p.call("set_input_override", Vector3.ZERO, false)
	# Stop tail. Measured quantity: the camera's spring state (_cam_pos, before the final
	# constraint) against its target (want, from the avatar position). All times are seconds
	# after the key release.
	#   t_av   avatar within 1 cm of its final rest position
	#   t_tgt  |_cam_pos - want| < 1 cm
	#   t_rest |_cam_pos - final want| < 1 cm (the camera has reached where it finally rests)
	#   lag    t_tgt - t_av, signed (negative = camera caught up before the avatar stopped)
	var pf: Vector3 = ptrace[ptrace.size() - 1][1]
	var wf: Vector3 = ptrace[ptrace.size() - 1][4]
	var t_av := -1.0
	var t_tgt := -1.0
	var t_rest := -1.0
	var e_av := 0.0
	for r in ptrace:
		if t_av < 0.0 and (r[1] as Vector3).distance_to(pf) < 0.01:
			t_av = r[0]
			e_av = r[2]
		if t_tgt < 0.0 and r[2] < 0.01:
			t_tgt = r[0]
		if t_rest < 0.0 and (r[3] as Vector3).distance_to(wf) < 0.01:
			t_rest = r[0]
	print("CAMSTOP ticks=%d mode=%s peak_speed=%.1f t_av=%.2f t_tgt=%.2f t_rest=%.2f lag=%.2f err_at_av_rest=%.3f" % [_tick, OS.get_environment("CLIP_HARDSTOP") if OS.get_environment("CLIP_HARDSTOP") != "" else "release", vmax, t_av - stop_t, t_tgt - stop_t, t_rest - stop_t, t_tgt - t_av, e_av])
	print("CAMS ticks=%d avatar top speed=%.1f  camera reaches 90%% of speed at t=%.2fs  after stop: avatar speed < 0.05 m/s %.2fs after release;  overshoot=%.3fm" % [_tick, vmax, t90, astop - stop_t, over])
	if OS.get_environment("CLIP_ONLY_START") != "":
		return
	if OS.get_environment("CLIP_ONLY_GIN") != "":
		await _gravity()
		for k in _st:
			var s2: Dictionary = _st[k]
			print("CAMT ticks=%d %-12s min clearance=%6.2f min dist(read)=%5.2f true=%5.2f max acc=%.0f" % [_tick, k, s2["clr"], s2["dist"], s2.get("dtrue", 0.0), s2["acc"]])
		return
	# Look sweep (constant rate up/down) standing.
	_tp(Vector3(-0.3, 0.9, 0.3).normalized())
	await _fr(1.5, "settle")
	_st.erase("settle")
	for rep in 2:
		for pt in [1.45, -1.45]:
			var cur: float = _p.get("_pitch")
			var steps := int(2.0 * _tick)
			for k in steps:
				_p.set("_pitch", lerpf(cur, pt, float(k + 1) / steps))
				await get_tree().physics_frame
				_rec("look-sweep")
	# Walk/dash/back while looking up.
	for i in 6:
		var dd := Vector3(cos(TAU * i / 6.0), 0.5, sin(TAU * i / 6.0)).normalized()
		if dd.angle_to(w) < 0.8:
			continue
		_tp(dd)
		await _fr(1.2, "settle")
		_st.erase("settle")
		_p.set("_pitch", 0.9)
		_p.call("set_input_override", Vector3(0, 0, -1), true)
		for k in 4:
			_p.set("dash_cooldown_left", 0.0)
			_p.call("perform_dash")
			await _fr(1.0, "dash-lookup")
		_p.call("set_input_override", Vector3(0, 0, 1), true)
		await _fr(2.0, "walk-back")
		_p.call("set_input_override", Vector3.ZERO, false)
	# Jump + landing.
	_tp(Vector3(-0.3, 0.9, 0.3).normalized())
	await _fr(1.5, "settle")
	_st.erase("settle")
	_p.set("_pitch", 0.5)
	for k in 3:
		_key(KEY_SPACE, true)
		await _fr(0.15, "jump-land")
		_key(KEY_SPACE, false)
		await _fr(1.6, "jump-land")
	await _gravity()
	# Near the window.
	for off in [0.25, 0.4, 0.6]:
		_tp((w + Vector3(0, off, 0)).normalized())
		await _fr(1.0, "settle")
		_st.erase("settle")
		_p.set("_pitch", 0.6)
		_p.call("set_input_override", Vector3(0, 0, -1), true)
		await _fr(2.0, "window")
		_p.call("set_input_override", Vector3.ZERO, false)
	# Drop through the window hole into the room, then walk about inside.
	for off in [0.0, 0.05]:
		var d2 := (w + Vector3(0, off, 0)).normalized()
		_tp(d2)
		await _fr(0.5, "settle")
		_st.erase("settle")
		_cut()
		_p.global_position = _a.global_position + d2 * 7.5
		_p.velocity = Vector3.ZERO
		_p.set("_pitch", 0.4)
		await _fr(4.0, "window-drop")
		_p.call("set_input_override", Vector3(0, 0, -1), true)
		await _fr(3.0, "room-walk")
		_p.call("set_input_override", Vector3.ZERO, false)
	for k in _st:
		var s: Dictionary = _st[k]
		print("CAMT ticks=%d %-12s n=%5d  min clearance=%6.2f  min dist(read)=%5.2f true=%5.2f  max acc=%7.1f  max jerk=%9.0f  horizon: max rate=%.2f rad/s max accel=%.1f rad/s2" % [_tick, k, s["n"], s["clr"], s["dist"], s.get("dtrue", 0.0), s["acc"], s["jerk"], s["hr"], s["ha"]])


func _gravity() -> void:
	var w := Vector3(5.5, 0.7, 0.0).normalized()
	# Gravity boundary in / out with pitch.
	for pitch in [0.0, 0.8, -0.8]:
		for i in 3:
			var dd := Vector3(cos(TAU * i / 3.0), 0.3, sin(TAU * i / 3.0)).normalized()
			if dd.angle_to(w) < 0.8:
				continue
			for kk in _st:
				(_st[kk]["pc"] as Array).clear()
				(_st[kk]["up"] as Array).clear()
			_cut()
			_p.set("_facet_active", false)
			_p.global_position = _a.global_position + dd * 15.0
			_p.set("_pitch", pitch)
			for k in int(3.0 * _tick):
				if not _p.get("in_gravity"):
					_p.velocity = -dd * 4.0
				await get_tree().physics_frame
				_rec("gravity-in")
			_p.velocity = dd * 7.0
			for k in int(3.0 * _tick):
				await get_tree().physics_frame
				_rec("gravity-out")
