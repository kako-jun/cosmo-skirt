extends RefCounted
## One flexible receiver cable (#73). Coordinates are in the suit rig,
## where the ground is at -0.70 m and the back of the suit is +Z.
const SIDES := 6
const ROOT_STEPS := 6
const FREE_STEPS := 20
const RINGS := ROOT_STEPS + FREE_STEPS + 1

var _mesh := ArrayMesh.new()
var _receiver := MeshInstance3D.new()
var _indices := PackedInt32Array()
var _circle := PackedVector2Array()
var _path := PackedVector3Array()
var _rest_curve := PackedVector3Array()
var _radii := PackedFloat64Array()
var _drag := PackedVector3Array()


func build(rig: Node3D, cable_mat: Material, tip_mat: Material) -> void:
	var cable := MeshInstance3D.new()
	cable.mesh = _mesh
	cable.material_override = cable_mat
	cable.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.add_child(cable)
	_receiver.mesh = _water_drop()
	_receiver.material_override = tip_mat
	_receiver.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.add_child(_receiver)
	_path.resize(RINGS)
	_drag.resize(FREE_STEPS + 1)
	for j in SIDES:
		_circle.append(Vector2.from_angle(TAU * j / SIDES))
	for i in RINGS - 1:
		for j in SIDES:
			var a := i * SIDES + j
			var b := i * SIDES + (j + 1) % SIDES
			_indices.append_array([a, a + SIDES, b, b, a + SIDES, b + SIDES])
	# Descend inside the waist, then pass under the hem between the feet.
	# Keep the elbow below the cloth even at its maximum outward swing.
	_path[0] = Vector3(0, -0.13, 0.18)
	_path[1] = Vector3(0, -0.38, 0.18)
	_path[2] = Vector3(0, -0.46, 0.19)
	_path[3] = Vector3(0, -0.52, 0.23)
	_path[4] = Vector3(0, -0.54, 0.32)
	_path[5] = Vector3(0, -0.54, 0.52)
	_path[ROOT_STEPS] = Vector3(0, -0.54, 0.72)
	for i in RINGS:
		_radii.append(lerpf(0.024, 0.017, float(i) / (RINGS - 1)))
	_rest_curve.resize(FREE_STEPS + 1)
	var root := _path[ROOT_STEPS]
	for i in range(1, FREE_STEPS + 1):
		var t := float(i) / FREE_STEPS
		# Keep the rising section aft of the sleeve and sweep to one
		# side so the tip remains legible from directly behind.
		_rest_curve[i] = root.bezier_interpolate(Vector3(0, -0.54, 1.56),
			Vector3(-1.27, -0.41, 1.09), Vector3(-1.04, 0.20, 1.39), t)
	update(0.0, 0.0, Vector3.ZERO, 0.0)


# Pull the crown of a small sphere to a point; keep its lower bowl round.
func _water_drop() -> ArrayMesh:
	var bead := SphereMesh.new()
	bead.radius = 0.058
	bead.height = 0.116
	bead.radial_segments = 12
	bead.rings = 8
	var arrays := bead.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in vertices.size():
		var p := vertices[i]
		var h := maxf(p.y / bead.radius, 0.0)
		var taper := 1.0 - 0.72 * h * h
		vertices[i] = Vector3(p.x * taper, p.y + 0.066 * h * h, p.z * taper)
		var n := normals[i]
		var slope := (h * taper + 1.44 * h * (1.0 - h * h)) / (1.0 + 0.132 * h / bead.radius)
		if h > 0.0:
			normals[i] = Vector3(n.x, slope, n.z).normalized()
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var drop := ArrayMesh.new()
	drop.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return drop


func update(delta: float, time: float, local_velocity: Vector3, floating: float) -> void:
	var trail := (-local_velocity / 6.0).limit_length()
	for i in range(1, FREE_STEPS + 1):
		var t := float(i) / FREE_STEPS
		var p := _rest_curve[i]
		var phase := time * 1.55 - 3.6 * t
		_drag[i] = _drag[i].lerp(trail, 1.0 - exp(-delta / (0.06 + 0.34 * t)))
		var motion := _drag[i] * Vector3(0.28, 0.18, 0.22)
		motion += Vector3(0.16 * sin(phase), 0.12 * cos(phase) + 0.28 * floating,
			0.09 * sin(phase * 0.73))
		p += motion * t * t
		p.y = maxf(p.y, -0.55)
		_path[ROOT_STEPS + i] = p
	_receiver.position = _path[RINGS - 1]
	_rebuild_tube()


func _rebuild_tube() -> void:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	vertices.resize(RINGS * SIDES)
	normals.resize(RINGS * SIDES)
	var across := Vector3.RIGHT
	for i in RINGS:
		var tangent := (_path[mini(i + 1, RINGS - 1)] - _path[maxi(0, i - 1)]).normalized()
		var other := tangent.cross(across).normalized()
		across = other.cross(tangent)
		var radius := _radii[i]
		for j in SIDES:
			var n := across * _circle[j].x + other * _circle[j].y
			normals[i * SIDES + j] = n
			vertices[i * SIDES + j] = _path[i] + radius * n
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = _indices
	_mesh.clear_surfaces()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
