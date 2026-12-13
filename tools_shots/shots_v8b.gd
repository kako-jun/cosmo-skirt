extends Node
## TEMPORARY retake harness for the Phase 2.1 hagoromo pass.
## Shot 28/29 only. The landing spot used by earlier harnesses is a
## crater-rim wedge where is_on_floor() stays false and the gravity
## code keeps accumulating downward velocity — which the hagoromo
## trail system (correctly) reads as "falling", streaming the
## ribbons upward. To photograph the designed rest state (ribbons
## draping down the back), this harness PINS the player (velocity
## zeroed, position held, from _physics_process — parents run before
## children, so the pin lands before the player's own step) while
## the follow camera frames the back, then the front from a raised
## offset (the v8 front camera sat at surface level on the curved
## shell and ended up under the avatar).
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v8b.tscn

const OUT := "res://shots"

var _main: Node
var _player: CharacterBody3D
var _asteroid: Node3D
var _hud: CanvasLayer
var _cam: Camera3D
var _pin := false
var _pin_pos := Vector3.ZERO


func _ready() -> void:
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


func _physics_process(_delta: float) -> void:
	if _pin and _player != null:
		_player.velocity = Vector3.ZERO
		_player.global_position = _pin_pos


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

	# Land at the usual shoulder spot, then pin at the rest position
	# so the ribbons settle into their zero-velocity drape.
	var n := Vector3(1.0, 0.75, 0.55).normalized()
	_aim(n * 7.6, Vector3(5.5, 0.7, 0), n)
	await _settle_on_floor()
	_aim(_player.global_position, Vector3(5.5, 0.7, 0), _player.get("gravity_up"))
	_pin_pos = _player.global_position
	_pin = true
	# Let the trail direction forget the fall (chase rate 2.8/s).
	var end := Time.get_ticks_msec() + 1600
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame

	# ---------- Shot 28 (retake): TPS back, ribbons draped ----------
	await _follow_for(0.5, Vector3(0.0, 0.55, 2.7), Vector3(0, -0.05, 0.35))
	await _snap("shot28_hagoromo_back.png")

	# ---------- Shot 29 (retake): front, raised camera ----------
	await _follow_for(0.5, Vector3(0.45, 0.62, -1.85), Vector3(0, 0.22, 0))
	await _snap("shot29_hagoromo_front.png")

	_pin = false
	print("ALL SHOTS DONE")
	get_tree().quit()
