extends RefCounted
## Cat ears on the helmet (Issue #43): two white, low-poly, rounded-cone
## bumps on the top left/right of the round helmet. Both ears are ONE
## ArrayMesh (one draw call, ~60 triangles). Parented to the rig, so they
## hide with the body in FPS view. Shape/size/position: constants below.

const HELMET_CENTER := Vector3(0.0, 0.47, 0.0)  # Mirrors the helmet sphere in player.gd.
const HELMET_R := 0.30
const EAR_SIZE := 0.50          # Ear height as a fraction of the helmet radius (0.25 = small, 0.7 = big).
const EAR_BASE_W := 0.62        # Base half-width as a fraction of ear height.
const EAR_BASE_D := 0.36        # Base half-depth (front-back) as a fraction of ear height: thin.
const EAR_TIP := 0.10           # Tip roundness: top ring radius as a fraction of base.
const EAR_POS_DEG := 42.0       # Angle of the ear root from straight up, toward the sides.
const EAR_BACK_DEG := 12.0      # Root shifted toward the back of the head.
const EAR_TILT_DEG := 14.0      # Extra outward lean of the ear axis.
const EAR_SINK := 0.025         # Root sunk into the shell so there is no gap.
# The helmet is a low-poly SphereMesh(18 segments, 9 rings): its drawn faces lie up to
# ~4.6 mm INSIDE the ideal sphere. The base ring must end inside the DRAWN surface, so
# the sink is that 4.6 mm plus margin (Issue #56).
const EAR_RIM_SINK := 0.010
const SEGS := 8
const COLOR := Color(0.97, 0.97, 0.98)
const RIM := Color(0.8, 0.9, 1.0)


static func make_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	var h := EAR_SIZE * HELMET_R
	# Rings along the ear axis: (height fraction, radius scale).
	var rings := [[0.0, 1.0], [0.45, 0.72], [0.82, 0.38], [1.0, EAR_TIP]]
	for side in [-1.0, 1.0]:
		var a := deg_to_rad(EAR_POS_DEG)
		var b := deg_to_rad(EAR_BACK_DEG)
		var d := Vector3(side * sin(a), cos(a), sin(b)).normalized()
		var tilt := deg_to_rad(EAR_TILT_DEG)
		var axis := (d + Vector3(side * sin(tilt), 0.0, 0.0)).normalized()
		var right := axis.cross(Vector3(0, 0, 1)).normalized()  # Along the wide side.
		var fwd := right.cross(axis).normalized()               # Front-back (thin).
		var root := HELMET_CENTER + d * (HELMET_R - EAR_SINK)
		var base := verts.size()
		for ri in rings.size():
			var f: float = rings[ri][0]
			var sc: float = rings[ri][1]
			for si in SEGS:
				var ang := TAU * si / SEGS
				var off := right * (cos(ang) * EAR_BASE_W * h * sc) + fwd * (sin(ang) * EAR_BASE_D * h * sc)
				var pt := root + axis * (h * f + EAR_SINK) + off
				if ri == 0:
					pt = _sink_into_sphere(pt, axis)
				verts.append(pt)
				norms.append((off.normalized() * 0.8 + axis * 0.3).normalized())
		for ri in rings.size() - 1:
			for si in SEGS:
				var s2 := (si + 1) % SEGS
				var p := base + ri * SEGS + si
				var q := base + ri * SEGS + s2
				var r2 := base + (ri + 1) * SEGS + si
				var s3 := base + (ri + 1) * SEGS + s2
				idx.append_array([p, q, r2, q, s3, r2])
		# Cap the tip.
		var tip := verts.size()
		verts.append(root + axis * (h + EAR_SINK))
		norms.append(axis)
		var last := base + (rings.size() - 1) * SEGS
		for si in SEGS:
			idx.append_array([last + si, last + (si + 1) % SEGS, tip])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Slide a base-ring vertex back along the ear axis until it lies inside the
## helmet sphere (by EAR_RIM_SINK). The ring is a flat circle on a curved,
## tilted surface, so its outer rim would otherwise float off the shell.
static func _sink_into_sphere(p: Vector3, axis: Vector3) -> Vector3:
	var rm := HELMET_R - EAR_RIM_SINK
	var q := p - HELMET_CENTER
	if q.length() <= rm:
		return p
	var qa := q.dot(axis)
	# disc < 0 means the axis line never reaches the (smaller) sphere; clamp to 0 so we
	# slide to the closest approach instead of producing NaN.
	var disc := qa * qa - q.length_squared() + rm * rm
	var t := qa - sqrt(maxf(disc, 0.0))
	return p - axis * t
