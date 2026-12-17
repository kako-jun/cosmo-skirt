extends Node
## Ground-clip measurement harness (Issue #34). Run headless:
##   CLIP_TICKS=60 godot --headless --path . res://tools_shots/clip_measure.tscn
## Per physics frame it records how far the avatar's feet (capsule
## bottom) and FPS eye sit below the VISUAL shell and the COLLISION
## shell (positive = sunk below). Tolerance target: <= 0.02.

var _main: Node
var _p: CharacterBody3D
var _a: Node3D
var _stats := {}


func _ready() -> void:
	var ticks := int(OS.get_environment("CLIP_TICKS")) if OS.get_environment("CLIP_TICKS") != "" else 60
	Engine.physics_ticks_per_second = ticks
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_p = _main.get("_player")
	_a = _main.get("_asteroid")
	await _run(ticks)
	get_tree().quit()


func _sample(tag: String) -> void:
	var rel := _p.global_position - _a.global_position
	var up := rel.normalized()
	var feet := rel - up * 0.6
	var fd := feet.normalized()
	var vis := float(_a.call("surface_height", fd))
	var col := float(_a.call("_collision_radius", fd))
	var eye := rel + up * 0.45
	var ed := eye.normalized()
	# Rendered sole points (body visual), the thing the player sees clip.
	var bt: Transform3D = _p.get("_body").global_transform
	var sole := -9.0
	for sx in [-0.135, 0.0, 0.135]:
		for sz in [-0.25, 0.0, 0.12]:
			var wp: Vector3 = bt * Vector3(sx, -0.602, sz) - _a.global_position
			sole = maxf(sole, float(_a.call("surface_height", wp.normalized())) - wp.length())
	var s: Dictionary = _stats.get(tag, {"n": 0, "vmax": -9.0, "cmax": -9.0, "emax": -9.0, "smax": -9.0})
	s["smax"] = maxf(s["smax"], sole)
	s["n"] += 1
	s["vmax"] = maxf(s["vmax"], vis - feet.length())
	s["cmax"] = maxf(s["cmax"], col - feet.length())
	s["emax"] = maxf(s["emax"], float(_a.call("surface_height", ed)) - eye.length())
	_stats[tag] = s
	var pen := col - feet.length()
	if pen > 0.08 and OS.get_environment("CLIP_VERBOSE") != "":
		var vt := _p.velocity - up * _p.velocity.dot(up)
		print("  [%s] pen_col=%.3f pen_vis=%.3f floor=%s vtan=%.2f vup=%.2f dash=%s" % [tag, pen, vis - feet.length(), _p.is_on_floor(), vt.length(), _p.velocity.dot(up), _p.get("_dash_time")])


func _teleport(pos: Vector3) -> void:
	_p.velocity = Vector3.ZERO
	_p.global_position = pos
	_p.set("_facet_active", false)


func _frames(sec: float, tag: String) -> void:
	for i in int(sec * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		_sample(tag)


func _fib(i: int, n: int) -> Vector3:
	var y := 1.0 - 2.0 * (float(i) + 0.5) / float(n)
	var r := sqrt(1.0 - y * y)
	var t := 2.399963 * float(i)
	return Vector3(cos(t) * r, y, sin(t) * r)


func _key(code: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _dense() -> void:
	## Dense coverage: many spots x headings, walk and dash.
	var window_dir := Vector3(5.5, 0.7, 0.0).normalized()
	var worst := 0.0
	var worst_info := ""
	var over := 0
	var total := 0
	var one := OS.get_environment("CLIP_ONE").split(",")
	for i in 24:
		var d := _fib(i, 24)
		if d.angle_to(window_dir) < 0.5:
			continue
		if one.size() == 3 and int(one[0]) != i:
			continue
		var sp := OS.get_environment("CLIP_SPOTS").split("-")
		if sp.size() == 2 and (i < int(sp[0]) or i > int(sp[1])):
			continue
		for h in 4:
			if one.size() == 3 and int(one[1]) != h:
				continue
			for mode in ["walk", "dash"]:
				if one.size() == 3 and one[2] != mode:
					continue
				_teleport(_a.global_position + d * (float(_a.call("surface_height", d)) + 1.0))
				await _frames(0.7, "dense-settle")
				_p.call("_apply_look", float(h) * 600.0, 0.0)
				_p.call("set_input_override", Vector3(0, 0, -1), true)
				for k in int(2.5 * Engine.physics_ticks_per_second):
					if mode == "dash" and k % 30 == 0:
						_p.set("dash_cooldown_left", 0.0)
						_p.call("perform_dash")
					await get_tree().physics_frame
					var rel: Vector3 = _p.global_position - _a.global_position
					var up := rel.normalized()
					var f := rel - up * 0.6
					var pen := float(_a.call("surface_height", f.normalized())) - f.length()
					var bt: Transform3D = _p.get("_body").global_transform
					for sx in [-0.135, 0.135]:
						for sz in [-0.25, 0.12]:
							var wp: Vector3 = bt * Vector3(sx, -0.602, sz) - _a.global_position
							pen = maxf(pen, float(_a.call("surface_height", wp.normalized())) - wp.length())
					if up.angle_to(window_dir) < 0.4:
						continue  # The window hole is a real hole (and its ramp): not ground.
					total += 1
					if one.size() == 3 and k % 3 == 0:
						var fu: Vector3 = _p.get("_facet_up")
						var sn: Vector3 = _a.call("_shell_normal", up)
						print("k=%3d pen=%.3f feetvis=%.3f floor=%s tilt(facet,radial)=%.2f slope(shell)=%.2f h(visR-collR)=%.3f v=%.1f" % [k, pen, float(_a.call("surface_height", f.normalized())) - f.length(), _p.is_on_floor(), rad_to_deg(fu.angle_to(up)), rad_to_deg(sn.angle_to(up)), float(_a.call("surface_height", up)) - float(_a.call("_collision_radius", up)), _p.velocity.length()])
					if pen > 0.1 and one.size() != 3:
						var fu2: Vector3 = _p.get("_facet_up")
						var sn2: Vector3 = _a.call("_shell_normal", up)
						print("BAD spot %d h %d %s k=%d pen=%.3f feetvis=%.3f feetcol=%.3f floor=%s tilt=%.1f slope=%.1f v=%.1f vup=%.1f" % [i, h, mode, k, pen, float(_a.call("surface_height", f.normalized())) - f.length(), float(_a.call("_collision_radius", f.normalized())) - f.length(), _p.is_on_floor(), rad_to_deg(fu2.angle_to(up)), rad_to_deg(sn2.angle_to(up)), _p.velocity.length(), _p.velocity.dot(up)])
					if pen > 0.05:
						over += 1
					if pen > worst:
						worst = pen
						worst_info = "spot %d heading %d %s floor=%s" % [i, h, mode, _p.is_on_floor()]
				_p.call("set_input_override", Vector3.ZERO, false)
	print("DENSE ticks=", Engine.physics_ticks_per_second, " frames=", total, " worst_sole_or_feet_pen=%.3f" % worst, " (", worst_info, ") frames>0.05: ", over)


func _scan() -> void:
	## Deterministic heading scan from one spot (CLIP_SCAN=spot): dash 1.2 s per heading.
	var d := _fib(int(OS.get_environment("CLIP_SCAN")), 24)
	for hd in 24:
		_teleport(_a.global_position + d * (float(_a.call("surface_height", d)) + 1.0))
		await _frames(0.7, "scan-settle")
		_p.set("_yaw", float(hd) * TAU / 24.0)
		_p.set("_pitch", 0.0)
		_p.call("set_input_override", Vector3(0, 0, -1), true)
		_p.set("dash_cooldown_left", 0.0)
		_p.call("perform_dash")
		var wc := -9.0
		var wv := -9.0
		var wk := 0
		var wdir := Vector3.ZERO
		for k in int(1.2 * Engine.physics_ticks_per_second):
			await get_tree().physics_frame
			var rel: Vector3 = _p.global_position - _a.global_position
			var f := rel - rel.normalized() * 0.6
			var pc := float(_a.call("_collision_radius", f.normalized())) - f.length()
			if pc > wc:
				wc = pc
				wv = float(_a.call("surface_height", f.normalized())) - f.length()
				wk = k
				wdir = rel.normalized()
		print("SCAN hd=%2d worst feet-below-COLLISION=%.3f (visual %.3f) at k=%d dir=%s" % [hd, wc, wv, wk, wdir])
		_p.call("set_input_override", Vector3.ZERO, false)


func _run(ticks: int) -> void:
	if OS.get_environment("CLIP_SCAN") != "":
		await _scan()
		return
	if OS.get_environment("CLIP_DENSE") != "":
		await _dense()
		return
	var window_dir := Vector3(5.5, 0.7, 0.0).normalized()
	# 1) Rest / settle at many spots (skip near the window).
	for i in 48:
		var d := _fib(i, 48)
		if d.angle_to(window_dir) < 0.5:
			continue
		var sh := float(_a.call("surface_height", d))
		_teleport(_a.global_position + d * (sh + 1.6))
		await _frames(1.0, "drop-settling")
		await _frames(0.6, "rest")
	# 2) Walk / dash / jump from several starts, with turns.
	var rng := RandomNumberGenerator.new()
	rng.seed = 34
	for i in 10:
		var d := _fib(i * 4 + 1, 48)
		if d.angle_to(window_dir) < 0.6:
			continue
		var sh := float(_a.call("surface_height", d))
		_teleport(_a.global_position + d * (sh + 1.0))
		await _frames(0.8, "drop-settling")
		_p.call("set_input_override", Vector3(0, 0, -1), true)
		for seg in 8:
			_p.call("_apply_look", rng.randf_range(-300.0, 300.0), rng.randf_range(-250.0, 250.0))
			if seg % 3 == 1:
				_p.call("perform_dash")
			await _frames(0.5, "walk+dash")
			if seg % 4 == 2:
				_key(KEY_SPACE, true)
				await _frames(0.15, "jump")
				_key(KEY_SPACE, false)
				await _frames(1.2, "jump-air+land")
		_p.call("set_input_override", Vector3.ZERO, false)
	print("TICKS=", ticks)
	for k in _stats:
		var s: Dictionary = _stats[k]
		print("%-16s n=%5d  feet-below-VISUAL max=%.3f  feet-below-COLLISION max=%.3f  sole-below-visual max=%.3f" % [k, s["n"], s["vmax"], s["cmax"], s["smax"]])
