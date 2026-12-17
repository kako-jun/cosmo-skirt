extends Node
## Per-frame cost of the kimono flutter (Issue #42): panel rebuild + collar strips.
##   godot --path . res://tools_shots/bench_kimono.tscn
func _ready() -> void:
	var main = load("res://main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var p = main.get("_player")
	var N := 2000
	for rep in 3:
		var t0 := Time.get_ticks_usec()
		for i in N:
			p.call("_update_front_panels")
		var t1 := Time.get_ticks_usec()
		for i in N:
			p.call("_update_front_ribbons", 0.016)
		var t2 := Time.get_ticks_usec()
		print("per call us: panel=", (t1 - t0) / float(N), " collar=", (t2 - t1) / float(N))
	get_tree().quit()
