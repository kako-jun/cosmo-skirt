extends Node
## TEMPORARY screenshot harness for the Phase 1.7 avatar pass.
## Instances the real main scene and saves into res://shots/:
## - shot14_avatar_tps.png: normal TPS gameplay distance (player camera)
## - shot13_avatar_v2.png: front three-quarter close-up (harness camera)
## - shot15_interior_lamp.png: interior with the follow lamp on, plus a
##   lamp-off twin used only for a brightness comparison (then deleted).
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v4.tscn

const OUT := "res://shots"

var _main: Node
var _player: CharacterBody3D
var _asteroid: Node3D
var _hud: CanvasLayer
var _cam: Camera3D
var _lamp: OmniLight3D


func _ready() -> void:
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = _main.get("_player")
	_asteroid = _main.get("_asteroid")
	_hud = _main.get("_hud")
	_hud.visible = false
	_lamp = _player.get("_lamp")
	_cam = Camera3D.new()
	add_child(_cam)
	_run()


func _wait_real(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _settle_on_floor(max_frames: int = 400) -> void:
	var i := 0
	while not _player.is_on_floor() and i < max_frames:
		await get_tree().physics_frame
		i += 1
	for j in 6:
		await get_tree().physics_frame
	print("settled: on_floor=", _player.is_on_floor(), " pos=", _player.global_position)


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


func _set_fps(on: bool) -> void:
	_player.set("_fps", on)
	_player.get("_body").visible = not on


func _snap(file_name: String) -> Image:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(OUT + "/" + file_name)
	print("SHOT ", file_name, " err=", err, " size=", img.get_size())
	return img


func _mean_luma(img: Image, region := Rect2i()) -> Vector2:
	# Returns (mean luminance, fraction of near-white pixels) over a
	# pixel region (default: the whole frame).
	if region.size.x <= 0:
		region = Rect2i(0, 0, img.get_width(), img.get_height())
	var total := 0.0
	var hot := 0
	var n := 0
	var step := 4
	for y in range(region.position.y, region.position.y + region.size.y, step):
		for x in range(region.position.x, region.position.x + region.size.x, step):
			var c := img.get_pixel(x, y)
			var l := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			total += l
			if l > 0.92:
				hot += 1
			n += 1
	return Vector2(total / n, float(hot) / n)


func _run() -> void:
	# Stand on the rock near the potato patch (same framing family as
	# the Phase 1.6 surface shot) so both avatar shots have context.
	_asteroid.call("seed_moss")
	_asteroid.set("air", 40.0)
	_asteroid.call("plant_potato")
	var pn := Vector3(0.25, 1.0, 0.15).normalized()
	var stand := (pn + Vector3(0.38, -0.12, 0.30)).normalized()
	var sh := float(_asteroid.call("surface_height", stand))
	_aim(stand * (sh + 2.4), pn * float(_asteroid.call("surface_height", pn)), stand)
	await _settle_on_floor()
	var target := pn * float(_asteroid.call("surface_height", pn)) + pn * 0.2
	_aim(_player.global_position, target, _player.get("gravity_up"))
	await _wait_real(0.6)
	_aim(_player.global_position, target, _player.get("gravity_up"))
	await _wait_real(0.3)

	# ---------- Shot 14: normal TPS gameplay distance ----------
	(_player.get("_cam") as Camera3D).current = true
	await _snap("shot14_avatar_tps.png")

	# ---------- Shot 13: front three-quarter close-up ----------
	# A zero-G portrait on the star side: floating free, the whole body
	# — pointed hands and boots included — is in frame with nothing
	# hiding the feet (ground shots kept losing the boots behind the
	# rock's convex horizon).
	_player.set("_blink_timer", 99.0)  # Keep the eyes open for the portrait.
	var pdir := Vector3(0.3, 0.25, -0.9).normalized()
	var ppos := pdir * 15.5  # Outside the 13 m gravity field: pure drift.
	_aim(ppos, Vector3.ZERO, Vector3.UP)  # Body faces the rock / camera side.
	_player.velocity = Vector3.ZERO
	await _wait_real(1.2)  # Let the zero-G float pose open up.
	var vb: Basis = _player.get("_view_basis")
	var face := -vb.z
	var right := vb.x
	var upv := vb.y
	var cam_pos := ppos + face * 1.5 + right * 0.5 + upv * 0.10
	_cam.look_at_from_position(cam_pos, ppos + upv * 0.02, upv)
	_cam.current = true
	await _wait_real(0.4)
	await _snap("shot13_avatar_v2.png")

	# ---------- Shots 16/17: the other two face variants, same camera.
	_player.call("set_face_variant", 1)
	await _wait_real(0.4)
	await _snap("shot16_face_girl.png")
	_player.call("set_face_variant", 2)
	await _wait_real(0.4)
	await _snap("shot17_face_monster.png")
	_player.call("set_face_variant", 0)

	# ---------- Shot 15: interior, follow lamp ON vs OFF ----------
	_set_fps(true)
	(_player.get("_cam") as Camera3D).current = true
	_aim(Vector3(2.7, 0, 0), Vector3(5.8, 0.7, 0), Vector3(1, 0, 0))
	await _settle_on_floor()
	_aim(_player.global_position, Vector3(5.8, 0.7, 0), _player.get("gravity_up"))
	await _wait_real(0.6)
	_aim(_player.global_position, Vector3(5.8, 0.7, 0), _player.get("gravity_up"))
	await _wait_real(0.3)
	_lamp.visible = true
	var img_on := await _snap("shot15_interior_lamp.png")
	_lamp.visible = false
	var img_off := await _snap("shot15_interior_nolamp_tmp.png")
	_lamp.visible = true
	# Measure on the left wall region: wall-dominated, no window/sky.
	var wall := Rect2i(0, 0, int(img_on.get_width() * 0.30), img_on.get_height())
	var on_stats := _mean_luma(img_on, wall)
	var off_stats := _mean_luma(img_off, wall)
	print("LAMP_CHECK on: mean_luma=", snappedf(on_stats.x, 0.001),
		" hot=", snappedf(on_stats.y * 100.0, 0.01), "%",
		" | off: mean_luma=", snappedf(off_stats.x, 0.001),
		" hot=", snappedf(off_stats.y * 100.0, 0.01), "%",
		" | lift=", snappedf((on_stats.x - off_stats.x) / maxf(off_stats.x, 0.001) * 100.0, 0.1), "%")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(OUT + "/shot15_interior_nolamp_tmp.png"))
	_set_fps(false)

	print("ALL V4 SHOTS DONE")
	get_tree().quit()
