extends Node
## Numeric check for the ear roots (Issue #56). For every vertex of each ear's
## base ring:
##  1. ideal sphere: distance from the helmet centre minus the radius (<= 0);
##  2. the REAL drawn helmet, SphereMesh(18 segments, 9 rings): the vertex must be
##     inside the actual triangle faces (ray from the centre through the vertex hits
##     the mesh farther out than the vertex), and not absurdly deep
##     (within 3 x EAR_RIM_SINK + the low-poly dip).
## Exit code 0 on PASS, 1 on FAIL.
##   godot --headless --path . res://tools_shots/check_ears.tscn
func _ready() -> void:
	var E := preload("res://ears.gd")
	var sm := SphereMesh.new()
	sm.radius = E.HELMET_R
	sm.height = E.HELMET_R * 2.0
	sm.radial_segments = 18
	sm.rings = 9
	var sa: Array = sm.get_mesh_arrays()
	var sv: PackedVector3Array = sa[Mesh.ARRAY_VERTEX]
	var si: PackedInt32Array = sa[Mesh.ARRAY_INDEX]
	var mesh: ArrayMesh = E.make_mesh()
	var v: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var per_ear := E.SEGS * 4 + 1
	var ok := true
	var max_dip := 0.0
	for ear in 2:
		var line := ""
		for k in E.SEGS:
			var p := v[ear * per_ear + k] - E.HELMET_CENTER
			var ideal := p.length() - E.HELMET_R
			# Real face along the ray from the centre.
			var dir := p.normalized()
			var face_r := -1.0
			for t in range(0, si.size(), 3):
				var hit = Geometry3D.ray_intersects_triangle(Vector3.ZERO, dir, sv[si[t]], sv[si[t + 1]], sv[si[t + 2]])
				if hit == null:
					hit = Geometry3D.ray_intersects_triangle(Vector3.ZERO, dir, sv[si[t]], sv[si[t + 2]], sv[si[t + 1]])
				if hit != null:
					face_r = (hit as Vector3).length()
					break
			var real := p.length() - face_r  # <= 0: inside the drawn surface.
			max_dip = maxf(max_dip, E.HELMET_R - face_r)
			line += "%+.4f/%+.4f " % [ideal, real]
			if ideal > 0.0 or face_r < 0.0 or real > 0.0:
				ok = false
			if real < -(3.0 * E.EAR_RIM_SINK + 0.0046):
				ok = false  # Sunk absurdly deep.
		print("ear ", ear, " base rim (ideal / real-face dist, m): ", line)
	print("low-poly max dip: %.4f m; RESULT: %s" % [max_dip, "PASS" if ok else "FAIL"])
	get_tree().quit(0 if ok else 1)
