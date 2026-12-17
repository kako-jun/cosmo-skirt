extends Node
## Before/after harness for the 宇虫 count (Issue #37): FPS eye on the
## rock's surface plus a free-flight FPS frame, fixed particle seed.
## Prints a brightness series over time to spot pulsing (all motes
## appearing/vanishing in unison). Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_mote.tscn -- <tag> [out_dir]

var _out := "res://shots"
var _tag := "mote"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_tag = args[0]
	if args.size() > 1:
		_out = args[1]
	var main: Node = load("res://main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var player: CharacterBody3D = main.get("_player")
	var ast: Node3D = main.get("_asteroid")
	(main.get("_hud") as CanvasLayer).visible = false
	ast.set("drift_velocity", Vector3.ZERO)
	var motes: GPUParticles3D = (main.get("_uchumushi") as Node).get("motes")
	motes.use_fixed_seed = true
	motes.seed = 1234
	motes.restart()
	print("MOTES amount=", motes.amount, " lifetime=", motes.lifetime)

	var pn := Vector3(0.25, 1.0, 0.15).normalized()
	var sh := float(ast.call("surface_height", pn))
	player.velocity = Vector3.ZERO
	player.global_position = ast.global_position + pn * (sh + 1.2)
	for i in 120:
		await get_tree().physics_frame
	player.set("_fps", true)
	(player.get("_body") as Node3D).visible = false
	player.set("_pitch", 0.15)
	player.set("_yaw", 0.6)
	for i in 30:
		await get_tree().process_frame
	await _snap("ground")
	# brightness series over 2 lifetimes
	var series := []
	for k in 14:
		var t := Time.get_ticks_msec() + 1000
		while Time.get_ticks_msec() < t:
			await get_tree().process_frame
		series.append(await _lum())
	print("LUMSERIES ", series)
	# free flight
	player.global_position = Vector3(17.0, 4.0, 3.0)
	player.velocity = Vector3.ZERO
	for i in 40:
		await get_tree().physics_frame
	await _snap("flight")
	print("DONE")
	get_tree().quit()


func _lum() -> float:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var s := 0.0
	var n := 0
	for y in range(0, img.get_height(), 8):
		for x in range(0, img.get_width(), 8):
			var p := img.get_pixel(x, y)
			s += p.r + p.g + p.b
			n += 1
	return snappedf(s / n, 0.0001)


func _snap(n: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out + "/" + _tag + "_" + n + ".png")
