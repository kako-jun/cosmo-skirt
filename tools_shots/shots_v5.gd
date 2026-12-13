extends Node
## TEMPORARY screenshot harness for the Phase 1.8 sky pass + uchumushi.
## Instances the real main scene and saves into res://shots/:
## - shot18_sky_nebula.png: wide on the close colourful nebulae
##   (sky events pinned OFF via shader overrides)
## - shot19_sky_comet.png: the giant comet at progress 0.45
## - shot20_sky_meteors.png: meteor slot 0 mid-flight (t = 0.575)
## - shot21_uchumushi.png: TPS in zero-G, the mote cloud around the avatar
## Comet/meteor aiming mirrors the sky.gdshader path math exactly.
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v5.tscn

const OUT := "res://shots"

# Mirrors of the sky.gdshader constants.
const COMET_S := Vector3(-0.62, 0.38, -0.68)
const COMET_V := Vector3(0.85, -0.30, 0.35)
const COMET_LEN := 1.7
const MET0_S := Vector3(0.30, 0.62, -0.72)
const MET0_V := Vector3(-0.85, -0.35, 0.15)
const MET0_LEN := 0.55
const MET0_DUR := 1.15

var _main: Node
var _player: CharacterBody3D
var _hud: CanvasLayer
var _cam: Camera3D
var _sky_mat: ShaderMaterial


func _ready() -> void:
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_hud = _main.get("_hud")
	_hud.visible = false
	for child in _main.get_children():
		if child is WorldEnvironment:
			_sky_mat = (child as WorldEnvironment).environment.sky.sky_material
	_cam = Camera3D.new()
	add_child(_cam)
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
	print("SHOT ", file_name, " err=", err, " size=", img.get_size())


func _tangent(s_raw: Vector3, v_raw: Vector3) -> Vector3:
	var s := s_raw.normalized()
	return (v_raw - s * v_raw.dot(s)).normalized()


func _aim_dir(from_pos: Vector3, dir: Vector3) -> void:
	_cam.look_at_from_position(from_pos, from_pos + dir.normalized() * 10.0, Vector3.UP)
	_cam.current = true


func _run() -> void:
	var cam_pos := Vector3(26, 8, 16)

	# ---------- Shot 18: nebulae wide, events pinned off ----------
	_sky_mat.set_shader_parameter("meteor_time_override", 3.0)   # All slots idle.
	_sky_mat.set_shader_parameter("comet_progress_override", 1.0)  # Fully faded.
	_aim_dir(cam_pos, Vector3(0.06, 0.24, -0.97))
	await _wait_real(0.5)
	await _snap("shot18_sky_nebula.png")

	# ---------- Shot 19: giant comet at progress 0.45 ----------
	_sky_mat.set_shader_parameter("comet_progress_override", 0.45)
	var cs := COMET_S.normalized()
	var cv := _tangent(COMET_S, COMET_V)
	var aim_pt: Vector3 = cs + cv * (0.45 * COMET_LEN - 0.40)  # A bit behind the head.
	_aim_dir(cam_pos, aim_pt)
	await _wait_real(0.5)
	await _snap("shot19_sky_comet.png")

	# ---------- Shot 20: meteor slot 0 mid-flight ----------
	_sky_mat.set_shader_parameter("comet_progress_override", 1.0)
	_sky_mat.set_shader_parameter("meteor_time_override", 0.575)
	var ms := MET0_S.normalized()
	var mv := _tangent(MET0_S, MET0_V)
	var prog := 0.575 / MET0_DUR
	var m_aim: Vector3 = ms + mv * (prog * MET0_LEN - 0.115)  # Trail midpoint.
	_aim_dir(cam_pos, m_aim)
	await _wait_real(0.5)
	await _snap("shot20_sky_meteors.png")

	# ---------- Shot 21: uchumushi around the avatar (TPS, zero-G) ----------
	_sky_mat.set_shader_parameter("meteor_time_override", -1.0)
	_sky_mat.set_shader_parameter("comet_progress_override", -1.0)
	var uchu: Node = _main.get("_uchumushi")
	var motes: GPUParticles3D = uchu.get("motes")
	motes.amount = 340  # Denser for the portrait; the game default is 220.
	motes.restart()
	_player.set("_blink_timer", 99.0)
	var pdir := Vector3(0.3, 0.25, -0.9).normalized()
	var ppos := pdir * 15.5  # Outside the gravity field: pure drift.
	_player.velocity = Vector3.ZERO
	_player.global_position = ppos
	var fwd := (Vector3.ZERO - ppos).normalized()
	var back := -fwd
	var right := Vector3.UP.cross(back).normalized()
	var up2 := back.cross(right).normalized()
	_player.set("_view_basis", Basis(right, up2, back))
	(_player.get("_cam") as Camera3D).current = true
	await _wait_real(1.6)
	await _snap("shot21_uchumushi.png")

	print("ALL V5 SHOTS DONE")
	get_tree().quit()
