extends Node
## Screenshot harness for the avatar front pass (cloth collar ribbon,
## kimono overlap front, black mask frame). Zero-G portraits:
## - shot37_front_ribbon.png: girl, close front portrait — mask frame,
##   face through the hole, collar cloth + overlap seam below
## - shot37b_front_boy.png / shot37c_front_monster.png: same framing
## - shot37d_lid_girl.png: blink lid forced visible through the hole
## - shot38_front_tps.png: girl at TPS distance, front three-quarter
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v13.tscn

const OUT := "res://shots"

var _main: Node
var _player: CharacterBody3D
var _asteroid: Node3D
var _hud: CanvasLayer
var _cam: Camera3D


func _ready() -> void:
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_asteroid = _main.get("_asteroid")
	_hud = _main.get("_hud")
	_hud.visible = false
	_cam = Camera3D.new()
	add_child(_cam)
	_run()


func _wait_real(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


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
	_asteroid.set("drift_velocity", Vector3.ZERO)
	_player.set("_blink_timer", 99.0)  # Eyes stay open unless forced.
	# Zero-G portrait on the star side, body facing the camera side.
	var pdir := Vector3(0.3, 0.25, -0.9).normalized()
	var ppos := pdir * 15.5  # Outside the gravity field: pure drift.
	_aim(ppos, Vector3.ZERO, Vector3.UP)
	_player.velocity = Vector3.ZERO
	await _wait_real(1.2)  # Let the zero-G float pose open up.
	var vb: Basis = _player.get("_view_basis")
	var face := -vb.z
	var right := vb.x
	var upv := vb.y
	# Close front portrait: the helmet fills the frame height so the
	# mask frame and the chest front below it can be judged directly.
	var head := ppos + upv * 0.42
	var cam_pos := ppos + face * 1.05 + right * 0.12 + upv * 0.40
	_cam.look_at_from_position(cam_pos, head, upv)
	_cam.current = true
	await _wait_real(0.4)

	var names := ["boy", "girl", "monster"]
	var files := ["shot37b_front_boy.png", "shot37_front_ribbon.png", "shot37c_front_monster.png"]
	for i in 3:
		_player.call("set_face_variant", i)
		await _wait_real(0.4)
		await _snap(files[i])
		print("variant ", names[i], " done")
	# Blink lid through the mask hole (girl).
	_player.call("set_face_variant", 1)
	var lid := _player.get("_lid") as MeshInstance3D
	lid.visible = true
	await _snap("shot37d_lid_girl.png")
	lid.visible = false

	# TPS-distance front three-quarter (girl): the whole avatar, so
	# the front reads at gameplay distance.
	var cam2 := ppos + face * 2.2 + right * 0.85 + upv * 0.5
	_cam.look_at_from_position(cam2, ppos + upv * 0.12, upv)
	await _wait_real(0.4)
	await _snap("shot38_front_tps.png")
	_player.call("set_face_variant", 0)
	get_tree().quit()
