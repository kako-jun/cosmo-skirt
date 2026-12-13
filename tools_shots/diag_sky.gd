extends Node
## TEMPORARY diagnostic harness for the Phase 2.2 sky pass.
## Renders the sky (real main scene, HUD/uchumushi/player visuals
## hidden, FPS) aimed at a sweep of directions around the reported
## black-disc area (half/half boundary, -X/+Y) plus controls, and
## saves PNGs to /tmp/diag/<tag>_aim<i>.png for offline analysis.
##
## User args:
##   --shader res://path.gdshader   swap the sky shader (default: real)
##   --tag name                     output tag (default: base)
##
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 \
##     res://tools_shots/diag_sky.tscn -- --tag base

const AIMS: Array[Vector3] = [
	Vector3(-0.707, 0.707, 0.0),   # 0 boundary, upper left
	Vector3(-0.85, 0.45, 0.10),    # 1
	Vector3(-0.60, 0.75, 0.10),    # 2
	Vector3(-0.75, 0.55, -0.15),   # 3 slightly inner
	Vector3(-0.75, 0.55, 0.25),    # 4 outer side
	Vector3(0.30, 0.30, -0.90),    # 5 inner control
	Vector3(0.70, -0.50, 0.40),    # 6 outer control
	Vector3(-0.90, 0.25, 0.05),    # 7
	Vector3(-0.40, 0.85, 0.05),    # 8
]

var _main: Node
var _player: CharacterBody3D
var _hud: CanvasLayer
var _tag := "base"
var _shader_path := ""


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if args[i] == "--tag" and i + 1 < args.size():
			_tag = args[i + 1]
			i += 1
		elif args[i] == "--shader" and i + 1 < args.size():
			_shader_path = args[i + 1]
			i += 1
		i += 1
	DirAccess.make_dir_recursive_absolute("/tmp/diag")
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_hud = _main.get("_hud")
	_run()


func _wait_real(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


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
	var err := img.save_png("/tmp/diag/" + file_name)
	print("SHOT ", file_name, " err=", err, " size=", img.get_size())


func _run() -> void:
	_hud.visible = false
	_player.set("_fps", true)
	_player.get("_body").visible = false
	_hide_visuals(_player)
	_main.get("_uchumushi").visible = false
	for child in _main.get_children():
		if child is WorldEnvironment:
			var mat: ShaderMaterial = child.environment.sky.sky_material
			if _shader_path != "":
				mat.shader = load(_shader_path)
			mat.set_shader_parameter("meteor_time_override", 15.0)
			mat.set_shader_parameter("comet_progress_override", 0.999)
	var pos := Vector3(18, 3, 4)
	for idx in AIMS.size():
		_aim(pos, AIMS[idx], Vector3.UP)
		await _wait_real(0.45)
		await _snap("%s_aim%d.png" % [_tag, idx])
	print("DIAG DONE tag=", _tag)
	get_tree().quit()
