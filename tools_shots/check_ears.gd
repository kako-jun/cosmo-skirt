extends Node
## Numeric check for the ear roots (Issue #56): for every vertex of each
## ear's base ring, distance from the helmet centre minus the helmet radius
## (must be <= 0 so the whole base rim is inside the sphere).
##   godot --headless --path . res://tools_shots/check_ears.tscn
func _ready() -> void:
	var E := preload("res://ears.gd")
	var mesh: ArrayMesh = E.make_mesh()
	var v: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var per_ear := E.SEGS * 4 + 1
	var worst := -9.0
	for ear in 2:
		var line := ""
		for si in E.SEGS:
			var d := (v[ear * per_ear + si] - E.HELMET_CENTER).length() - E.HELMET_R
			worst = maxf(worst, d)
			line += "%+.4f " % d
		print("ear ", ear, " base rim (dist - R, m): ", line)
	print("WORST base-rim excess (must be <= 0): %+.4f" % worst, " -> ", "OK" if worst <= 0.0 else "GAP")
	get_tree().quit()
