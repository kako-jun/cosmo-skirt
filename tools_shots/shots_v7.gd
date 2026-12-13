extends Node
## Screenshot harness for the Phase 2.0 galaxy pass.
## Instances the real main scene, hides the HUD, switches to FPS (body
## hidden, pure sky framing), pins the meteor clock / comet progress on
## the sky material so the frames stay clean, and aims the view at the
## new shaped galaxies.
## Run with:
##   xvfb-run -a godot --path . --resolution 1280x720 res://tools_shots/shots_v7.tscn

const OUT := "res://shots"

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


func _set_fps(on: bool) -> void:
	_player.set("_fps", on)
	_player.get("_body").visible = not on
	if on:
		_hide_visuals(_player)


## FPS in the game hides the body root, but a dark part of the head
## assembly still renders at the frame's left edge (pre-existing).
## For clean sky frames, hide every visual under the player (harness
## only — the game itself is untouched).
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
	print("SHOT ", file_name, " err=", err, " size=", img.get_size())


func _run() -> void:
	_hud.visible = false
	_set_fps(true)
	# Hide the uchumushi cloud: at the FPS eye position its billboards
	# sit centimetres from the camera and fill the frame with bokeh.
	_main.get("_uchumushi").visible = false
	# NOTE: a pure-black disc sits in the sky near the half/half
	# boundary in the -X/+Y direction (pre-existing, Phase 1.8 or
	# earlier — bisection showed it comes from the outer mirror-echo
	# term, not from scene geometry or the galaxies). Shot 26 aims a
	# few degrees right of the hero galaxy so the disc (71 deg away
	# from it) stays out of frame.
	# Pin the sky events off: t=15.0 leaves every meteor slot dark, and
	# comet progress 0.999 is past its fade-out envelope.
	for child in _main.get_children():
		if child is WorldEnvironment:
			var mat: ShaderMaterial = child.environment.sky.sky_material
			mat.set_shader_parameter("meteor_time_override", 15.0)
			mat.set_shader_parameter("comet_progress_override", 0.999)

	var pos := Vector3(18, 3, 4)
	# Shot 25: wide — hero face-on spiral (upper left) and the tilted
	# Andromeda-like galaxy (right) in one frame; aim between them.
	_aim(pos, Vector3(0.203, 0.305, -0.931), Vector3.UP)
	await _wait_real(0.8)
	await _snap("shot25_galaxies.png")

	# Shot 26: close — the hero face-on spiral large, slightly left of
	# centre (aim offset right of it, see the disc note above).
	_aim(Vector3(38, 14, -22), Vector3(0.109, 0.326, -0.939), Vector3.UP)
	await _wait_real(1.2)
	await _snap("shot26_galaxy_close.png")

	print("ALL SHOTS DONE")
	get_tree().quit()
