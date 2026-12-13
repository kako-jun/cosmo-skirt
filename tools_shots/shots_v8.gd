extends Node
## TEMPORARY screenshot harness for the Phase 2.1 hagoromo pass.
## Instances the real main scene and frames the avatar with its own
## current camera (the TPS rig can never show the front), following
## the body transform each frame. Saves PNGs into res://shots/.
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v8.tscn

const OUT := "res://shots"

var _main: Node
var _player: CharacterBody3D
var _asteroid: Node3D
var _hud: CanvasLayer
var _cam: Camera3D


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_asteroid = _main.get("_asteroid")
	_hud = _main.get("_hud")
	_cam = Camera3D.new()
	_cam.fov = 55.0
	add_child(_cam)
	_cam.current = true
	_run()


## Teleport the player and set its view basis (mirrors player.gd's math).
func _aim(from_pos: Vector3, target: Vector3, up_hint: Vector3) -> void:
	_player.velocity = Vector3.ZERO
	_player.global_position = from_pos
	var fwd := (target - from_pos).normalized()
	var back := -fwd
	var right := up_hint.cross(back)
	if right.length() < 0.001:
		right = Vector3(0, 0, -1)
	right = right.normalized()
	var up2 := back.cross(right).normalized()
	_player.set("_view_basis", Basis(right, up2, back))


func _settle_on_floor(max_frames: int = 300) -> void:
	var i := 0
	while not _player.is_on_floor() and i < max_frames:
		await get_tree().physics_frame
		i += 1
	for j in 6:
		await get_tree().physics_frame
	print("settled: on_floor=", _player.is_on_floor(), " pos=", _player.global_position)


## Place the harness camera at a body-local offset looking at a
## body-local target. Call every frame while waiting (see _follow_for).
func _follow(local_off: Vector3, local_target: Vector3) -> void:
	var bt: Transform3D = _player.get("_body").global_transform
	_cam.global_position = bt * local_off
	_cam.look_at(bt * local_target, bt.basis.y.normalized())


func _follow_for(sec: float, off: Vector3, tgt: Vector3) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		_follow(off, tgt)
		await get_tree().process_frame
	_follow(off, tgt)


func _snap(file_name: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(OUT + "/" + file_name)
	print("SHOT ", file_name, " err=", err, " size=", img.get_size())


func _run() -> void:
	_hud.visible = false

	# ---------- Shot 27: drifting, ribbons streaming behind ----------
	_aim(Vector3(24, 4, 0), Vector3(0, 0, 0), Vector3.UP)
	# Hold a steady forward drift (reset velocity every frame; the
	# drift damping would otherwise bleed it off) so the hagoromo
	# trails behind the body for the whole take.
	var end := Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < end:
		var vb: Basis = _player.get("_view_basis")
		_player.velocity = -vb.z * 5.0
		_follow(Vector3(1.5, 0.65, 3.3), Vector3(0, 0.05, 0.4))
		await get_tree().process_frame
	await _snap("shot27_hagoromo_drift.png")

	# ---------- Shot 28: standing on the rock, TPS back view ----------
	var n := Vector3(1.0, 0.75, 0.55).normalized()
	_aim(n * 7.6, Vector3(5.5, 0.7, 0), n)
	await _settle_on_floor()
	_aim(_player.global_position, Vector3(5.5, 0.7, 0), _player.get("gravity_up"))
	await _follow_for(0.9, Vector3(0.0, 0.55, 2.7), Vector3(0, -0.05, 0.35))
	await _snap("shot28_hagoromo_back.png")

	# ---------- Shot 29: same spot, front view (furisode + face) ------
	await _follow_for(0.5, Vector3(0.5, 0.30, -2.0), Vector3(0, 0.12, 0))
	await _snap("shot29_hagoromo_front.png")

	print("ALL SHOTS DONE")
	get_tree().quit()
