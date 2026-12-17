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
	# Window approach: stand at decreasing radii along the window axis (outside, mouth,
	# tunnel, room), settle, snap, and test whether the line eye -> camera crosses a collider.
	var w := Vector3(5.5, 0.7, 0.0).normalized()
	var cam: Camera3D = p.get("_cam")
	var n := 0
	for r in [9.0, 7.4, 6.6, 5.8, 4.8, 3.6]:
		p.global_position = a.global_position + w * r
		p.velocity = Vector3.ZERO
		p.set("_facet_active", false)
		p.set("_cam_ready", false)
		p.set("_pitch", 0.2)
		p.set("_yaw", 0.0)
		for k in 4:
			await get_tree().physics_frame
		var eye: Vector3 = p.global_position + (p.get("_smooth_up") as Vector3) * 0.45
		var q := PhysicsRayQueryParameters3D.create(eye, cam.global_position)
		q.exclude = [p.get_rid()]
		var h := p.get_world_3d().direct_space_state.intersect_ray(q)
		print("WALL r=%.1f eye-cam=%.2f behind-collider=%s wall-from-eye=%s" % [(p.global_position - a.global_position).length(), eye.distance_to(cam.global_position), not h.is_empty(), "%.2f" % eye.distance_to(h["position"]) if not h.is_empty() else "-"])
		await _snap("win%d" % n)
		n += 1
	await _gin_cases(p, a)
	get_tree().quit()


## Hand-over cases: print the camera's largest single-frame move (m) over 45 frames after
## entering gravity (the avatar itself moves <= 0.25 m/frame). A jump of metres = a bug.
func _gin_cases(p: CharacterBody3D, a: Node3D) -> void:
	var cam: Camera3D = p.get("_cam")
	var d := Vector3(-0.3, 0.9, 0.3).normalized()
	for case_name in ["plain", "after-shift", "from-fps"]:
		p.global_position = a.global_position + d * 12.0
		p.velocity = Vector3.ZERO
		p.set("_facet_active", false)
		p.set("_pitch", 0.4)
		for k in 20:
			await get_tree().physics_frame
		if case_name == "from-fps":
			p.set("_fps", true)
			for k in 4:
				await get_tree().physics_frame
		# Teleport next to the rock (as a shift does) and enter gravity at once.
		p.global_position = a.global_position + d * 7.4
		p.velocity = Vector3.ZERO
		if case_name != "plain":
			p.set("_cam_ready", false)
		p.call("_enter_facet")
		if case_name == "from-fps":
			p.set("_fps", false)
		var prev := cam.global_position
		var mx := 0.0
		var skip := 0 if case_name == "plain" else 2  # the cut itself is intended
		for k in 45:
			await get_tree().physics_frame
			if k >= skip:
				mx = maxf(mx, cam.global_position.distance_to(prev))
			prev = cam.global_position
		print("GIN %-11s max camera step per frame=%.3f m" % [case_name, mx])
