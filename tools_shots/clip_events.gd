extends Node
## Issue #34: consecutive TPS frames around (a) a shift (teleport) and (b) a drop through the
## window hole into the room.
##   CLIP_OUT=prefix xvfb-run -a godot --path . --resolution 540x960 --rendering-driver opengl3 res://tools_shots/clip_events.tscn
func _snap(name: String) -> void:
	for k in 3:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s_%s.png" % [OS.get_environment("CLIP_OUT"), name])


func _ready() -> void:
	var m: Node = load("res://main.tscn").instantiate()
	add_child(m)
	await get_tree().process_frame
	await get_tree().process_frame
	var p: CharacterBody3D = m.get("_player")
	var a: Node3D = m.get("_asteroid")
	var d := Vector3(-0.3, 0.9, 0.3).normalized()
	p.global_position = a.global_position + d * (float(a.call("surface_height", d)) + 1.0)
	p.set("_facet_active", false)
	for k in 90:
		await get_tree().physics_frame
	p.set("_pitch", -0.1)
	a.set("gas", 50.0)
	for k in 30:
		await get_tree().physics_frame
	await _snap("shift0_before")
	p.call("perform_shift")
	for k in 2:
		await get_tree().physics_frame
	await _snap("shift1_after")
	for k in 20:
		await get_tree().physics_frame
	await _snap("shift2_later")
	# Window drop.
	var w := Vector3(5.5, 0.7, 0.0).normalized()
	p.global_position = a.global_position + w * 7.5
	p.velocity = Vector3.ZERO
	p.set("_facet_active", false)
	p.set("_pitch", 0.3)
	var n := 0
	for k in 240:
		await get_tree().physics_frame
		if k % 40 == 0:
			await _snap("win%d" % n)
			n += 1
	get_tree().quit()
