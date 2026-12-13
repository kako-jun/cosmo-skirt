extends Node
## Screenshot harness for the Phase 2.2 sky-motion pass.
## Instances the real main scene, hides the HUD, switches to FPS (body
## hidden, pure sky framing), hides the uchumushi cloud, and:
##  - shot30: pins the sky clock to t=280 s — the giant passing nebula
##    is at its peak envelope (p = 280/600 = 0.467, e = 1) — and aims
##    at its centre, so the cloud fills about half the sky.
##  - shot31: pins the clock to t=15 s (the Phase 2.0/2.2 diagnostic
##    conditions, events dark) and aims straight at the previously
##    affected direction — the mirror of the galaxy-band south pole,
##    where the mis-normalised BAND_N used to NaN a pure-black disc.
##    The frame must show ordinary echoed sky, no disc.
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v9.tscn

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


## Teleport the player and set its view basis (mirrors shots.gd's math).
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
	# Non-blank check: mean luminance over a coarse sample grid.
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

	var pos := Vector3(18, 3, 4)
	# Shot 30: giant nebula at peak. Its centre at p=0.467 sits at
	# roughly (-0.164, 0.160, -0.977); aim straight at it.
	_sky_mat.set_shader_parameter("meteor_time_override", 280.0)
	_aim(pos, Vector3(-0.16, 0.17, -0.97), Vector3.UP)
	await _wait_real(0.8)
	await _snap("shot30_nebula_close.png")

	# Shot 31: the formerly black-disc direction (mirror of -BAND_N),
	# under the same pinned conditions the diagnosis used.
	_sky_mat.set_shader_parameter("meteor_time_override", 15.0)
	_aim(pos, Vector3(-0.29, 0.94, -0.21), Vector3.UP)
	await _wait_real(0.8)
	await _snap("shot31_echo_fix.png")

	print("ALL SHOTS DONE")
	get_tree().quit()
