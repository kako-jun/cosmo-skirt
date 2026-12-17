extends Node
## Cost of one skirt rebuild vs one collar-ribbon rebuild (Issue #41).
##   godot --headless --path . res://tools_shots/bench_skirt.tscn
func _ready() -> void:
	var main = load("res://main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var p = main.get("_player")
	var sk = p.get("_skirt")
	var N := 2000
	for rep in 3:
		var t0 := Time.get_ticks_usec()
		for i in N:
			sk.update(i * 0.016, 0.6, 0.0, Vector3(0.01, 0, 0.01))
		var t1 := Time.get_ticks_usec()
		for i in N:
			p.call("_update_front_ribbons", 0.016)
		var t2 := Time.get_ticks_usec()
		for i in N:
			p.call("_update_hagoromo", 0.016)
		var t3 := Time.get_ticks_usec()
		print("per call us: skirt=", (t1 - t0) / float(N), " collar=", (t2 - t1) / float(N), " hagoromo=", (t3 - t2) / float(N))
	get_tree().quit()
