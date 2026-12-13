extends CharacterBody3D
## Cosmo Skirt — the player (default guest astronaut).
##
## Two movement modes, switched automatically:
## - Free drift (zero-G): WASD + Space/C relative to the view, damped.
## - Asteroid gravity: within the asteroid's gravity range, "down" is the
##   rock's centre (Mario Galaxy style) — walk around the whole sphere,
##   Space jumps. Leaving the range returns to free drift.
##
## View: TPS by default, V toggles FPS. The view basis is re-aligned to the
## current gravity-up every frame so the camera never rolls when the player
## changes rocks or walks around the sphere.

const SPEED_DRIFT := 6.0
const SPEED_WALK := 4.0
const GRAVITY_ACCEL := 14.0
const JUMP_SPEED := 6.0

var asteroid: Node3D = null  # Set by main.gd; needs global_position + gravity_outer.

var gravity_up := Vector3.UP
var in_gravity := false

var _view_basis := Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0))  # Look -X, up +Y.
var _fps := false
var _cam: Camera3D
var _body: Node3D
var _lamp: OmniLight3D

# Avatar rig (Phase 1.7): _rig carries the idle bob/squash; the arm and
# leg pivots carry the walk swing. All animation is procedural and
# frame-rate independent (exponential smoothing + delta-driven phases).
var _rig: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
# Face inside the transparent visor: three swappable variants (boy /
# girl / monster), each an image-generated illustration (faces/face_*.png,
# magenta-keyed to transparency) on a curved patch, plus per-variant
# skin/hair tints and toggleable side locks (girl) / horns (monster).
# Blinking is a lid overlay: a second patch, just above the face, that
# carries a skin wash + closed-eye arcs over the eye band and is only
# visible for the 0.16 s of a blink.
var _face_mat: StandardMaterial3D
var _lid_mat: StandardMaterial3D
var _lid: MeshInstance3D
var _skin_mat: ShaderMaterial
var _hair_mat: ShaderMaterial
var _locks: Node3D
var _horns: Node3D
var _face_variants: Array = []
var _face_idx := 0
var _eyes_closed := false
# Boot-sole thrusters (Phase 1.9 world rule: propulsion lives in the
# soles, there is no backpack). One shared emissive material for both
# glow discs; _animate drives its energy.
var _thruster_mat: StandardMaterial3D
# Back emblem (Phase 1.9): a square crest panel on the back — the part
# of the avatar other players see most in TPS. Replaceable texture.
var _emblem_mat: StandardMaterial3D
# Hagoromo + furisode (Phase 2.1): the tennyo robe. Two ribbon strips
# stream from the shoulders, rebuilt every frame from a parametric
# curve (smoothed trail direction + sine flutter — a light
# approximation, no cloth physics). The furisode sleeve bags hang on
# pendulum pivots driven by damped springs (see _update_sleeves).
const HAG_SEGMENTS := 18
const HAG_LENGTH := 1.15
var _hag_meshes: Array = []  # One ArrayMesh per ribbon (0 = left, 1 = right).
var _hag_dir: Array = [
	Vector3(-0.38, -0.55, 0.74).normalized(),
	Vector3(0.38, -0.55, 0.74).normalized(),
]
var _sleeve_l: Node3D
var _sleeve_r: Node3D
var _slv_ang: Array = [Vector2.ZERO, Vector2.ZERO]  # (x-swing, z-swing) per side.
var _slv_vel: Array = [Vector2.ZERO, Vector2.ZERO]
var _slv_prev_arm: Array = [0.0, 0.0]
var _slv_prev_armvel: Array = [0.0, 0.0]
var _slv_prev_lvel := Vector3.ZERO
var _anim_t := 0.0
var _stride_phase := 0.0
var _swing := 0.0      # Smoothed walk-swing amount, 0..1.
var _float_amt := 0.0  # Smoothed zero-G float pose amount, 0..1.
var _blink_timer := 2.8  # Seconds until the next blink starts.
var _blink_phase := -1.0  # >= 0 while a blink is playing (seconds in).

# Smoothness (Phase 1.6): physics uses the exact radial gravity_up, but
# the camera/body "up" is a rate-limited follower so entering a gravity
# field or rounding the rock never snaps the view. Gravity strength also
# ramps in near the field boundary instead of switching on/off.
var _smooth_up := Vector3.UP
var _grav_strength := 0.0
var _cam_pos := Vector3.ZERO
var _cam_ready := false


## Rotate `cur` toward `target` by at most `max_angle` radians.
func _rotate_toward(cur: Vector3, target: Vector3, max_angle: float) -> Vector3:
	var ang := cur.angle_to(target)
	if ang < 0.0001:
		return target
	var axis := cur.cross(target)
	if axis.length() < 0.0001:
		return target  # Opposite vectors: snap is unavoidable and rare.
	return (Basis(axis.normalized(), minf(ang, max_angle)) * cur).normalized()


func _ready() -> void:
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.2
	shape.shape = cap
	add_child(shape)

	_body = Node3D.new()
	add_child(_body)
	_build_body()

	# Soft follow light (Phase 1.7): a gentle helmet-lamp omni, so the
	# ground and walls around the avatar are always readable — in the
	# dark interior, on the night side of the rock. Deliberately weak
	# and short-ranged: it lifts the shade around the character without
	# flattening the toon bands. It is top-level and repositioned every
	# frame in _update_camera, NOT parented to _body — FPS mode hides
	# _body, and the lamp must keep working there (it is a headlamp).
	_lamp = OmniLight3D.new()
	_lamp.top_level = true
	_lamp.light_color = Color(1.0, 0.93, 0.82)
	_lamp.light_energy = 0.55
	_lamp.omni_range = 4.5
	_lamp.omni_attenuation = 1.6
	_lamp.shadow_enabled = false
	add_child(_lamp)

	_cam = Camera3D.new()
	_cam.top_level = true
	add_child(_cam)

	floor_snap_length = 0.4
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


const ToonShader := preload("res://toon.gdshader")
const VisorShader := preload("res://visor.gdshader")
const FACE_CENTER := Vector3(0, 0.475, -0.13)


## Flat-colour toon material for the avatar's simple geometry.
func _flat_toon(tint: Color, rim: Color, rim_s: float) -> ShaderMaterial:
	var white := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	white.fill(Color.WHITE)
	var flat_n := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	flat_n.fill(Color(0.5, 0.5, 1.0))
	var m := ShaderMaterial.new()
	m.shader = ToonShader
	m.set_shader_parameter("albedo_tex", ImageTexture.create_from_image(white))
	m.set_shader_parameter("normal_tex", ImageTexture.create_from_image(flat_n))
	m.set_shader_parameter("use_texture", false)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("rim_color", Vector3(rim.r, rim.g, rim.b))
	m.set_shader_parameter("rim_strength", rim_s)
	return m


## Small helper: one mesh instance with material/transform, added to a parent.
func _part(parent: Node, mesh: Mesh, mat: Material, pos: Vector3,
		scl := Vector3.ONE, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _sphere(r: float, w: int, h: int) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = w
	s.rings = h
	return s


func _capsule(r: float, hgt: float, w: int) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = hgt
	c.radial_segments = w
	c.rings = 2
	return c


func _cylinder(r: float, hgt: float, w: int) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = hgt
	c.radial_segments = w
	return c


func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _build_body() -> void:
	# Phase 1.9: the suit is a "kimono spacesuit" — the chibi mascot
	# proportions stay (big round helmet, small round body, stubby
	# limbs), but the outfit is fictional Japanese dress: a crossed
	# collar, an obi band with an obijime cord, kimono-ish sleeves,
	# and a hakama-like flare over the legs. Colours are muted
	# traditional Japanese tones (kusumi / wafuu) — pure white read as
	# fake. No backpack: propulsion lives in the boot soles (see
	# _make_leg), and the back carries a square emblem panel instead.
	# Everything stays low-poly with smooth normals in the shared toon
	# material (DS FF3 rule).
	var ai := _flat_toon(Color(0.34, 0.41, 0.58), Color(0.55, 0.70, 1.0), 0.25)  # ai indigo cloth
	var nezumi := _flat_toon(Color(0.48, 0.51, 0.45), Color(0.6, 0.7, 0.9), 0.22)  # rikyuu-nezumi grey-green
	var kinari := _flat_toon(Color(0.85, 0.80, 0.69), Color(0.9, 0.85, 0.7), 0.25)  # kinari cream
	var shu := _flat_toon(Color(0.66, 0.33, 0.24), Color(1.0, 0.6, 0.4), 0.25)  # shu muted vermillion
	var karashi := _flat_toon(Color(0.74, 0.57, 0.26), Color(1.0, 0.8, 0.45), 0.25)  # karashi mustard
	var boot_mat := _flat_toon(Color(0.37, 0.30, 0.24), Color(0.7, 0.6, 0.45), 0.22)  # cha brown

	_rig = Node3D.new()
	_body.add_child(_rig)

	# --- Small round torso in indigo cloth ---
	_part(_rig, _capsule(0.30, 0.74, 12), ai, Vector3(0, -0.04, 0))
	# Hakama-like flare over the hips/legs (grey-green, gently flared).
	var hakama := CylinderMesh.new()
	hakama.top_radius = 0.295
	hakama.bottom_radius = 0.345
	hakama.height = 0.30
	hakama.radial_segments = 16
	_part(_rig, hakama, nezumi, Vector3(0, -0.27, 0))

	# --- Crossed collar: two cream under-collar bands forming a V on
	# the chest, with indigo outer bands just outside them. Thin boxes
	# hugging the capsule's front slope.
	for s in [-1.0, 1.0]:
		_part(_rig, _box(Vector3(0.080, 0.42, 0.028)), kinari,
			Vector3(0.082 * s, 0.17, -0.285), Vector3.ONE, Vector3(-0.18, 0, 0.60 * s))
		_part(_rig, _box(Vector3(0.052, 0.42, 0.030)), ai,
			Vector3(0.140 * s, 0.17, -0.282), Vector3.ONE, Vector3(-0.18, 0, 0.60 * s))

	# --- Obi: a wide vermillion band around the waist, a mustard
	# obijime cord across its middle, and a small flat knot at the back
	# (below the emblem panel).
	_part(_rig, _cylinder(0.318, 0.17, 20), shu, Vector3(0, -0.135, 0))
	_part(_rig, _cylinder(0.326, 0.038, 20), karashi, Vector3(0, -0.135, 0))
	_part(_rig, _box(Vector3(0.17, 0.12, 0.055)), shu, Vector3(0, -0.135, 0.305),
		Vector3.ONE, Vector3(0.15, 0, 0))

	# --- Big round helmet in kinari cream (not pure white) ---
	_part(_rig, _sphere(0.30, 18, 9), kinari, Vector3(0, 0.47, 0))
	# Helmet base band in mustard.
	_part(_rig, _cylinder(0.305, 0.07, 20), karashi, Vector3(0, 0.335, 0))

	# --- The face inside the helmet (see _build_face): a skin head with
	# an illustrated chibi face, hair and variant extras, sitting in a
	# dark socket so the helmet reads as an open bubble helmet.
	_build_face()

	# --- Transparent bubble visor (visor.gdshader): a thin reflective
	# layer OVER the face — faint gradient tint, diagonal highlight
	# streaks, reflected-starfield hint, fresnel gloss. The face stays
	# clearly visible through it; it is never a black oval.
	var visor_mat := ShaderMaterial.new()
	visor_mat.shader = VisorShader
	visor_mat.render_priority = 3
	var visor := _part(_rig, _sphere(0.27, 18, 9), visor_mat,
		Vector3(0, 0.49, -0.155), Vector3(1.08, 0.98, 0.85))
	visor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# --- Stubby arms: kimono sleeve, forearm, pointed cone hand ---
	_arm_l = _make_arm(-1.0, nezumi, ai, shu, kinari, false)
	_arm_r = _make_arm(1.0, nezumi, ai, shu, kinari, true)

	# --- Short legs with chunky boots + sole thrusters ---
	_leg_l = _make_leg(-1.0, nezumi, boot_mat, shu)
	_leg_r = _make_leg(1.0, nezumi, boot_mat, shu)

	# --- Back emblem panel: the square crest other players read in
	# TPS. Sits on the upper back, above the obi knot.
	_build_emblem()

	# --- Hagoromo ribbons from the shoulders (Phase 2.1) ---
	_build_hagoromo()


## The back emblem: a square panel carrying a crest texture. The
## default crest is drawn procedurally (muted wafuu colours: a pleated
## hem + star roundel). It is replaceable two ways: drop a PNG at
## res://emblem.png (used automatically when present), or call
## set_emblem_texture() at runtime.
func _build_emblem() -> void:
	_emblem_mat = StandardMaterial3D.new()
	_emblem_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var tex: Texture2D = null
	if FileAccess.file_exists("res://emblem.png"):
		tex = load("res://emblem.png") as Texture2D
	if tex == null:
		tex = ImageTexture.create_from_image(_draw_emblem())
	_emblem_mat.albedo_texture = tex
	# A thin cream frame plate behind the crest. The assembly sits
	# high on the back and pushed out, so the whole square clears the
	# torso's curve and the obi below it (a centred, more tilted
	# first version buried its lower third in the torso). The crest
	# itself is a QuadMesh — guaranteed full 0..1 UVs on its face.
	var frame := _flat_toon(Color(0.85, 0.80, 0.69), Color(0.9, 0.85, 0.7), 0.2)
	_part(_rig, _box(Vector3(0.29, 0.29, 0.018)), frame, Vector3(0, 0.14, 0.310),
		Vector3.ONE, Vector3(0.06, 0, 0))
	var quad := QuadMesh.new()
	quad.size = Vector2(0.26, 0.26)
	_part(_rig, quad, _emblem_mat, Vector3(0, 0.14, 0.3215),
		Vector3.ONE, Vector3(0.06, 0, 0))


## Swap the back emblem's artwork (any square texture).
func set_emblem_texture(tex: Texture2D) -> void:
	if _emblem_mat != null and tex != null:
		_emblem_mat.albedo_texture = tex


func _em_px(img: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, c)


func _em_rect(img: Image, x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			_em_px(img, x, y, c)


func _em_disc(img: Image, cx: int, cy: int, r: int, c: Color) -> void:
	for y in range(cy - r, cy + r + 1):
		for x in range(cx - r, cx + r + 1):
			if Vector2(x - cx, y - cy).length() <= float(r):
				_em_px(img, x, y, c)


## Default crest, drawn on a 512px canvas (image space, y down):
## cream field, indigo double frame, an indigo roundel holding a cream
## four-point star over pleat stripes in muted vermillion / tea-green /
## mustard, and a mustard hem band under the roundel.
func _draw_emblem() -> Image:
	var img := Image.create(512, 512, false, Image.FORMAT_RGBA8)
	var cream := Color(0.88, 0.84, 0.74)
	var indigo := Color(0.20, 0.27, 0.46)
	var indigo_lt := Color(0.38, 0.46, 0.64)
	var verm := Color(0.65, 0.32, 0.24)
	var tea := Color(0.42, 0.50, 0.33)
	var mustard := Color(0.76, 0.58, 0.28)
	img.fill(cream)
	# Double indigo frame.
	_em_rect(img, 18, 18, 493, 27, indigo)
	_em_rect(img, 18, 484, 493, 493, indigo)
	_em_rect(img, 18, 18, 27, 493, indigo)
	_em_rect(img, 484, 18, 493, 493, indigo)
	_em_rect(img, 40, 40, 471, 45, indigo_lt)
	_em_rect(img, 40, 466, 471, 471, indigo_lt)
	_em_rect(img, 40, 40, 45, 471, indigo_lt)
	_em_rect(img, 466, 40, 471, 471, indigo_lt)
	# Roundel.
	_em_disc(img, 256, 218, 138, indigo)
	_em_disc(img, 256, 218, 122, Color(0.24, 0.32, 0.52))
	# Four-point star (two thin diamonds) in cream, upper roundel.
	for dy in range(-52, 53):
		var half := int(13.0 * (1.0 - absf(float(dy)) / 52.0))
		_em_rect(img, 256 - half, 158 + dy, 256 + half, 158 + dy, cream)
	for dx in range(-52, 53):
		var half := int(13.0 * (1.0 - absf(float(dx)) / 52.0))
		_em_rect(img, 256 + dx, 158 - half, 256 + dx, 158 + half, cream)
	# Pleat stripes across the lower roundel (the skirt's hem pleats).
	var pleats := [cream, verm, tea, mustard, cream, verm, tea, mustard, cream]
	for i in pleats.size():
		_em_rect(img, 176 + i * 18, 246, 191 + i * 18, 322, pleats[i])
	# Hem band under the roundel + two small vermillion dots.
	_em_rect(img, 166, 392, 346, 408, mustard)
	_em_disc(img, 216, 438, 9, verm)
	_em_disc(img, 296, 438, 9, verm)
	return img


## Build the face assembly inside the helmet: dark socket, skin head,
## hair cap, variant extras (girl's side locks, monster's horns), and
## the curved face patch carrying the illustrated face texture.
func _build_face() -> void:
	_skin_mat = _flat_toon(Color(1.0, 0.84, 0.68), Color(1.0, 0.75, 0.60), 0.2)
	_hair_mat = _flat_toon(Color(0.30, 0.19, 0.11), Color(0.7, 0.5, 0.35), 0.2)

	# Dark socket behind the head: fills the gap between the head and
	# the helmet shell so the opening reads as shadowed depth.
	var socket_mat := _flat_toon(Color(0.05, 0.06, 0.10), Color(0.3, 0.4, 0.6), 0.15)
	_part(_rig, _sphere(0.228, 14, 7), socket_mat, Vector3(0, 0.475, -0.108))

	# Skin head.
	_part(_rig, _sphere(0.21, 18, 9), _skin_mat, FACE_CENTER)

	# Hair cap over the top/back of the head; its front edge forms the
	# hairline just above the face patch.
	_part(_rig, _sphere(0.218, 16, 8), _hair_mat, Vector3(0, 0.505, -0.115),
		Vector3(1.0, 0.94, 1.0))

	# Girl variant extras: hair locks down both sides of the face.
	_locks = Node3D.new()
	_rig.add_child(_locks)
	for s in [-1.0, 1.0]:
		_part(_locks, _capsule(0.045, 0.17, 8), _hair_mat,
			Vector3(0.195 * s, 0.415, -0.205))

	# Monster variant extras: two little horns at the top of the window.
	_horns = Node3D.new()
	_rig.add_child(_horns)
	var horn_mat := _flat_toon(Color(0.95, 0.90, 0.78), Color(1.0, 0.9, 0.7), 0.3)
	for s in [-1.0, 1.0]:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.034
		cone.height = 0.095
		cone.radial_segments = 8
		_part(_horns, cone, horn_mat, Vector3(0.125 * s, 0.645, -0.225),
			Vector3.ONE, Vector3(0, 0, -0.35 * s))

	# The face itself: an unshaded curved patch carrying the
	# image-generated face illustration, rendered just under the visor
	# glass (priority 1 < visor's 3). The visor shows only the central
	# part of the face; the helmet and hair cap cover the rest.
	_face_mat = StandardMaterial3D.new()
	_face_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_face_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_face_mat.render_priority = 1
	var patch := MeshInstance3D.new()
	patch.mesh = _make_face_patch_mesh()
	patch.material_override = _face_mat
	patch.position = FACE_CENTER
	_rig.add_child(patch)

	# Blink lid overlay: the same patch a hair further out (priority 2),
	# carrying a per-variant skin wash + closed-eye arcs over the eye
	# band. Hidden except during a blink.
	_lid_mat = StandardMaterial3D.new()
	_lid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_lid_mat.render_priority = 2
	_lid = MeshInstance3D.new()
	_lid.mesh = _make_face_patch_mesh(0.2155)
	_lid.material_override = _lid_mat
	_lid.position = FACE_CENTER
	_lid.visible = false
	_rig.add_child(_lid)

	_build_face_variants()
	set_face_variant(0)


## Curved patch matching the head sphere (radius 0.2135 around
## FACE_CENTER), spanning the front of the face. UVs map the drawn
## face texture: u across the azimuth (-50..50 deg), v up the
## elevation (-36..40 deg).
func _make_face_patch_mesh(radius := 0.2135) -> ArrayMesh:
	var az_steps := 14
	var el_steps := 10
	var az0 := deg_to_rad(-50.0)
	var az1 := deg_to_rad(50.0)
	var el0 := deg_to_rad(-36.0)
	var el1 := deg_to_rad(40.0)
	var r := radius
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in el_steps + 1:
		var el := lerpf(el0, el1, float(j) / el_steps)
		for i in az_steps + 1:
			var az := lerpf(az0, az1, float(i) / az_steps)
			var dir := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
			verts.append(dir * r)
			normals.append(dir)
			uvs.append(Vector2(float(i) / az_steps, float(j) / el_steps))
	for j in el_steps:
		for i in az_steps:
			var a := j * (az_steps + 1) + i
			var b := a + 1
			var c := a + az_steps + 1
			var d := c + 1
			# Godot front faces wind clockwise seen from outside; the
			# outward normals are authored in the normal array.
			idx.append_array([a, b, c, b, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The three face variants (Phase 1.9): image-generated illustrations
## in faces/face_*.png (magenta-keyed to transparency, pre-flipped to
## the patch's sampling convention). Only the central face shows
## through the visor; each variant also carries skin/hair tints for the
## 3D head underneath, toggleable side locks (girl) / horns (monster),
## and a blink-lid texture whose arcs sit on that variant's eye band.
## Eye centres below are fractions of the illustration canvas,
## measured on the generated art (normal, general spacing in all
## three: centres roughly 1/3 of the canvas apart).
const FACE_FILES := ["res://faces/face_boy.png", "res://faces/face_girl.png", "res://faces/face_monster.png"]


func _build_face_variants() -> void:
	_face_variants = [
		{  # 0: boy — dark brown hair/eyes, gentle smile.
			"skin": Color(1.0, 0.87, 0.74), "hair": Color(0.16, 0.11, 0.08),
			"locks": false, "horns": false,
			"eye_l": Vector2(0.352, 0.650), "eye_r": Vector2(0.660, 0.650),
		},
		{  # 1: girl — chestnut hair, lashes, open smile, side locks.
			"skin": Color(1.0, 0.88, 0.76), "hair": Color(0.48, 0.27, 0.14),
			"locks": true, "horns": false,
			"eye_l": Vector2(0.360, 0.562), "eye_r": Vector2(0.672, 0.562),
		},
		{  # 2: monster — mint skin, teal hair, purple eyes, horns.
			"skin": Color(0.66, 0.95, 0.80), "hair": Color(0.24, 0.62, 0.57),
			"locks": false, "horns": true,
			"eye_l": Vector2(0.340, 0.650), "eye_r": Vector2(0.672, 0.650),
		},
	]
	for i in _face_variants.size():
		var v: Dictionary = _face_variants[i]
		var tex: Texture2D = load(FACE_FILES[i]) as Texture2D
		if tex == null:
			# Fallback: a plain skin card, so a missing file never
			# breaks the avatar.
			var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
			img.fill(Color(v["skin"]))
			tex = ImageTexture.create_from_image(img)
		v["tex"] = tex
		v["lid"] = _draw_lid(v)


## Switch the face inside the visor: 0 boy, 1 girl, 2 monster.
## Bound to the X key (C is taken by zero-G descent).
func set_face_variant(idx: int) -> void:
	if _face_variants.is_empty():
		return
	_face_idx = wrapi(idx, 0, _face_variants.size())
	var v: Dictionary = _face_variants[_face_idx]
	_skin_mat.set_shader_parameter("tint", v["skin"])
	_hair_mat.set_shader_parameter("tint", v["hair"])
	_face_mat.albedo_texture = v["tex"]
	_lid_mat.albedo_texture = v["lid"]
	_locks.visible = bool(v["locks"])
	_horns.visible = bool(v["horns"])


func _set_eyes_closed(closed: bool) -> void:
	if closed == _eyes_closed or _face_variants.is_empty():
		return
	_eyes_closed = closed
	_lid.visible = closed


# --- Blink lid drawing (256x256 canvas, transparent background; drawn
# --- in the same image space as the face illustrations, then flipped
# --- to the patch convention like they are).

func _px(img: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, c)


func _fill_ellipse(img: Image, cx: int, cy: int, rx: int, ry: int, c: Color) -> void:
	for y in range(cy - ry, cy + ry + 1):
		for x in range(cx - rx, cx + rx + 1):
			var d := Vector2(float(x - cx) / float(rx), float(y - cy) / float(ry))
			if d.length() <= 1.0:
				_px(img, x, y, c)


func _closed_eye(img: Image, cx: int, cy: int, col: Color) -> void:
	# A relaxed downward-bulging line.
	for x in range(cx - 13, cx + 14):
		var t := float(x - cx) / 13.0
		var y := cy + int(5.0 * (1.0 - t * t))
		for k in 3:
			_px(img, x, y + k, col)


## Lid texture for one variant: a near-opaque wash in the variant's
## skin colour over the whole eye band, with a dark closed-eye arc at
## each eye centre. Shown for 0.16 s per blink, over the open face.
func _draw_lid(v: Dictionary) -> ImageTexture:
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var skin: Color = v["skin"]
	var wash := Color(skin.r, skin.g, skin.b, 0.96)
	var el: Vector2 = v["eye_l"]
	var er: Vector2 = v["eye_r"]
	var mid_y := int((el.y + er.y) * 0.5 * 256.0)
	# One wide wash covering both eyes and their highlights.
	_fill_ellipse(img, 128, mid_y, 100, 34, wash)
	# A second, tighter wash per eye for full coverage of the iris.
	_fill_ellipse(img, int(el.x * 256.0), int(el.y * 256.0), 34, 30, wash)
	_fill_ellipse(img, int(er.x * 256.0), int(er.y * 256.0), 34, 30, wash)
	_closed_eye(img, int(el.x * 256.0), int(el.y * 256.0), Color(0.10, 0.06, 0.05))
	_closed_eye(img, int(er.x * 256.0), int(er.y * 256.0), Color(0.10, 0.06, 0.05))
	img.flip_y()
	return ImageTexture.create_from_image(img)

## One stubby arm: shoulder pivot, short capsule arm, accent cuff, and
## a pointed cone hand — Papi-style (Nobita's Little Star Wars): a
## simple fingerless polygon cone with the tip pointing down, tipped
## slightly forward. No round mitten, no fingers.
## side = -1 left / +1 right. The right hand also holds the digging pick.
## One stubby arm in the kimono suit: a flared kimono sleeve
## (grey-green) over the shoulder, an indigo forearm, a vermillion
## cuff, and a pointed cone hand — Papi-style (Nobita's Little Star
## Wars): a simple fingerless polygon cone with the tip pointing
## down, tipped slightly forward. No round mitten, no fingers.
## side = -1 left / +1 right. The right hand also holds the digging pick.
func _make_arm(side: float, sleeve_mat: Material, cloth_mat: Material,
		cuff_mat: Material, hand_mat: Material, with_pick: bool) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = Vector3(0.315 * side, 0.17, 0)
	pivot.rotation.z = 0.30 * side  # Rest pose: hands angle slightly out.
	_rig.add_child(pivot)

	# Kimono sleeve: a gently flared tube hanging from the shoulder.
	var sleeve := CylinderMesh.new()
	sleeve.top_radius = 0.100
	sleeve.bottom_radius = 0.155
	sleeve.height = 0.26
	sleeve.radial_segments = 12
	_part(pivot, sleeve, sleeve_mat, Vector3(0, -0.11, 0))

	# Furisode (Phase 2.1): a long hanging sleeve bag on its own
	# pendulum pivot (driven by _update_sleeves). It hangs past the
	# hand, flattened front-to-back and offset a touch backward, so
	# the forearm emerges from its front — the dangling furisode
	# silhouette of a tennyo's robe.
	var slv := Node3D.new()
	slv.position = Vector3(0, -0.16, 0.02)
	pivot.add_child(slv)
	var bag := CylinderMesh.new()
	bag.top_radius = 0.135
	bag.bottom_radius = 0.165
	bag.height = 0.38
	bag.radial_segments = 12
	_part(slv, bag, sleeve_mat, Vector3(0, -0.20, 0.05), Vector3(1.0, 1.0, 0.55))
	# Cream trim ring at the sleeve's bottom edge.
	var trim := CylinderMesh.new()
	trim.top_radius = 0.166
	trim.bottom_radius = 0.168
	trim.height = 0.035
	trim.radial_segments = 12
	_part(slv, trim, hand_mat, Vector3(0, -0.378, 0.05), Vector3(1.0, 1.0, 0.55))
	if side < 0.0:
		_sleeve_l = slv
	else:
		_sleeve_r = slv
	# Forearm emerging from the sleeve.
	_part(pivot, _capsule(0.068, 0.26, 10), cloth_mat, Vector3(0, -0.26, 0))
	# Cuff ring at the wrist.
	_part(pivot, _cylinder(0.088, 0.06, 12), cuff_mat, Vector3(0, -0.375, 0))
	# Pointed polygon hand: flattened cone, tip down-forward.
	var hand := Node3D.new()
	hand.position = Vector3(0, -0.435, 0)
	hand.rotation.x = -0.22
	pivot.add_child(hand)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.078
	cone.bottom_radius = 0.0
	cone.height = 0.17
	cone.radial_segments = 10
	_part(hand, cone, hand_mat, Vector3.ZERO, Vector3(1.0, 1.0, 0.82))

	if with_pick:
		_make_pick(pivot)
	return pivot


## The little digging pick, gripped in the right mitten: brown handle
## angled down-forward, steel head bar with two small cone tips.
func _make_pick(arm_pivot: Node3D) -> void:
	var grip := Node3D.new()
	grip.position = Vector3(0, -0.45, -0.01)
	grip.rotation.x = 0.85  # Handle tips down-forward out of the fist.
	arm_pivot.add_child(grip)
	var wood := _flat_toon(Color(0.45, 0.30, 0.16), Color(0.8, 0.6, 0.35), 0.2)
	var steel := _flat_toon(Color(0.55, 0.62, 0.72), Color(0.7, 0.85, 1.0), 0.35)
	_part(grip, _cylinder(0.021, 0.34, 8), wood, Vector3.ZERO)
	_part(grip, _box(Vector3(0.20, 0.032, 0.032)), steel, Vector3(0, -0.17, 0))
	for s in [-1.0, 1.0]:
		var tip := CylinderMesh.new()
		tip.top_radius = 0.0
		tip.bottom_radius = 0.016
		tip.height = 0.075
		tip.radial_segments = 7
		_part(grip, tip, steel, Vector3(0.105 * s, -0.195, 0),
			Vector3.ONE, Vector3(0, 0, 1.35 * s))


## One short leg: hip pivot, stubby capsule leg, and a chunky rounded
## boot — light body, accent-orange sole and toe cap, unmistakably a foot.
## One short leg: hip pivot, stubby capsule leg, and a chunky rounded
## boot — brown body, dark sole, vermillion toe cap, unmistakably a
## foot. Under the sole sits the thruster (Phase 1.9 world rule:
## propulsion is in the soles — there is no backpack): a small dark
## nozzle and a shared emissive glow disc whose energy _animate
## drives (bright while drifting, ember at rest).
func _make_leg(side: float, leg_mat: Material, boot_mat: Material, accent: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = Vector3(0.135 * side, -0.30, 0)
	_rig.add_child(pivot)

	_part(pivot, _capsule(0.088, 0.27, 10), leg_mat, Vector3(0, -0.09, 0))
	var boot := Node3D.new()
	boot.position = Vector3(0, -0.18, -0.012)
	pivot.add_child(boot)
	# Boot body: rounded ellipsoid, long in Z so the toe points forward.
	_part(boot, _sphere(0.105, 12, 5), boot_mat, Vector3(0, 0.01, 0),
		Vector3(0.98, 0.66, 1.50))
	# Dark sole hugging the ground.
	var sole_mat := _flat_toon(Color(0.20, 0.16, 0.13), Color(0.5, 0.45, 0.35), 0.2)
	_part(boot, _sphere(0.105, 10, 5), sole_mat, Vector3(0, -0.048, 0),
		Vector3(1.0, 0.30, 1.52))
	# Accent toe cap over the front of the boot.
	_part(boot, _sphere(0.10, 10, 5), accent, Vector3(0, 0.005, -0.103),
		Vector3(0.95, 0.60, 0.62))
	# Sole thruster: nozzle + glow disc, tucked just under the sole so
	# its bottom lands flush with the avatar's ground plane.
	var nozzle := CylinderMesh.new()
	nozzle.top_radius = 0.034
	nozzle.bottom_radius = 0.058
	nozzle.height = 0.034
	nozzle.radial_segments = 10
	var nozzle_mat := _flat_toon(Color(0.15, 0.15, 0.18), Color(0.5, 0.6, 0.8), 0.3)
	_part(boot, nozzle, nozzle_mat, Vector3(0, -0.096, 0))
	if _thruster_mat == null:
		_thruster_mat = StandardMaterial3D.new()
		_thruster_mat.albedo_color = Color(0.10, 0.25, 0.30)
		_thruster_mat.emission_enabled = true
		_thruster_mat.emission = Color(0.45, 0.90, 1.0)
		_thruster_mat.emission_energy_multiplier = 0.4
	var glow := CylinderMesh.new()
	glow.top_radius = 0.040
	glow.bottom_radius = 0.040
	glow.height = 0.012
	glow.radial_segments = 10
	_part(boot, glow, _thruster_mat, Vector3(0, -0.116, 0))
	return pivot


## Hagoromo (Phase 2.1): two long ribbon cloths from the shoulders —
## the tennyo's celestial robe. Each ribbon is a small ArrayMesh
## strip (HAG_SEGMENTS x 2 verts) whose vertices _update_hagoromo
## rewrites every frame; the cloth is a parametric curve, not a
## physics sim. A small clasp sphere hides each root. The toon
## shader is cull_disabled, so the strip is double-sided.
func _build_hagoromo() -> void:
	var hag_mat := ShaderMaterial.new()
	hag_mat.shader = ToonShader
	var flat_n := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	flat_n.fill(Color(0.5, 0.5, 1.0))
	hag_mat.set_shader_parameter("albedo_tex", ImageTexture.create_from_image(_draw_hagoromo()))
	hag_mat.set_shader_parameter("normal_tex", ImageTexture.create_from_image(flat_n))
	hag_mat.set_shader_parameter("use_texture", true)
	hag_mat.set_shader_parameter("use_triplanar", false)
	hag_mat.set_shader_parameter("tex_scale", 1.0)
	hag_mat.set_shader_parameter("tint", Color.WHITE)
	hag_mat.set_shader_parameter("rim_color", Vector3(0.65, 0.80, 1.0))
	hag_mat.set_shader_parameter("rim_strength", 0.40)
	var clasp := _flat_toon(Color(0.74, 0.57, 0.26), Color(1.0, 0.8, 0.45), 0.3)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var mesh := ArrayMesh.new()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = hag_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# The strip is rebuilt in rig space every frame; give it a
		# generous AABB so it is never frustum-culled mid-wave.
		mi.custom_aabb = AABB(Vector3(-2.5, -2.5, -2.5), Vector3(5, 5, 5))
		_rig.add_child(mi)
		_hag_meshes.append(mesh)
		_part(_rig, _sphere(0.05, 10, 5), clasp, Vector3(0.17 * side, 0.25, 0.13))


## The hagoromo ribbon texture (128x256): a lengthwise gradient from
## indigo at the shoulder to a pale aqua-cream at the tip, soft
## cross-stripes gathering toward the tip, muted vermillion edge
## lines, and a few tiny kinari star sparkles. Image y runs root
## (top) to tip, matching the strip's v = 0..1.
func _draw_hagoromo() -> Image:
	var img := Image.create(128, 256, false, Image.FORMAT_RGBA8)
	var root_c := Color(0.36, 0.44, 0.62)
	var mid_c := Color(0.52, 0.60, 0.72)
	var tip_c := Color(0.80, 0.85, 0.78)
	var edge := Color(0.66, 0.36, 0.27)
	for y in 256:
		var t := float(y) / 255.0
		var c := root_c.lerp(mid_c, clampf(t * 1.6, 0.0, 1.0))
		c = c.lerp(tip_c, clampf((t - 0.45) * 1.6, 0.0, 1.0))
		# Cross-stripes: soft light bands, denser toward the tip.
		var ph := fmod(float(y) * (0.055 + 0.10 * t), 1.0)
		if ph < 0.16:
			c = c.lerp(Color(0.92, 0.90, 0.80), 0.10 * (1.0 - ph / 0.16))
		for x in 128:
			var cc := c
			if x < 4 or x > 123:
				cc = edge
			img.set_pixel(x, y, cc)
	# Tiny four-point star sparkles scattered over the lower half.
	var rng := RandomNumberGenerator.new()
	rng.seed = 2021
	for n in 26:
		var cx := rng.randi_range(10, 117)
		var cy := rng.randi_range(120, 246)
		var r := rng.randi_range(2, 4)
		var sc := Color(0.88, 0.82, 0.62)
		for d in range(-r, r + 1):
			_em_px(img, cx + d, cy, sc)
			_em_px(img, cx, cy + d, sc)
	return img


## Rewrite both ribbon strips for this frame. The curve is:
##   anchor + smoothed_dir * (L * t)      — the trail / drape
##   + an upward curl growing with t^2 in zero-G (the floating loop)
##   + a downward sag with t^2 on the ground (cloth weight)
##   + two travelling sine waves on perpendicular axes (flutter),
##     amplitude growing toward the free tip.
## The trail direction chases a target built from the rest pose and
## the body's own velocity: ribbons stream opposite the motion, and
## the chase rate rises with speed, so a dash leaves them flying.
## All smoothing is exponential — frame-rate independent.
func _update_hagoromo(delta: float) -> void:
	if _hag_meshes.size() < 2:
		return
	var local_vel := _view_basis.inverse() * velocity
	var speed := velocity.length()
	var flutter := 0.75 + clampf(speed / 6.0, 0.0, 1.0) * 0.9
	var wave_speed := 2.6 + speed * 0.35
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var rest := Vector3(0.38 * side, -0.62, 0.72).lerp(
			Vector3(0.55 * side, 0.38, 0.78), _float_amt).normalized()
		var target := rest
		if speed > 0.3:
			var trail := -local_vel / speed
			target = rest.lerp(trail, clampf(speed / 7.0, 0.0, 0.80)).normalized()
		var rate := lerpf(2.8, 6.0, clampf(speed / 8.0, 0.0, 1.0))
		var dir: Vector3 = _hag_dir[i]
		dir = dir.lerp(target, 1.0 - exp(-rate * delta))
		if dir.length() < 0.001:
			dir = rest
		dir = dir.normalized()
		_hag_dir[i] = dir
		# Perpendicular frame for the waves and the ribbon's width.
		var side_vec := dir.cross(Vector3.UP)
		if side_vec.length() < 0.05:
			side_vec = Vector3.RIGHT
		side_vec = side_vec.normalized()
		var wave_vec: Vector3 = side_vec.cross(dir).normalized()
		var anchor := Vector3(0.17 * side, 0.25, 0.13)
		var phase := 0.0 if i == 0 else 2.1
		var pts: Array[Vector3] = []
		pts.resize(HAG_SEGMENTS + 1)
		for j in HAG_SEGMENTS + 1:
			var t := float(j) / HAG_SEGMENTS
			var p := anchor + dir * (HAG_LENGTH * t)
			p += Vector3.UP * (_float_amt * 0.30 * t * t)
			p -= Vector3.UP * ((1.0 - _float_amt) * 0.12 * t * t)
			var w1 := sin(_anim_t * wave_speed - t * 6.5 + phase) * (0.05 + 0.06 * t)
			var w2 := cos(_anim_t * wave_speed * 0.73 - t * 4.6 + phase * 1.7) * (0.035 + 0.05 * t)
			p += side_vec * (w1 * flutter) + wave_vec * (w2 * flutter)
			pts[j] = p
		# Build the strip: two verts per row, width tapering to the tip.
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var idx := PackedInt32Array()
		for j in HAG_SEGMENTS + 1:
			var t := float(j) / HAG_SEGMENTS
			var w := (0.175 * (1.0 - 0.45 * t) + sin(t * PI) * 0.03) * 0.5
			var tanv: Vector3
			if j == 0:
				tanv = pts[1] - pts[0]
			elif j == HAG_SEGMENTS:
				tanv = pts[j] - pts[j - 1]
			else:
				tanv = pts[j + 1] - pts[j - 1]
			var nrm: Vector3 = side_vec.cross(tanv)
			if nrm.length() < 0.001:
				nrm = Vector3.BACK
			nrm = nrm.normalized()
			verts.append(pts[j] - side_vec * w)
			verts.append(pts[j] + side_vec * w)
			normals.append(nrm)
			normals.append(nrm)
			uvs.append(Vector2(0.0, t))
			uvs.append(Vector2(1.0, t))
		for j in HAG_SEGMENTS:
			var a := j * 2
			idx.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = idx
		var mesh := _hag_meshes[i] as ArrayMesh
		mesh.clear_surfaces()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## Furisode pendulum (Phase 2.1): each sleeve bag hangs from a pivot
## on the arm and swings on a damped spring. Excitation comes from
## the arm's own angular acceleration (the sleeve lags the arm) and
## from the body's local acceleration (the sleeve trails the motion),
## plus a gentle periodic forcing in zero-G so the sleeves keep
## dancing while drifting. No cloth sim — just two springs.
func _update_sleeves(delta: float) -> void:
	if _sleeve_l == null or _sleeve_r == null:
		return
	var dt := minf(delta, 0.05)
	var pivots: Array[Node3D] = [_sleeve_l, _sleeve_r]
	var arms: Array[Node3D] = [_arm_l, _arm_r]
	var local_vel := _view_basis.inverse() * velocity
	var local_acc := (local_vel - _slv_prev_lvel) / maxf(dt, 0.001)
	_slv_prev_lvel = local_vel
	local_acc = local_acc.clamp(Vector3(-25, -25, -25), Vector3(25, 25, 25))
	const K := 55.0
	const C := 5.0
	for i in 2:
		var arm_ang: float = arms[i].rotation.x
		var arm_vel := clampf((arm_ang - float(_slv_prev_arm[i])) / maxf(dt, 0.001), -20.0, 20.0)
		var arm_acc := clampf((arm_vel - float(_slv_prev_armvel[i])) / maxf(dt, 0.001), -250.0, 250.0)
		_slv_prev_arm[i] = arm_ang
		_slv_prev_armvel[i] = arm_vel
		var ang: Vector2 = _slv_ang[i]
		var vel: Vector2 = _slv_vel[i]
		var phase := 0.0 if i == 0 else 1.9
		var acc := Vector2(
			-K * ang.x - C * vel.x - arm_acc * 0.040 + local_acc.z * 0.08,
			-K * ang.y - C * vel.y - local_acc.x * 0.08)
		acc.x += sin(_anim_t * 1.35 + phase) * 0.55 * _float_amt
		acc.y += cos(_anim_t * 1.05 + phase * 1.7) * 0.40 * _float_amt
		vel += acc * dt
		ang += vel * dt
		ang.x = clampf(ang.x, -0.65, 0.65)
		ang.y = clampf(ang.y, -0.65, 0.65)
		_slv_ang[i] = ang
		_slv_vel[i] = vel
		pivots[i].rotation = Vector3(ang.x, 0.0, ang.y)


## Procedural life: idle bob + soft squash, walk swing on the limb
## pivots, a floaty open-arm pose in zero-G, and a blink every few
## seconds. All smoothing is exponential / delta-driven, so it stays
## smooth at any frame rate.
func _animate(delta: float) -> void:
	_anim_t += delta

	var target_swing := 0.0
	var target_float := 0.0
	if in_gravity:
		var v_tan := velocity - gravity_up * velocity.dot(gravity_up)
		target_swing = clampf(v_tan.length() / SPEED_WALK, 0.0, 1.0)
	else:
		target_float = 1.0
		target_swing = clampf(velocity.length() / SPEED_DRIFT, 0.0, 1.0) * 0.45
	_swing = lerpf(_swing, target_swing, 1.0 - exp(-8.0 * delta))
	_float_amt = lerpf(_float_amt, target_float, 1.0 - exp(-4.0 * delta))

	# Stride phase advances with the smoothed swing amount so the feet
	# roughly keep up with the ground speed.
	_stride_phase += delta * (2.2 + 6.0 * _swing) * (0.30 + 0.70 * _swing)

	# Idle bob + soft squash (gentler while walking), plus a slow
	# extra hover sway in zero-G.
	var idle := 1.0 - _swing * 0.55
	var bob := sin(_anim_t * 2.2) * 0.020 * idle
	bob += sin(_stride_phase * 2.0) * 0.012 * _swing
	bob += sin(_anim_t * 1.4) * 0.010 * _float_amt
	_rig.position.y = bob
	var sq := 1.0 + sin(_anim_t * 2.2 + 0.7) * 0.022 * idle
	_rig.scale = Vector3(2.0 - sq, sq, 2.0 - sq)
	_rig.rotation.x = -_swing * 0.07  # Slight lean into the walk.

	# Limb swing: arms and legs in opposite phase.
	var s := sin(_stride_phase) * 0.55 * _swing
	var sway := sin(_anim_t * 1.6) * 0.06 * (idle + _float_amt)
	_arm_l.rotation.x = s + sway
	_arm_r.rotation.x = -s + sway * 0.7
	_leg_l.rotation.x = -s * 0.85
	_leg_r.rotation.x = s * 0.85
	# Rest pose: arms hang slightly outward; in zero-G they float open.
	var open := 0.30 + 0.38 * _float_amt
	_arm_l.rotation.z = -open
	_arm_r.rotation.z = open

	# Boot-sole thrusters: bright while drifting (brighter with
	# speed), a faint ember on the ground or at rest.
	if _thruster_mat != null:
		var target_e := 0.25
		if not in_gravity:
			target_e = 0.8 + clampf(velocity.length() / SPEED_DRIFT, 0.0, 1.0) * 2.4
		_thruster_mat.emission_energy_multiplier = lerpf(
			_thruster_mat.emission_energy_multiplier, target_e, 1.0 - exp(-6.0 * delta))

	# Blink: briefly show the lid overlay (closed eyes) every
	# 2.2–4.0 s.
	if _blink_phase >= 0.0:
		_blink_phase += delta
		if _blink_phase >= 0.16:
			_blink_phase = -1.0
			_blink_timer = 2.2 + randf() * 1.8
			_set_eyes_closed(false)
	else:
		_blink_timer -= delta
		if _blink_timer <= 0.0:
			_blink_phase = 0.0
			_set_eyes_closed(true)

	# Tennyo robe (Phase 2.1): furisode sleeve pendulums and the
	# hagoromo ribbon strips follow the body's motion.
	_update_sleeves(delta)
	_update_hagoromo(delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		_apply_look(mm.relative.x, mm.relative.y)
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			if k.keycode == KEY_V:
				_fps = not _fps
				_body.visible = not _fps
			elif k.keycode == KEY_X:
				set_face_variant(_face_idx + 1)
			elif k.keycode == KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _apply_look(dx: float, dy: float) -> void:
	var sens := 0.0025
	_view_basis = Basis(_smooth_up, -dx * sens) * _view_basis
	var right := _view_basis.x.normalized()
	_view_basis = Basis(right, -dy * sens) * _view_basis
	_realign_view()


func _realign_view() -> void:
	# Rebuild the view basis with its up locked to the smoothed gravity-up,
	# so pitch stays < 90 degrees and the camera never rolls.
	var fwd := -_view_basis.z.normalized()
	var back := -fwd
	var right := _smooth_up.cross(back)
	if right.length() < 0.001:
		return
	right = right.normalized()
	var up2 := back.cross(right).normalized()
	_view_basis = Basis(right, up2, back)


func _input_dir() -> Vector3:
	var v := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_A):
		v.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		v.x += 1.0
	if Input.is_physical_key_pressed(KEY_W):
		v.z -= 1.0
	if Input.is_physical_key_pressed(KEY_S):
		v.z += 1.0
	if Input.is_physical_key_pressed(KEY_SPACE):
		v.y += 1.0
	if Input.is_physical_key_pressed(KEY_C):
		v.y -= 1.0
	return v


func _physics_process(delta: float) -> void:
	var center := global_position + Vector3(0, 0, 1000)  # Far away = no gravity if unset.
	if asteroid != null:
		center = asteroid.global_position
	var to_center := center - global_position
	var dist := to_center.length()
	in_gravity = asteroid != null and dist < asteroid.get("gravity_outer") and dist > 0.001
	if in_gravity:
		gravity_up = (-to_center / dist).normalized()
		# Strength ramps 0.3 -> 1.0 across the outer 2.5 m of the field, so
		# crossing the boundary is a gentle capture, not a switch.
		var t := clampf((float(asteroid.get("gravity_outer")) - dist) / 2.5, 0.0, 1.0)
		_grav_strength = lerpf(0.3, 1.0, t * t * (3.0 - 2.0 * t))
		_smooth_up = _rotate_toward(_smooth_up, gravity_up, 4.5 * delta)
	else:
		_grav_strength = 0.0
	up_direction = gravity_up
	_realign_view()

	var wish := _view_basis * _input_dir()

	if in_gravity:
		_step_gravity(wish, delta)
	else:
		_step_drift(wish, delta)

	# If we are standing on the rock, ride along when it drifts.
	var was_on_floor := is_on_floor()
	move_and_slide()
	if was_on_floor and in_gravity and asteroid != null:
		global_position += asteroid.get("frame_delta")

	_update_camera(delta)
	_animate(delta)


func _step_drift(wish: Vector3, delta: float) -> void:
	var target := wish * SPEED_DRIFT
	# Frame-rate independent exponential damping (smooth at any fps).
	velocity = velocity.lerp(target, 1.0 - exp(-3.5 * delta))


func _step_gravity(wish: Vector3, delta: float) -> void:
	# Split velocity into "up" (along gravity_up) and tangent parts.
	var v_up := velocity.dot(gravity_up)
	var v_tan := velocity - gravity_up * v_up

	var wish_tan := wish - gravity_up * wish.dot(gravity_up)
	if wish_tan.length() > 1.0:
		wish_tan = wish_tan.normalized()
	v_tan = v_tan.lerp(wish_tan * SPEED_WALK, 1.0 - exp(-10.0 * delta))

	if is_on_floor():
		if Input.is_physical_key_pressed(KEY_SPACE):
			v_up = JUMP_SPEED
		else:
			v_up = -0.5  # Stay stuck to the surface.
	else:
		v_up -= GRAVITY_ACCEL * _grav_strength * delta

	velocity = v_tan + gravity_up * v_up


func _update_camera(delta: float) -> void:
	var eye := global_position + _smooth_up * 0.45
	if _fps:
		_cam.global_transform = Transform3D(_view_basis, eye)
		_cam_ready = false
	else:
		var fwd := -_view_basis.z
		var want := eye - fwd * 3.4 + _smooth_up * 0.3
		if not _cam_ready:
			_cam_pos = want
			_cam_ready = true
		else:
			# Exponential smoothing: the TPS camera glides over bumps and
			# gravity transitions instead of locking rigidly to the body.
			_cam_pos = _cam_pos.lerp(want, 1.0 - exp(-14.0 * delta))
		_cam.global_transform = Transform3D(_view_basis, _cam_pos)
	# Body faces the view direction, standing on the local "ground".
	_body.global_transform = Transform3D(_view_basis, global_position)
	# The follow lamp hovers at the helmet, a touch toward the facing.
	_lamp.global_position = global_position + _smooth_up * 0.55 - _view_basis.z * 0.15
