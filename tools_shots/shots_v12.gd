extends Node
## Screenshot harness for the Phase 2.3 sky-colour pass.
## Instances the real main scene, hides the HUD, switches to FPS (body
## hidden, pure sky framing), hides the uchumushi cloud, and:
##  - shot35: pins the sky clock to t=60 s (giant nebula envelope at
##    e ~= 0.07 there — a narrow, ~7%-strength wisp, visually absent)
##    and aims at the red H-alpha cloud's centre
##    (-0.78, -0.22, -0.57) — the frame should show the red nebula
##    plus a star field with visible colour-temperature variety.
##  - shot36: pins the clock to t=280 s — the giant passing nebula at
##    its peak envelope — and aims at its centre, so the emerald
##    OIII giant fills about half the sky.
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v12.tscn

const OUT := "res://shots"

var _main: Node
var _player: CharacterBody3D
var _hud: CanvasLayer
var _sky_mat: ShaderMaterial


func _ready() -> void:
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_hud = _main.get("_hud")
	for child in _main.get_children():
		if child is WorldEnvironment:
			_sky_mat = child.environment.sky.sky_material
	_run()


func _wait_real(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


## Teleport the player and set its view basis (mirrors shots_v9's math).
func _aim(from_pos: Vector3, look_dir: Vector3, up_hint: Vector3) -> void:
	_player.velocity = Vector3.ZERO
	_player.global_position = from_pos
	var back := -look_dir.normalized()
	var right := up_hint.cross(back)
	if right.length() < 0.001:
		right = Vector3(0, 0, -1)
	right = right.normalized()
	var up2 := back.cross(right).normalized()
	_player.set("_view_basis", Basis(right, up2, back))


func _hide_visuals(n: Node) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).visible = false
	for ch in n.get_children():
		_hide_visuals(ch)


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
	_player.set("_fps", true)
	_player.get("_body").visible = false
	_hide_visuals(_player)
	_main.get("_uchumushi").visible = false
	_sky_mat.set_shader_parameter("comet_progress_override", 0.999)

	# Shot 35: the red nebula, giant absent. The camera sits far off
	# the rock's axis so the rock stays out of this frame (from the
	# usual spot it parks itself in front of the cloud).
	var pos := Vector3(-30, 8, 26)
	_sky_mat.set_shader_parameter("meteor_time_override", 60.0)
	_aim(pos, Vector3(-0.78, -0.22, -0.57), Vector3.UP)
	await _wait_real(0.8)
	await _snap("shot35_sky_colors.png")

	# Shot 36: the giant nebula at peak, in its Phase 2.3 emerald hue.
	_sky_mat.set_shader_parameter("meteor_time_override", 280.0)
	_aim(Vector3(18, 3, 4), Vector3(-0.16, 0.17, -0.97), Vector3.UP)
	await _wait_real(0.8)
	await _snap("shot36_sky_colors2.png")

	print("ALL SHOTS DONE")
	get_tree().quit()
