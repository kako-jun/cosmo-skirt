extends Node3D
## 宇虫 (uchuu-mushi — "space bugs"): the noctiluca of this universe.
##
## Tiny fictional glowing particles drifting in the airless space between
## the rocks, so the in-between areas never feel empty. Real-space
## particles (not sky shader): a GPUParticles3D cloud that main.gd keeps
## centred on the player — near-to-mid range, slow drift, gentle
## very slow eased fade-in/out via the lifetime colour ramp (each mote takes
## tens of seconds to appear and to vanish; Issue #50), cyan to blue-green
## to sit inside the world's cosmic blue. Two billboard draw passes
## (wide soft halo + small bright core), additive, no depth write:
## 35 particles, 2 draw calls — negligible against the 60 fps budget.
## Density knob (COUNT) and spawn notes: see docs/world.md.

const COUNT := 35
const RADIUS := 9.0        # Cloud radius around the player (m).
const LIFETIME := 45.0     # One mote's whole life = appear, breathe, vanish (s). Was 7.0 until Issue #50.
const FADE_FRAC := 0.35    # Share of the life spent easing in (and again easing out).
const PEAK_ALPHA := 0.95   # Brightest point of the ramp.
const BREATH_LOW := 0.6    # Mid-life dip, as a fraction of PEAK_ALPHA (1.0 = no breathing).
const RAMP_STOPS := 48     # Gradient stops sampled from the ease curve (smooth, no kinks).
const BURST_LIFETIME := 4.0       # Shift burst: whole life (s).
const BURST_FADE_IN := 0.30       # Share of the burst life spent easing in.
const BURST_PEAK_ALPHA := 0.9

var motes: GPUParticles3D
var _burst: GPUParticles3D
var _burst_free_at_msec := 0


func _ready() -> void:
	motes = _build_motes()
	add_child(motes)
	_burst = _build_burst()
	add_child(_burst)


## Shift reaction (Issue #1): when the player hooks the 宇虫 field
## and shifts, the motes along the path flare up. A single one-shot
## burst, world-anchored (top-level + non-local coords, so it does
## not follow the player cloud), its emission sphere stretched over
## the travelled segment. One extra draw call, only while it lives.
func react_shift(a: Vector3, b: Vector3) -> void:
	if _burst == null:
		return
	# Never restart a burst that is still alive: that would cut its
	# particles off at once. The next shift after it has faded re-fires.
	if Time.get_ticks_msec() < _burst_free_at_msec:
		return
	_burst_free_at_msec = Time.get_ticks_msec() + int(BURST_LIFETIME * 1000.0)
	_burst.global_position = (a + b) * 0.5
	var pm := _burst.process_material as ParticleProcessMaterial
	pm.emission_sphere_radius = clampf(a.distance_to(b) * 0.5, 1.0, 6.0)
	_burst.restart()


## Eased 0 -> peak -> (slow breath) -> peak -> 0 alpha curve, `u` in 0..1.
## Exactly 0 at both ends so a mote is re-spawned only while invisible.
static func mote_alpha(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	var f := FADE_FRAC
	if u < f:
		return PEAK_ALPHA * smoothstep(0.0, 1.0, u / f)
	if u > 1.0 - f:
		return PEAK_ALPHA * smoothstep(0.0, 1.0, (1.0 - u) / f)
	# Middle band: one slow cosine dip and return.
	var m := (u - f) / (1.0 - 2.0 * f)
	var k := 0.5 - 0.5 * cos(m * TAU)
	return PEAK_ALPHA * lerpf(1.0, BREATH_LOW, k)


static func burst_alpha(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	if u < BURST_FADE_IN:
		return BURST_PEAK_ALPHA * smoothstep(0.0, 1.0, u / BURST_FADE_IN)
	return BURST_PEAK_ALPHA * smoothstep(0.0, 1.0, (1.0 - u) / (1.0 - BURST_FADE_IN))


static func _ramp_from(fn: Callable) -> GradientTexture1D:
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for i in RAMP_STOPS + 1:
		var u := float(i) / float(RAMP_STOPS)
		offs.append(u)
		cols.append(Color(1, 1, 1, fn.call(u)))
	var grad := Gradient.new()
	grad.offsets = offs
	grad.colors = cols
	var ramp := GradientTexture1D.new()
	ramp.gradient = grad
	ramp.width = 256
	return ramp


# Multiply the lifetime ramp by a smooth camera-distance fade. The
# inner radius covers even the widest halo at the near plane.
static func _fade_near_camera(material: StandardMaterial3D) -> void:
	material.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	material.distance_fade_min_distance = 0.45
	material.distance_fade_max_distance = 1.8


func _build_burst() -> GPUParticles3D:
	var tex := _glow_texture()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 3.0  # Set per shift in react_shift().
	pm.spread = 180.0
	pm.initial_velocity_min = 0.4
	pm.initial_velocity_max = 1.2
	pm.gravity = Vector3.ZERO
	pm.damping_min = 0.8
	pm.damping_max = 1.2
	pm.scale_min = 0.8
	pm.scale_max = 1.6
	pm.color_ramp = _ramp_from(burst_alpha)
	pm.color = Color(0.55, 0.95, 1.0)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	_fade_near_camera(mat)
	mat.albedo_texture = tex
	mat.albedo_color = Color(0.7, 1.0, 1.0, 0.95)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.16, 0.16)
	quad.material = mat

	var p := GPUParticles3D.new()
	p.name = "UchumushiBurst"
	p.amount = 48
	p.lifetime = BURST_LIFETIME
	p.one_shot = true
	p.explosiveness = 0.5
	p.local_coords = false
	p.top_level = true
	p.process_material = pm
	p.draw_pass_1 = quad
	p.visibility_aabb = AABB(Vector3(-16, -16, -16), Vector3(32, 32, 32))
	p.emitting = false
	return p


func _glow_texture() -> ImageTexture:
	# Soft radial dot: bright heart, long falloff. RGB carries the falloff
	# (additive blending), alpha mirrors it for safety.
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := size * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x - c + 0.5, y - c + 0.5).length() / c
			var v := pow(clampf(1.0 - d, 0.0, 1.0), 2.2)
			img.set_pixel(x, y, Color(v, v, v, v))
	return ImageTexture.create_from_image(img)


func _build_motes() -> GPUParticles3D:
	var tex := _glow_texture()

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = RADIUS
	pm.spread = 180.0
	pm.initial_velocity_min = 0.04
	pm.initial_velocity_max = 0.16
	pm.gravity = Vector3.ZERO
	pm.damping_min = 0.0
	pm.damping_max = 0.0
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	# Cyan base with a hue wander toward blue-green (and a touch of blue).
	pm.hue_variation_min = -0.05
	pm.hue_variation_max = 0.09
	# Slow eased fade-in, one gentle breath mid-life, slow eased fade-out.
	# Particles are spawned continuously with staggered phases, so the
	# field never pulses in unison.
	pm.color_ramp = _ramp_from(mote_alpha)
	pm.color = Color(0.45, 0.92, 1.0)  # Cyan heart of the palette.

	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	halo_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	halo_mat.vertex_color_use_as_albedo = true
	_fade_near_camera(halo_mat)
	halo_mat.albedo_texture = tex
	halo_mat.albedo_color = Color(0.5, 0.95, 1.0, 0.30)
	var halo := QuadMesh.new()
	halo.size = Vector2(0.34, 0.34)
	halo.material = halo_mat

	var core_mat := StandardMaterial3D.new()
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	core_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	core_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	core_mat.vertex_color_use_as_albedo = true
	_fade_near_camera(core_mat)
	core_mat.albedo_texture = tex
	core_mat.albedo_color = Color(0.75, 1.0, 1.0, 0.95)
	var core := QuadMesh.new()
	core.size = Vector2(0.10, 0.10)
	core.material = core_mat

	var p := GPUParticles3D.new()
	p.name = "Uchumushi"
	p.amount = COUNT
	p.lifetime = LIFETIME
	p.preprocess = LIFETIME  # Volume is already full when the scene opens.
	p.randomness = 0.6
	p.local_coords = true    # The node follows the player; the cloud is his.
	p.process_material = pm
	p.draw_passes = 2
	p.draw_pass_1 = halo
	p.draw_pass_2 = core
	# Local coords + a following node: keep the cull box generous.
	p.visibility_aabb = AABB(Vector3(-RADIUS - 2.0, -RADIUS - 2.0, -RADIUS - 2.0),
		Vector3.ONE * (RADIUS + 2.0) * 2.0)
	return p
