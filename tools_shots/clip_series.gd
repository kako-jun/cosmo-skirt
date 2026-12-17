extends Node
## Issue #34: per-frame time series of a drop onto the shell.
##   CLIP_TICKS=60 CLIP_H=1.0 godot --headless --path . res://tools_shots/clip_series.tscn
func _ready() -> void:
	var ticks := int(OS.get_environment("CLIP_TICKS")) if OS.get_environment("CLIP_TICKS") != "" else 60
	var h := float(OS.get_environment("CLIP_H")) if OS.get_environment("CLIP_H") != "" else 1.0
	Engine.physics_ticks_per_second = ticks
	var m: Node = load("res://main.tscn").instantiate()
	add_child(m)
	await get_tree().process_frame
	await get_tree().process_frame
	var p: CharacterBody3D = m.get("_player")
	var a: Node3D = m.get("_asteroid")
	for dd in _dirs():
		var d: Vector3 = dd.normalized()
		var sh := float(a.call("surface_height", d))
		p.velocity = Vector3.ZERO
		if OS.get_environment("CLIP_NORESET") == "":
			p.set("_facet_active", false)
		p.global_position = a.global_position + d * (sh + 0.6 + h)
		var worst := -9.0
		var line := ""
		for i in int(1.5 * ticks):
			await get_tree().physics_frame
			var rel: Vector3 = p.global_position - a.global_position
			var up := rel.normalized()
			var f := rel - up * 0.6
			if i > 30:
				worst = maxf(worst, float(a.call("surface_height", f.normalized())) - f.length())
		print("TELE worst feet-below-visual after landing: %.3f" % worst)
	get_tree().quit()


func _dirs() -> Array:
	var out := []
	for i in 10:
		var k := i * 4 + 1
		var y := 1.0 - 2.0 * (float(k) + 0.5) / 48.0
		var r := sqrt(1.0 - y * y)
		var t := 2.399963 * float(k)
		out.append(Vector3(cos(t) * r, y, sin(t) * r))
	return out
