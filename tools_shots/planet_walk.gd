extends SceneTree
## #86: godot --headless --fixed-fps 60 --script res://tools_shots/planet_walk.gd

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	seed(86)
	var game: Node = load("res://main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var player: CharacterBody3D = game.get("_player")
	var rock: Node3D = game.get("_asteroid")
	var cam: Camera3D = player.get("_cam")
	rock.set("drift_velocity", Vector3.ZERO)
	# Start at the north pole, facing the local horizon. Walk without look input.
	player.global_position = rock.global_position + Vector3.UP * (float(rock.call("surface_height", Vector3.UP)) + 1.0)
	player.call("initialize_spawn_view")
	player.set("_pitch", 0.0)  # Exercise a level walk independently of the starting tilt.
	player.call("set_input_override", Vector3.ZERO, true)
	for i in 90:
		await physics_frame
	var start := (player.global_position - rock.global_position).normalized()
	var arc := 0.0
	var tilt := 0.0
	var lost := 0
	var outside := 0
	player.call("set_input_override", Vector3.FORWARD, true)
	for i in 480:
		await physics_frame
		var up := (player.global_position - rock.global_position).normalized()
		arc = maxf(arc, rad_to_deg(start.angle_to(up)))
		tilt = maxf(tilt, absf(90.0 - rad_to_deg(up.angle_to(-cam.global_basis.z))))
		if not player.get("in_gravity"):
			outside += 1
		if cam.is_position_behind(player.global_position) or not root.get_visible_rect().has_point(cam.unproject_position(player.global_position)):
			lost += 1
	print("Planet walk: arc=%.1f deg, max tilt=%.1f deg, outside gravity=%d, offscreen=%d" % [arc, tilt, outside, lost])
	# Require substantial travel so a blocked or stationary player cannot pass.
	quit(1 if arc < 90.0 or tilt > 20.0 or outside > 0 or lost > 0 else 0)
