extends Node3D
## 宇虫 (uchuu-mushi — "space bugs"): the noctiluca of this universe.
##
## Tiny fictional glowing particles drifting in the airless space between
## the rocks, so the in-between areas never feel empty. Real-space
## particles (not sky shader): a GPUParticles3D cloud that main.gd keeps
## centred on the player — near-to-mid range, slow drift, gentle
## fade-in/out blinking via the lifetime colour ramp, cyan to blue-green
## to sit inside the world's cosmic blue. Two billboard draw passes
## (wide soft halo + small bright core), additive, no depth write:
## 70 particles (COUNT; Issue #37 cut it from 220 — too crowded), 2 draw
## calls — negligible against the 60 fps budget. COUNT is the one knob
## for density; spawn stays even (explosiveness 0, randomised lifetimes,
## preprocess = LIFETIME) at any value, so a low count never pulses.

const COUNT := 70          # Density knob: motes in the cloud (was 220).
const RADIUS := 9.0        # Cloud radius around the player (m).
const LIFETIME := 7.0      # Also the blink cycle length (s).

var motes: GPUParticles3D
var _burst: GPUParticles3D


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
	_burst.global_position = (a + b) * 0.5
	var pm := _burst.process_material as ParticleProcessMaterial
	pm.emission_sphere_radius = clampf(a.distance_to(b) * 0.5, 1.0, 6.0)
	_burst.restart()


func _build_burst() -> GPUParticles3D:
	var tex := _glow_texture()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 3.0  # Set per shift in react_shift().
	pm.spread = 180.0
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 2.2
	pm.gravity = Vector3.ZERO
	pm.damping_min = 1.2
	pm.damping_max = 1.8
	pm.scale_min = 0.8
	pm.scale_max = 1.6
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	grad.colors = PackedColorArray([
		Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = grad
	ramp.width = 64
	pm.color_ramp = ramp
	pm.color = Color(0.55, 0.95, 1.0)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = tex
	mat.albedo_color = Color(0.7, 1.0, 1.0, 0.95)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.16, 0.16)
	quad.material = mat

	var p := GPUParticles3D.new()
	p.name = "UchumushiBurst"
	p.amount = 48
	p.lifetime = 0.7
	p.one_shot = true
	p.explosiveness = 0.9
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
	# Blink: fade in, breathe once mid-life, fade out. Particles are
	# spawned continuously with staggered phases, so the whole field
	# shimmers gently instead of pulsing in unison.
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.22, 0.52, 0.78, 1.0])
	grad.colors = PackedColorArray([
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.95), Color(1, 1, 1, 0.5),
		Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = grad
	ramp.width = 128
	pm.color_ramp = ramp
	pm.color = Color(0.45, 0.92, 1.0)  # Cyan heart of the palette.

	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	halo_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	halo_mat.vertex_color_use_as_albedo = true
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
