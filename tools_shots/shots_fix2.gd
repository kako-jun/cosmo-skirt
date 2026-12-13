extends Node
## TEMPORARY: restores shot2 with the original (first-run) framing —
## TPS on the surface under the starry side, rock curving away.
## The window does not read in any TPS surface framing tried (it is small
## and dark from outside at grazing angles); it is clearly visible in
## shot3 (from inside) and shot5 (FPS from the front) instead.

var _main: Node
var _player: CharacterBody3D
var _hud: CanvasLayer


func _ready() -> void:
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


func _run() -> void:
	_hud.visible = false
	var n := Vector3(1.0, 0.75, 0.55).normalized()
	_aim(n * 7.6, Vector3(5.5, 0.7, 0), n)
	var i := 0
	while not _player.is_on_floor() and i < 300:
		await get_tree().physics_frame
		i += 1
	for j in 6:
		await get_tree().physics_frame
	_aim(_player.global_position, Vector3(5.5, 0.7, 0), _player.get("gravity_up"))
	await _wait_real(0.3)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	print("SHOT shot2_surface.png err=", img.save_png("res://shots/shot2_surface.png"))
	get_tree().quit()
