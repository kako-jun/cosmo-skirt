extends Node
## Issue #50 harness: (1) per-frame mean luminance of a free-flight view
## (HUD hidden, fixed particle seed) to show the 宇虫 field never steps
## abruptly; (2) functional checks of the new fades (dip, moss/potato
## growth, settings overlay, HUD text, lid).
## Run: xvfb-run -a godot --path . --resolution 480x270 --fixed-fps 60 \
##   res://tools_shots/shots_fade.tscn -- <tag> [out_dir] [frames]

var _out := "/tmp"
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
	var main: Node = load("res://main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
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
	# Shift (needs gas).
	ast.set("gas", 100.0)
	var p0: Vector3 = (player as Node3D).global_position
	var ok: bool = player.call("perform_shift")
	for i in 90:
		await get_tree().physics_frame
	print("shift booked=", ok, " moved=", snappedf(p0.distance_to((player as Node3D).global_position), 0.01),
		" dip_end=", dip.modulate.a)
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
