extends Node
## Screenshot harness for the HUD pass (Issue #3).
## The HUD stays VISIBLE and the player's own TPS camera is used, so
## the frame is what a player actually sees: top direction tape,
## right vertical tape, left status + meters, bottom-left minimap.
## Run twice — the file name follows the viewport orientation:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v15.tscn
##     -> shots/shot40_hud_landscape.png
##   xvfb-run -a godot --path . --resolution 720x1280 res://tools_shots/shots_v15.tscn
##     -> shots/shot41_hud_portrait.png

const OUT := "res://shots"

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
	# Non-trivial meter readings so the bars read as meters.
	_asteroid.set("drift_velocity", Vector3.ZERO)
	_asteroid.set("air", 55.0)
	_asteroid.set("gas", 35.0)
	# Settle onto the shell at the harness-proven shoulder, TPS view.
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
	_player.set("_pitch", 0.0)
	await _wait_real(0.8)  # TPS camera + HUD refresh settle.
	var vp := get_viewport().get_visible_rect().size
	if vp.x >= vp.y:
		await _snap("shot40_hud_landscape.png")
	else:
		await _snap("shot41_hud_portrait.png")
	get_tree().quit()
