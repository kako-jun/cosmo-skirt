extends Node3D
## Cosmo Skirt — one colonisable asteroid.
##
## - Mario Galaxy-style gravity: this rock's centre is "down" for anyone
##   within `gravity_outer` metres of the centre.
## - The body is a CSG sphere (radius 6) with a small room and one window
##   tunnel carved out by CSG subtraction; the CSG combiner generates the
##   collision for the body and the room interior. This is unchanged.
## - Phase 1.5 visual pass: a noise-displaced ArrayMesh shell is layered
##   over the CSG body (base radius 6.02, outward-only hills + crater rims,
##   with a real hole at the window) so the rock is no longer a plain
##   sphere. All textures are procedural
##   (FastNoiseLite -> albedo + derived normal maps); no external assets.
## - Issue #1: the shell's collision is a smoothed version of the shell
##   (see _collision_radius), with its face winding reversed versus
##   the visual mesh — the straight trimesh's inward contact normals
##   had silently broken all surface walking since Phase 1.5.
## - Phase 1.6 quality pass ("light but rich"): polygon counts stay LOW
##   (shell grid reduced to 96x72; pebbles/debris are one tiny instanced
##   mesh). The richness comes from textures — the height fields now carry
##   a fine detail octave and stronger colour-patch variation — and from a
##   BotW-style toon shader (toon.gdshader: 3-step diffuse + rim) used for
##   the rock, pebbles, debris, moss, soil and potato leaves.
## - Ecosystem loop (minimal form): seed moss -> air rises; plant potato
##   (needs air >= AIR_FOR_POTATO) -> potato gas accumulates; burn gas to
##   nudge the whole rock (home and all) a short distance.

const AIR_FOR_POTATO := 30.0
const GAS_PER_NUDGE := 20.0
const MAX_STAT := 100.0

const BASE_R := 6.04  # Visual shell base radius (CSG body stays at 6.0).
const WINDOW_HOLE_ANG := 0.14  # Angular radius of the shell's window hole.

const SHELL_SEGS := 96
const SHELL_RINGS := 72
const LOD_OUT := [300.0, 100.0]
const LOD_IN := [340.0, 120.0]
const PEBBLE_HIDE := 140.0
const PEBBLE_FULL := 260.0
var _shell_visual: MeshInstance3D
var _shell_meshes: Array[ArrayMesh] = []
var _shell_lod := 0
var _pebbles: MultiMeshInstance3D
var _pebble_mat: ShaderMaterial
var _pebble_scale := 1.0

var surface_radius := 6.0
var gravity_outer := 13.0

var air := 0.0
var gas := 0.0
var moss_seeded := false
var potato_planted := false

var drift_velocity := Vector3.ZERO
var frame_delta := Vector3.ZERO
var _prev_pos := Vector3.ZERO

var _moss_patches: Array[Node3D] = []
var _potato_patch: Node3D = null

var _window_dir := Vector3(5.5, 0.7, 0.0).normalized()
var _debris_field: Node3D = null
var _debris_offsets := PackedVector3Array()

# Vegetation spots (shared by _build_greenery and pebble placement, so the
# scattered rocks never bury the plants).
const MOSS_DIRS := [
	Vector3(0.3, 0.9, 0.3), Vector3(-0.6, 0.5, 0.6),
	Vector3(0.8, -0.4, 0.4), Vector3(-0.2, -0.8, 0.6),
	Vector3(0.9, 0.25, -0.3), Vector3(-0.4, 0.3, -0.85),
]
const POTATO_DIR := Vector3(0.25, 1.0, 0.15)
var _hill_noise := FastNoiseLite.new()
var _detail_noise := FastNoiseLite.new()
var _craters: Array = []  # Each: {dir: Vector3, ang: float, h: float}


func _ready() -> void:
	process_physics_priority = -10
	_prev_pos = global_position
	_hill_noise.seed = 101
	_hill_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_hill_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_hill_noise.fractal_octaves = 3
	_hill_noise.frequency = 1.0  # Sample scale is applied via the dir multiplier.
	_detail_noise.seed = 202
	_detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_detail_noise.frequency = 1.0
	_make_craters()
	_build_rock()
	_build_greenery()


func _make_craters() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	for i in 7:
		var d := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		if d.length() < 0.2:
			d = Vector3(0.2, 0.8, 0.5)
		d = d.normalized()
		if d.angle_to(_window_dir) < 0.6:
			continue
		_craters.append({
			"dir": d,
			"ang": rng.randf_range(0.26, 0.42),
			"h": rng.randf_range(0.10, 0.17),
		})


## Outward-only displacement of the visual shell along `dir`
## (0 at the window so the shell meets the CSG body cleanly there).
func _displacement(dir: Vector3) -> float:
	var n1 := _hill_noise.get_noise_3dv(dir * 1.35)
	var hills := pow(clampf(n1 * 0.5 + 0.5, 0.0, 1.0), 1.35) * 0.7
	var n2 := _detail_noise.get_noise_3dv(dir * 5.2)
	var detail := clampf(n2, -0.5, 1.0) * 0.06
	var rim := 0.0
	for c in _craters:
		var ang := dir.angle_to(c["dir"])
		if ang < float(c["ang"]):
			var t: float = ang / float(c["ang"])
			rim += pow(sin(PI * pow(t, 0.8)), 2.0) * float(c["h"])
	var disp := hills + detail + rim
	disp *= smoothstep(0.13, 0.32, dir.angle_to(_window_dir))
	return disp


## Radius of the visible rock surface along `dir` (used for placing
## moss / potato patches so they sit on the displaced shell).
func surface_height(dir: Vector3) -> float:
	return BASE_R + _displacement(dir.normalized())


## Collision radius of the shell along `dir`: the visual displacement
## averaged over the neighbouring grid directions (about one shell
## cell). The visual shell's bumps and grooves are the same size as
## the player's capsule, so the walkable ground is a smoothed shell —
## the "transparent ground" the avatar actually stands on — while
## the visual shell keeps its full relief. The +0.03 inflation keeps
## the capsule riding on the bumps' shoulders instead of dipping
## between them.
func _collision_radius(dir: Vector3) -> float:
	var t := dir.cross(Vector3.UP)
	if t.length() < 0.01:
		t = dir.cross(Vector3.RIGHT)
	t = t.normalized()
	var b := dir.cross(t).normalized()
	var e := 0.065  # ~one shell grid cell, in radians.
	var sum := _displacement(dir)
	sum += _displacement((dir + t * e).normalized())
	sum += _displacement((dir - t * e).normalized())
	sum += _displacement((dir + b * e).normalized())
	sum += _displacement((dir - b * e).normalized())
	return BASE_R + sum / 5.0 + 0.03


func _shell_normal(dir: Vector3) -> Vector3:
	var t := dir.cross(Vector3.UP)
	if t.length() < 0.01:
		t = dir.cross(Vector3.RIGHT)
	t = t.normalized()
	var b := dir.cross(t).normalized()
	var e := 0.02
	var r0 := BASE_R + _displacement(dir)
	var rt := BASE_R + _displacement((dir + t * e).normalized())
	var rb := BASE_R + _displacement((dir + b * e).normalized())
	var n := dir - t * ((rt - r0) / (e * r0)) - b * ((rb - r0) / (e * r0))
	return n.normalized()


# ---------------------------------------------------------------------------
# Procedural textures (albedo + normal derived from one noise height field)
# ---------------------------------------------------------------------------

func _make_textures(size: int, hseed: int, freq: float, octaves: int,
		c_dark: Color, c_mid: Color, c_light: Color, nstrength: float) -> Dictionary:
	var hn := FastNoiseLite.new()
	hn.seed = hseed
	hn.frequency = freq
	hn.fractal_type = FastNoiseLite.FRACTAL_FBM
	hn.fractal_octaves = octaves
	var bn := FastNoiseLite.new()
	bn.seed = hseed + 1000
	bn.frequency = freq * 0.25
	# Phase 1.6: a fine detail octave in the height field (drives close-up
	# normal detail) and a medium patch field (drives colour variation).
	# Detail is earned in the texture, not in polygons.
	var fn := FastNoiseLite.new()
	fn.seed = hseed + 2000
	fn.frequency = freq * 7.0
	fn.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn.fractal_octaves = 2
	var pn := FastNoiseLite.new()
	pn.seed = hseed + 3000
	pn.frequency = freq * 0.45

	var heights := PackedFloat32Array()
	heights.resize(size * size)
	for y in size:
		for x in size:
			var base := hn.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var fine := fn.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			heights[y * size + x] = clampf(base * 0.78 + fine * 0.30 - 0.04, 0.0, 1.0)

	var albedo := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var h := heights[y * size + x]
			var col: Color
			if h < 0.5:
				col = c_dark.lerp(c_mid, h * 2.0)
			else:
				col = c_mid.lerp(c_light, (h - 0.5) * 2.0)
			var bl := bn.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var tinted := Color(col.r * 1.06, col.g * 0.99, col.b * 0.90, 1.0)
			col = col.lerp(tinted, bl * 0.4)
			# Colour patches: broad areas lean warm-brown or cool-grey.
			var pv := pn.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var patch := Color(1.10, 1.00, 0.84).lerp(Color(0.88, 0.96, 1.10), pv)
			col = Color(col.r * patch.r, col.g * patch.g, col.b * patch.b, 1.0)
			# Speckle: sparse dark grains and pale flecks for close range.
			var sp := fn.get_noise_2d(float(x) + 500.0, float(y) - 500.0)
			if sp > 0.62:
				col = col.darkened((sp - 0.62) * 0.9)
			elif sp < -0.66:
				col = col.lightened((-sp - 0.66) * 0.8)
			albedo.set_pixel(x, y, col)

	var normal_img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var xl := heights[y * size + ((x - 1 + size) % size)]
			var xr := heights[y * size + ((x + 1) % size)]
			var yu := heights[((y - 1 + size) % size) * size + x]
			var yd := heights[((y + 1) % size) * size + x]
			var n := Vector3(-(xr - xl) * nstrength, -(yd - yu) * nstrength, 1.0).normalized()
			normal_img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5, 1.0))

	# DS-FF3 rule (not PS1-FF7): textures are always filtered — generate
	# mipmaps so minification stays smooth instead of shimmering.
	albedo.generate_mipmaps()
	normal_img.generate_mipmaps()
	return {
		"albedo": ImageTexture.create_from_image(albedo),
		"normal": ImageTexture.create_from_image(normal_img),
	}


func _textured_material(tex: Dictionary, rough: float = 1.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex["albedo"]
	mat.normal_enabled = true
	mat.normal_texture = tex["normal"]
	mat.roughness = rough
	mat.uv1_triplanar = true
	mat.uv1_triplanar_sharpness = 0.6
	return mat


const ToonShader := preload("res://toon.gdshader")
const ToonUVShader := preload("res://toon_uv.gdshader")


## BotW-style toon material backed by a procedural texture pair.
func _toon_material(tex: Dictionary, triplanar: bool, scale: float,
		rim: Color, rim_s: float, tint := Color.WHITE) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = ToonShader if triplanar else ToonUVShader
	m.set_shader_parameter("albedo_tex", tex["albedo"])
	m.set_shader_parameter("normal_tex", tex["normal"])
	m.set_shader_parameter("use_texture", true)
	m.set_shader_parameter("use_triplanar", triplanar)
	m.set_shader_parameter("tex_scale", scale)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("rim_color", Vector3(rim.r, rim.g, rim.b))
	m.set_shader_parameter("rim_strength", rim_s)
	return m


func _make_leaf_texture() -> ImageTexture:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in 64:
		var cx := rng.randf_range(14.0, float(size) - 14.0)
		var cy := rng.randf_range(14.0, float(size) - 14.0)
		var len := rng.randf_range(17.0, 32.0)
		var wid := rng.randf_range(6.0, 11.0)
		var ang := rng.randf_range(0.0, TAU)
		var ca := cos(ang)
		var sa := sin(ang)
		var base := Color(0.18, 0.42, 0.11).lerp(Color(0.44, 0.70, 0.25), rng.randf())
		var vein := base.lightened(0.45)
		var x0 := int(maxf(0.0, cx - len))
		var x1 := int(minf(float(size - 1), cx + len))
		var y0 := int(maxf(0.0, cy - len))
		var y1 := int(minf(float(size - 1), cy + len))
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var dx := float(x) - cx
				var dy := float(y) - cy
				var lx := dx * ca + dy * sa
				var ly := -dx * sa + dy * ca
				var e := (lx * lx) / (len * len) + (ly * ly) / (wid * wid)
				if e <= 1.0:
					var col := vein if absf(ly) < 1.2 else base
					img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------------------
# Rock body (CSG, unchanged) + displaced visual shell + window glow
# ---------------------------------------------------------------------------

func _build_rock() -> void:
	var rock_tex := _make_textures(512, 303, 0.016, 4,
		Color(0.13, 0.115, 0.10), Color(0.33, 0.29, 0.25), Color(0.50, 0.45, 0.39), 2.4)
	var interior_tex := _make_textures(256, 505, 0.03, 2,
		Color(0.09, 0.075, 0.06), Color(0.20, 0.165, 0.13), Color(0.33, 0.28, 0.22), 1.6)

	var combiner := CSGCombiner3D.new()
	combiner.use_collision = true
	add_child(combiner)

	# The CSG body is now almost entirely covered by the visual shell; its
	# own surface is what you see inside the carved room, so it gets the
	# distinct carved-interior texture. NOTE: the room's walls are faces
	# generated by the subtraction boxes, so they need the material too —
	# without it they render with the pale default CSG material.
	var interior_mat := _toon_material(interior_tex, false, 0.5, Color(1.0, 0.75, 0.45), 0.18)
	var rock := CSGSphere3D.new()
	rock.radius = surface_radius
	rock.radial_segments = 48
	rock.rings = 24
	rock.material = interior_mat
	combiner.add_child(rock)

	# Carved room inside the +X side of the rock.
	var room := CSGBox3D.new()
	room.operation = CSGShape3D.OPERATION_SUBTRACTION
	room.size = Vector3(3.2, 2.6, 3.6)
	room.position = Vector3(3.6, 0.0, 0.0)
	room.material = interior_mat
	combiner.add_child(room)

	# One window tunnel from the room out through the surface.
	var window := CSGBox3D.new()
	window.operation = CSGShape3D.OPERATION_SUBTRACTION
	window.size = Vector3(2.4, 0.9, 0.9)
	window.position = Vector3(5.5, 0.7, 0.0)
	window.material = interior_mat
	combiner.add_child(window)

	# Warm interior light so the room reads as a lived-in hollow.
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(3.6, 0.0, 0.0)
	lamp.light_color = Color(1.0, 0.72, 0.42)
	lamp.light_energy = 1.8
	lamp.omni_range = 4.5
	add_child(lamp)

	var rock_mat := _toon_material(rock_tex, true, 0.35, Color(0.55, 0.70, 1.0), 0.30)
	_build_shell(rock_mat)
	_build_pebbles(rock_mat)
	_build_debris(rock_mat)
	_build_window_glow()


func _build_shell(mat: Material) -> void:
	# Low-poly on purpose (Phase 1.6 policy): detail lives in the texture.
	var segs := SHELL_SEGS
	var rings := SHELL_RINGS
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for r in rings + 1:
		var phi := PI * float(r) / float(rings)
		for s in segs + 1:
			var theta := TAU * float(s) / float(segs)
			var dir := Vector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
			verts.append(dir * (BASE_R + _displacement(dir)))
			normals.append(_shell_normal(dir))
			uvs.append(Vector2(float(s) / float(segs), float(r) / float(rings)))
	var stride := segs + 1
	for r in rings:
		for s in segs:
			var a := r * stride + s
			var b := a + 1
			var c := a + stride
			var d := c + 1
			var cen1 := (verts[a] + verts[b] + verts[c]).normalized()
			if cen1.angle_to(_window_dir) > WINDOW_HOLE_ANG:
				indices.append_array([a, b, c])
			var cen2 := (verts[b] + verts[d] + verts[c]).normalized()
			if cen2.angle_to(_window_dir) > WINDOW_HOLE_ANG:
				indices.append_array([b, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_shell_meshes.append(mesh)
	for step in [2, 4]:
		_shell_meshes.append(_coarse_shell(verts, normals, uvs, step))
	_shell_visual = MeshInstance3D.new()
	_shell_visual.name = "ShellVisual"
	_shell_visual.mesh = mesh
	_shell_visual.material_override = mat
	add_child(_shell_visual)
	# The walkable ground is a SMOOTHED shell (see _collision_radius):
	# same grid, same window hole, gentler relief, so the capsule
	# traverses the terrain instead of wedging into its grooves.
	var cverts := PackedVector3Array()
	cverts.resize(verts.size())
	for vi in verts.size():
		cverts[vi] = verts[vi].normalized() * _collision_radius(verts[vi].normalized())
	var faces := PackedVector3Array()
	for ii in range(0, indices.size(), 3):
		var fa := cverts[indices[ii]]
		var fb := cverts[indices[ii + 1]]
		var fc := cverts[indices[ii + 2]]
		# Skip degenerate triangles (the pole rows collapse to a point).
		if (fb - fa).cross(fc - fa).length() < 0.000001:
			continue
		# Winding is REVERSED versus the visual mesh: the visual
		# indices wind inward as far as the physics server is
		# concerned, so a trimesh built straight from them (the old
		# create_trimesh_collision) had inward contact normals — the
		# solver pushed the capsule INTO the rock, where it sank and
		# froze; surface walking never actually worked (Issue #1).
		# Emitted reversed, the normals point outward and the capsule
		# rests and walks on the shell properly.
		faces.append(fa)
		faces.append(fc)
		faces.append(fb)
	var concave := ConcavePolygonShape3D.new()
	concave.set_faces(faces)
	var cshape := CollisionShape3D.new()
	cshape.shape = concave
	var sbody := StaticBody3D.new()
	sbody.name = "ShellCollision"
	sbody.add_child(cshape)
	add_child(sbody)


# The +X window straddles the longitude seam. Keep this small patch at
# full resolution at every level, including the original cutout test.
func _window_patch(r: int, s: int) -> bool:
	var col := posmod(s, SHELL_SEGS)
	return r >= 28 and r < 40 and (col < 4 or col >= SHELL_SEGS - 4)


func _coarse_shell(verts: PackedVector3Array, normals: PackedVector3Array,
		uvs: PackedVector2Array, step: int) -> ArrayMesh:
	var stride := SHELL_SEGS + 1
	var indices := PackedInt32Array()
	for r in range(0, SHELL_RINGS, step):
		for s in range(0, SHELL_SEGS, step):
			if _window_patch(r, s):
				for y in range(r, r + step):
					for x in range(s, s + step):
						var i := y * stride + x
						var j := i + stride
						if (verts[i] + verts[i+1] + verts[j]).angle_to(_window_dir) > WINDOW_HOLE_ANG:
							indices.append_array([i, i+1, j])
						if (verts[i+1] + verts[j+1] + verts[j]).angle_to(_window_dir) > WINDOW_HOLE_ANG:
							indices.append_array([i+1, j+1, j])
				continue
			var a := r * stride + s
			var b := a + step
			var c := a + step * stride
			var d := c + step
			# Fan only cells touching a finer edge, sharing all its
			# vertices so the displaced terrain never cracks at a T-junction.
			var top := _window_patch(r-step, s)
			var right := _window_patch(r, s+step)
			var bottom := _window_patch(r+step, s)
			var left := _window_patch(r, s-step)
			if not (top or right or bottom or left):
				indices.append_array([a, b, c, b, d, c])
				continue
			var mid := a + (step >> 1) * (stride + 1)
			for edge in [[a, b, top], [b, d, right], [d, c, bottom], [c, a, left]]:
				var n := step if edge[2] else 1
				var start: int = edge[0]
				var delta_i := int((edge[1] - start) / n)
				for k in n:
					indices.append_array([start, start + delta_i, mid])
					start += delta_i

	# Compact the sampled grid. A coarse chord dips below its endpoints;
	# its projection on the cell-centre direction is bounded from below
	# by cos(half latitude) * cos(half longitude) times the vertex radius.
	var min_r := (surface_radius + 0.005) / (cos(PI * step / SHELL_SEGS) * cos(PI * step / (2.0 * SHELL_RINGS)))
	var remap := PackedInt32Array()
	remap.resize(verts.size())
	remap.fill(-1)
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	for i in indices.size():
		var src := indices[i]
		if remap[src] < 0:
			remap[src] = pos.size()
			var p := verts[src]
			pos.append(p.normalized() * min_r if p.length() < min_r else p)
			nrm.append(normals[src])
			uv.append(uvs[src])
		indices[i] = remap[src]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _update_detail() -> void:
	var vp := get_viewport()
	var cam := vp.get_camera_3d()
	if cam == null:
		return
	var dist := cam.global_position.distance_to(global_position)
	# Force full detail in gravity, including the room and window tunnel.
	var diameter := INF
	if dist > gravity_outer:
		diameter = vp.get_visible_rect().size.y * cam.get_camera_projection().y.y * BASE_R
		if cam.projection != Camera3D.PROJECTION_ORTHOGONAL:
			diameter /= sqrt(dist * dist - BASE_R * BASE_R)
		# On short screens the projected rock can already be small at
		# gravity exit. Ease away from full detail instead of popping.
		var gravity_floor := (float(LOD_IN[0]) + 1.0) * gravity_outer / dist
		diameter = maxf(diameter, gravity_floor)
	var level := _shell_lod
	while level < LOD_OUT.size() and diameter < LOD_OUT[level]:
		level += 1
	while level > 0 and diameter > LOD_IN[level - 1]:
		level -= 1
	if level != _shell_lod:
		_shell_lod = level
		_shell_visual.mesh = _shell_meshes[level]
	var amount := smoothstep(PEBBLE_HIDE, PEBBLE_FULL, diameter)
	if amount != _pebble_scale:
		_pebble_scale = amount
		_pebbles.visible = amount > 0.0
		_pebble_mat.set_shader_parameter("local_scale", amount)


func _build_window_glow() -> void:
	# Single-sided emissive pane just inside the window tunnel: from
	# outside it reads as warm light filling the window; from inside the
	# room its back face is culled, so you can still see the stars.
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.72, 0.38)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.62, 0.25)
	mat.emission_energy_multiplier = 3.0
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.92, 0.92)
	qm.material = mat
	quad.mesh = qm
	quad.transform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(5.85, 0.7, 0.0))
	add_child(quad)


# ---------------------------------------------------------------------------
# Pebbles on the surface + a few floating debris rocks (Phase 1.6).
# One tiny low-poly mesh (10x7 grid, ~140 tris), drawn with MultiMesh
# instancing — richness without polygon weight.
# ---------------------------------------------------------------------------

func _pebble_radius(noise: FastNoiseLite, dir: Vector3) -> float:
	return 1.0 + noise.get_noise_3dv(dir * 1.8) * 0.38


func _make_pebble_mesh(seed_val: int) -> ArrayMesh:
	# Indexed grid with analytic smooth normals — rounded DS-FF3-style
	# low-poly, never faceted PS1-style flat shading.
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.frequency = 1.0
	var segs := 10
	var rings := 7
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for r in rings + 1:
		var phi := PI * float(r) / float(rings)
		for s in segs + 1:
			var theta := TAU * float(s) / float(segs)
			var dir := Vector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
			var rad := _pebble_radius(noise, dir)
			verts.append(dir * rad)
			var t := dir.cross(Vector3.UP)
			if t.length() < 0.01:
				t = dir.cross(Vector3.RIGHT)
			t = t.normalized()
			var b := dir.cross(t).normalized()
			var e := 0.03
			var rt := _pebble_radius(noise, (dir + t * e).normalized())
			var rb := _pebble_radius(noise, (dir + b * e).normalized())
			var n := dir - t * ((rt - rad) / (e * rad)) - b * ((rb - rad) / (e * rad))
			normals.append(n.normalized())
			uvs.append(Vector2(float(s) / float(segs), float(r) / float(rings)))
	var stride := segs + 1
	for r in rings:
		for s in segs:
			var a := r * stride + s
			var b := a + 1
			var c := a + stride
			var d := c + 1
			indices.append_array([a, b, c, b, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_pebbles(rock_mat: Material) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _make_pebble_mesh(9001)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var count := 44
	mm.instance_count = count
	var placed := 0
	var guard := 0
	while placed < count and guard < 500:
		guard += 1
		var dir := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		if dir.length() < 0.2:
			continue
		dir = dir.normalized()
		if dir.angle_to(_window_dir) < 0.38:
			continue
		var clear := true
		for md in MOSS_DIRS:
			if dir.angle_to((md as Vector3).normalized()) < 0.30:
				clear = false
		if dir.angle_to(POTATO_DIR.normalized()) < 0.32:
			clear = false
		if not clear:
			continue
		var sc := rng.randf_range(0.07, 0.24)
		var n := _shell_normal(dir)
		var b := Basis(_shell_normal(dir), rng.randf() * TAU) * _basis_from_up(n)
		var basis := Basis(b.x * sc, b.y * sc, b.z * sc)
		mm.set_instance_transform(placed, Transform3D(basis, dir * (surface_height(dir) + sc * 0.15)))
		placed += 1
	mm.instance_count = placed
	_pebbles = MultiMeshInstance3D.new()
	_pebbles.name = "SurfacePebbles"
	_pebbles.multimesh = mm
	_pebble_mat = rock_mat.duplicate() as ShaderMaterial
	_pebbles.material_override = _pebble_mat
	add_child(_pebbles)


func _build_debris(rock_mat: Material) -> void:
	_debris_field = Node3D.new()
	_debris_field.name = "DebrisField"
	add_child(_debris_field)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _make_pebble_mesh(555)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var count := 9
	mm.instance_count = count
	_debris_offsets.resize(count)
	for i in count:
		var dir := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		if dir.length() < 0.2:
			dir = Vector3(0.3, 0.5, 0.8)
		dir = dir.normalized()
		var sc := rng.randf_range(0.35, 1.05)
		var basis := Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)).scaled(Vector3.ONE * sc)
		_debris_offsets[i] = dir * rng.randf_range(11.5, 21.0)
		mm.set_instance_transform(i, Transform3D(basis, _debris_offsets[i]))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = rock_mat
	_debris_field.add_child(mmi)


func _process(delta: float) -> void:
	_update_detail()
	# The debris field slowly orbits the rock — cheap spatial depth.
	if _debris_field != null:
		_debris_field.rotate_y(0.008 * delta)


# ---------------------------------------------------------------------------
# Greenery (moss patches + potato patch), placed on the displaced shell
# ---------------------------------------------------------------------------

func _basis_from_up(n: Vector3) -> Basis:
	var up := n.normalized()
	var t := up.cross(Vector3.RIGHT)
	if t.length() < 0.01:
		t = up.cross(Vector3.FORWARD)
	t = t.normalized()
	return Basis(t, up, t.cross(up)).orthonormalized()


func _build_greenery() -> void:
	# Brighter, more saturated moss so it reads at TPS distance.
	var moss_tex := _make_textures(256, 606, 0.05, 4,
		Color(0.06, 0.17, 0.04), Color(0.15, 0.40, 0.10), Color(0.44, 0.70, 0.24), 1.2)
	var moss_mat := _toon_material(moss_tex, false, 2.0, Color(0.65, 0.95, 0.45), 0.22)
	for dir in MOSS_DIRS:
		var patch := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.2
		sm.height = 2.4
		sm.radial_segments = 16
		sm.rings = 8
		patch.mesh = sm
		patch.material_override = moss_mat
		var n: Vector3 = (dir as Vector3).normalized()
		var b := _basis_from_up(n)
		patch.transform = Transform3D(
			Basis(b.x, b.y * 0.30, b.z), n * (surface_height(n) - 0.10))
		patch.visible = false
		patch.set_meta("full_basis", patch.transform.basis)
		add_child(patch)
		_moss_patches.append(patch)

	# Potato patch: a tilled soil mound plus crossed leaf planes.
	var soil_tex := _make_textures(128, 707, 0.06, 3,
		Color(0.16, 0.11, 0.07), Color(0.32, 0.23, 0.14), Color(0.45, 0.34, 0.20), 1.0)
	var mound := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.7, 0.3, 1.7)
	mound.mesh = bm
	mound.material_override = _toon_material(soil_tex, false, 1.5, Color(0.9, 0.7, 0.4), 0.15)
	var pn := POTATO_DIR.normalized()
	mound.transform = Transform3D(_basis_from_up(pn), pn * (surface_height(pn) - 0.03))
	mound.visible = false
	mound.set_meta("full_basis", mound.transform.basis)
	add_child(mound)
	_potato_patch = mound

	# Fuller leaves: five crossed planes with the toon shader
	# (alpha-scissored leaf texture), a touch larger than Phase 1.5.
	var flat_n := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	flat_n.fill(Color(0.5, 0.5, 1.0))  # Flat tangent-space normal.
	var leaf_tex_dict := {"albedo": _make_leaf_texture(), "normal": ImageTexture.create_from_image(flat_n)}
	var leaf_mat := _toon_material(leaf_tex_dict, false, 1.0, Color(0.6, 0.95, 0.4), 0.25)
	leaf_mat.set_shader_parameter("alpha_scissor_val", 0.45)
	for i in 5:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(1.25, 0.9)
		q.mesh = qm
		q.material_override = leaf_mat
		q.position = Vector3(0, 0.55, 0)
		q.rotation.y = float(i) * PI / 5.0
		mound.add_child(q)


## Issue #50: seeded moss / planted potatoes grow in over GROW_SECONDS
## (eased scale from the surface) instead of popping into existence.
const GROW_SECONDS := 5.0
var _moss_grow := -1.0    # Seconds since seeding; -1 = not started.
var _potato_grow := -1.0


func _grow_in(node: Node3D, t: float) -> void:
	var k := smoothstep(0.0, 1.0, clampf(t / GROW_SECONDS, 0.0, 1.0))
	node.visible = k > 0.001
	var full: Basis = node.get_meta("full_basis")
	node.transform.basis = full.scaled(Vector3.ONE * maxf(k, 0.001))


func _physics_process(delta: float) -> void:
	if _moss_grow >= 0.0 and _moss_grow < GROW_SECONDS + 0.1:
		_moss_grow += delta
		for patch in _moss_patches:
			_grow_in(patch, _moss_grow)
	if _potato_grow >= 0.0 and _potato_grow < GROW_SECONDS + 0.1:
		_potato_grow += delta
		_grow_in(_potato_patch, _potato_grow)
	# Ecosystem: moss makes air; potatoes make gas once there is air.
	if moss_seeded and air < MAX_STAT:
		air = minf(MAX_STAT, air + 2.0 * delta)
	if potato_planted and air >= AIR_FOR_POTATO and gas < MAX_STAT:
		gas = minf(MAX_STAT, gas + 1.5 * delta)

	# Whole-rock drift from burned gas; eases off slowly.
	if drift_velocity.length() > 0.001:
		global_position += drift_velocity * delta
		drift_velocity = drift_velocity.move_toward(Vector3.ZERO, 0.05 * delta)
	frame_delta = global_position - _prev_pos
	_prev_pos = global_position


## Returns a Japanese status message describing the outcome.
func seed_moss() -> String:
	if moss_seeded:
		return "コケはもう送り込み済みだ。空気が増えるのを待とう。"
	moss_seeded = true
	_moss_grow = 0.0  # _physics_process grows the patches in.
	return "コケを送り込んだ。岩が空気を作り始める…"


## Returns a Japanese status message describing the outcome.
func plant_potato() -> String:
	if potato_planted:
		return "芋はもう植えてある。ガスが溜まるのを待とう。"
	if air < AIR_FOR_POTATO:
		return "空気が足りない（%.0f / %.0f）。先にコケで空気を増やそう。" % [air, AIR_FOR_POTATO]
	potato_planted = true
	_potato_grow = 0.0
	return "芋を植えた。芋畑がガスを作り始める…"


## Returns a Japanese status message describing the outcome.
func burn_gas() -> String:
	if gas < GAS_PER_NUDGE:
		return "芋ガスが足りない（%.0f / %.0f）。" % [gas, GAS_PER_NUDGE]
	gas -= GAS_PER_NUDGE
	# Nudge "along the hem" (+Z) with a slight outward drift.
	drift_velocity += Vector3(0.35, 0.15, 1.0).normalized() * 1.1
	return "芋ガスを燃やした！ 星ごとゆっくり動き出す…"
