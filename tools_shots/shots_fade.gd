extends Node
## Issue #50 harness: (1) per-frame mean luminance of a free-flight view
## (HUD hidden, fixed particle seed) to show the 宇虫 field never steps
## abruptly; (2) functional checks of the new fades (dip, moss/potato
## growth, settings overlay, HUD text, lid).
## Run: xvfb-run -a godot --path . --resolution 480x270 --fixed-fps 60 \
##   res://tools_shots/shots_fade.tscn -- <tag> [out_dir (default ~/.cache/cosmo-verify/out)] [frames]

var _out := OS.get_environment("HOME") + "/.cache/cosmo-verify/out"
var _tag := "fade"
var _frames := 1800
const Settings := preload("res://settings.gd")


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_tag = args[0]
	if args.size() > 1:
		_out = args[1]
	if args.size() > 2:
		_frames = int(args[2])
	var t0 := Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(_out)
	var main: Node = load("res://main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	print("LOADMS %s %d" % [_tag, Time.get_ticks_msec() - t0])
	var player: CharacterBody3D = main.get("_player")
	var ast: Node3D = main.get("_asteroid")
	var hud := main.get("_hud") as CanvasLayer
	hud.visible = false
	ast.set("drift_velocity", Vector3.ZERO)
	var motes: GPUParticles3D = (main.get("_uchumushi") as Node).get("motes")
	motes.use_fixed_seed = true
	motes.seed = 1234
	motes.restart()
	# Isolate the motes: black background, no rock, frozen player.
	for c in main.get_children():
		if c is WorldEnvironment:
			var env := (c as WorldEnvironment).environment
			env.background_mode = Environment.BG_COLOR
			env.background_color = Color.BLACK
			env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	if _tag.ends_with("iso"):
		ast.visible = false
	player.global_position = Vector3(17.0, 4.0, 3.0)
	player.velocity = Vector3.ZERO
	player.set("_fps", true)
	(player.get("_body") as Node3D).visible = false
	for i in 60:
		await get_tree().physics_frame
	player.set_physics_process(false)
	var series: PackedFloat32Array = []
	for i in _frames:
		await RenderingServer.frame_post_draw
		series.append(_lum())
		if i == _frames - 1:
			get_viewport().get_texture().get_image().save_png(_out + "/frame_" + _tag + ".png")
		player.velocity = Vector3.ZERO
	var mx := 0.0
	var mean := 0.0
	for i in range(1, series.size()):
		mx = maxf(mx, absf(series[i] - series[i - 1]))
	for v in series:
		mean += v
	mean /= series.size()
	print("LUM %s frames=%d mean=%.5f max_frame_step=%.6f min=%.5f max=%.5f" % [
		_tag, series.size(), mean, mx, _mn(series), _mx(series)])
	var f := FileAccess.open(_out + "/lum_" + _tag + ".csv", FileAccess.WRITE)
	f.store_string("\n".join(PackedStringArray(Array(series).map(func(v): return "%.6f" % v))))
	f.close()
	if _tag == "new":
		await _functional(main, player, ast, hud)
	print("DONE")
	get_tree().quit()


func _lum() -> float:
	var img := get_viewport().get_texture().get_image()
	var s := 0.0
	var n := 0
	for y in range(0, img.get_height(), 4):
		for x in range(0, img.get_width(), 4):
			var p := img.get_pixel(x, y)
			s += p.r + p.g + p.b
			n += 1
	return s / n


func _functional(main: Node, player: Node, ast: Node, hud: CanvasLayer) -> void:
	hud.visible = true
	# Moss growth.
	var patch: Node3D = (ast.get("_moss_patches") as Array)[0]
	print("moss before: visible=", patch.visible)
	ast.call("seed_moss")
	var ks := []
	for i in 360:
		await get_tree().physics_frame
		if i % 60 == 0:
			ks.append(snappedf(patch.transform.basis.get_scale().x, 0.001))
	print("moss growth x-scale per sec: ", ks, " visible=", patch.visible)
	# Dip: V toggle.
	var dip: ColorRect = player.get("_dip_rect")
	var peak := 0.0
	var steps := 0.0
	var prev := 0.0
	var before: bool = player.get("_fps")
	player.call("_dip", Callable(player, "_toggle_view"))
	for i in 90:
		await get_tree().process_frame
		var a := dip.modulate.a
		peak = maxf(peak, a)
		steps = maxf(steps, absf(a - prev))
		prev = a
	print("dip: fps %s -> %s peak_alpha=%.2f max_frame_step=%.3f end_alpha=%.2f" % [
		before, player.get("_fps"), peak, steps, dip.modulate.a])
	# Shift (needs gas): instant, plus a queued shift during a dip.
	player.set_physics_process(true)
	for i in 120:
		await get_tree().physics_frame  # Let the cooldown pass.
	ast.set("gas", 100.0)
	var p0: Vector3 = (player as Node3D).global_position
	var t0 := Time.get_ticks_usec()
	var ok: bool = player.call("perform_shift")
	var frames := 0
	while p0.distance_to((player as Node3D).global_position) < 0.01 and frames < 30:
		await get_tree().physics_frame
		frames += 1
	print("shift booked=", ok, " physics_frames_to_move=", frames, " moved=",
		snappedf(p0.distance_to((player as Node3D).global_position), 0.01), " veil_alpha=", snappedf(dip.modulate.a, 0.01))
	for i in 60:
		await get_tree().process_frame
	# Dip length (press V -> screen clear again).
	var f0 := Engine.get_process_frames()
	player.call("_dip_or_queue", Callable(player, "_toggle_view"))
	var started := false
	var dipframes := 0
	while dipframes < 120:
		await get_tree().process_frame
		dipframes += 1
		if dip.modulate.a > 0.01:
			started = true
		if started and dip.modulate.a < 0.005:
			break
	print("V dip frames at 60fps=", dipframes, " (~", snappedf(dipframes / 60.0, 0.01), " s)")
	# Q pressed during a dip is queued, not dropped.
	for i in 130:
		await get_tree().physics_frame
	ast.set("gas", 100.0)
	p0 = (player as Node3D).global_position
	player.call("_dip_or_queue", Callable(player, "_toggle_view"))
	await get_tree().process_frame
	var cnt0: int = player.get("shift_count")
	var booked: bool = player.call("perform_shift")
	for i in 90:
		await get_tree().physics_frame
	print("shift during dip: returned=", booked, " shift_count_delta=", int(player.get("shift_count")) - cnt0, " moved_after=", snappedf(p0.distance_to((player as Node3D).global_position), 0.01))
	# Settings overlay.
	var ui: Node = null
	for c in main.get_children():
		if c.get_script() != null and str(c.get_script().resource_path).ends_with("settings_ui.gd"):
			ui = c
	var ov: Control = ui.get("_overlay")
	ui.call("open_popup")
	var mid := 0.0
	for i in 6:
		await get_tree().process_frame
	mid = ov.modulate.a
	for i in 20:
		await get_tree().process_frame
	print("settings: ui_open=", Settings.ui_open, " mid_alpha=", snappedf(mid, 0.01), " open_alpha=", ov.modulate.a, " vis=", ov.visible)
	ui.call("close_popup")
	for i in 30:
		await get_tree().process_frame
	print("settings closed: alpha=", ov.modulate.a, " vis=", ov.visible)
	# HUD text.
	var sl: Label = hud.get("_status_label")
	hud.call("set_status", "テスト文")
	var seen := []
	for i in 20:
		await get_tree().process_frame
		seen.append(snappedf(sl.modulate.a, 0.1))
	print("status text=", sl.text, " alpha series=", seen)


func _mn(a: PackedFloat32Array) -> float:
	var m := a[0]
	for v in a:
		m = minf(m, v)
	return m


func _mx(a: PackedFloat32Array) -> float:
	var m := a[0]
	for v in a:
		m = maxf(m, v)
	return m
