extends CharacterBody3D
## Cosmo Skirt — the player (default guest astronaut).
##
## Two movement modes, switched automatically:
## - Free drift (zero-G): WASD + Space/C relative to the view, damped.
## - Ground mode (Issue #1, the "transparent ground" model): within the
##   asteroid's gravity range a transparent ground plane — a facet — is
##   generated at the avatar's feet, aligned to the avatar's facing.
##   Controls and camera live entirely in that facet's frame (ordinary
##   ground controls: yaw/pitch against the facet's up, horizon always
##   level), so walking gives the camera NO automatic rotation at all.
##   The facet's up only re-bases toward the true surface normal when
##   the two have diverged past FACET_REBASE_ANGLE, and then gently,
##   re-levelling the horizon while the view direction is preserved.
##   Radial gravity remains only as the force that holds the avatar
##   onto the rock (and lets it jump / be captured from drift); it no
##   longer steers the camera. Leaving the range returns to free drift.
##
## Controls are the standard twin-stick layout everywhere: left stick /
## WASD / left-half touch drag = move, right stick / mouse / right-half
## touch drag = camera. Dash = Shift (or LB), uchumushi-field shift =
## Q / right mouse (or RB): an instant move to the camera's aim point,
## wall or no wall, paid for in potato gas. A two-or-more-finger
## downward swipe on a screen half fires that hand's tool (signal
## tool_used; the tools themselves arrive with Issue #9). No on-screen
## buttons anywhere; portrait uses the identical scheme.
##
## View: TPS by default, V toggles FPS.

# TPS camera (Issue #34). All camera feel lives in these constants.
const CAM_ARM := 4.0           # m: arm length (never shortened).
const CAM_START_TIME := 0.12   # s: follow softness while the target moves (gentle start; camera hits 90% speed in about 3x this).
const CAM_STOP_TIME := 0.06    # s: follow stiffness once the target stops (quick, no long tail).
const CAM_CLEARANCE := 0.5     # m: min height above the collision shell (final position).
const CAM_MIN_DIST := 3.0      # m: min distance to the avatar eye (final position). The last pass is the clearance pass, so the distance can sag a little below this (see docs/camera.md).
const CAM_GIN_TIME := 0.25     # s: hand-over of the camera target when gravity takes over.
const CAM_CORR_TIME := 0.04    # s: low-pass on the final constraint correction (no one-frame shove).
const CAM_SOFT := 0.15         # rad: soft width of the orbit-elevation floor.
const CAM_SOFT_POS := 0.15     # m: soft width of the final-position guarantees.
const SPEED_DRIFT := 6.0
const SPEED_WALK := 4.0
const GRAVITY_ACCEL := 14.0
const JUMP_SPEED := 6.0

# Transparent ground facet (Issue #1): re-base only past this angle
# between facet up and the true surface normal (radians), ease at this
# rate, and stop once back inside the settle angle.
const FACET_REBASE_ANGLE := 0.45
const FACET_REBASE_RATE := 1.8
const FACET_SETTLE_ANGLE := 0.02
# Horizon-follow inertia (Issue #34): the re-base eases IN over this long
# (gentle start) and brakes proportionally to the remaining angle (quick
# stop, ~1/FACET_STOP_GAIN s tail, no abrupt cut).
const FACET_EASE_TIME := 0.3
const FACET_STOP_GAIN := 10.0

# Dash: a short thruster burst (soles), short cooldown, free. In
# drift it is an impulse; on the ground the walk lerp would eat an
# impulse in ~0.1 s, so there the burst is sustained at DASH_SPEED
# for DASH_TIME instead — comparable travel in both modes.
const DASH_IMPULSE := 7.5
const DASH_COOLDOWN := 0.8
const DASH_SPEED := 8.5
const DASH_TIME := 0.35
# Uchumushi-field shift: instant move to the aim point, max range,
# short cooldown, paid in potato gas from the home rock's store
# (Issue #1: the soles' propulsion runs on potato gas).
const SHIFT_RANGE := 12.0
const SHIFT_COOLDOWN := 1.0
const SHIFT_GAS_COST := 5.0
# Touch tool gesture: two or more fingers on one half, centroid
# travelling this many pixels downward, fires that hand's tool.
const TOOL_SWIPE_PX := 70.0

signal tool_used(hand: String)

var uchumushi: Node3D = null  # Set by main.gd; react_shift() is called on shifts.

var dash_cooldown_left := 0.0
var shift_cooldown_left := 0.0
var shift_count := 0          # Completed shifts (HUD / harness readout).
var tool_use_count := 0
var last_tool_hand := ""

# Transparent-ground facet state. _yaw/_pitch are the player's look
# angles inside the facet frame; _view_basis is rebuilt from them
# every physics frame while the facet is active.
var _facet_active := false
var _facet_up := Vector3.UP
var _facet_basis := Basis.IDENTITY
var _facet_rebasing := false
var _facet_ease_t := 0.0
var _yaw := 0.0
var _pitch := 0.0
var _cam_vel := Vector3.ZERO
var _cam_want_prev := Vector3.ZERO
var _cam_vt_prev := 0.0
var _cam_w := 0.0
var _cam_final_pos := Vector3.ZERO
var _cam_eye_last := Vector3.ZERO  # Eye used for the latest camera update (harness).
var _ground_basis := Basis.IDENTITY  # Body/capsule basis on the true surface (Issue #34).

var _shift_pending := false
## Issue #50: no abrupt switches. View / face / shift changes happen
## behind a short dip-to-dark crossfade. Headless harnesses may set this
## to true to get the old immediate behaviour.
var instant_transitions := false
var _queued_action := Callable()  # One V/X/Q pressed during a dip: runs right after it.
var _veil_tween: Tween
const SHIFT_VEIL_ALPHA := 0.4   # Soft dimming that hides the shift cut (not a blackout).
const SHIFT_VEIL_TIME := 0.15
const DIP_OUT := 0.14   # Fade to dark (s).
const DIP_HOLD := 0.06  # Time fully dark while the switch happens (s).
const DIP_IN := 0.20    # Fade back (s).
const DIP_COLOR := Color(0.01, 0.02, 0.06)
const BLINK_FADE := 0.07  # Eyelid wash fade time (s).
const STREAK_FADE_IN := 0.35
const STREAK_LIFE := 1.4
var _dip_rect: ColorRect
var _dip_tween: Tween
var _lid_a := 0.0
var _dash_flash := 0.0  # Extra thruster glow right after a dash.
var _dash_dir := Vector3.ZERO  # Sustained ground-dash direction.
var _dash_time := 0.0          # Ground-dash seconds remaining.
var _capsule_shape: CapsuleShape3D  # Kept for shift target validation.
var _streaks: Array = []  # Live shift streaks: {mi, mat, life}.

# Touch state: index -> {pos, half}. The first left-half touch is the
# move stick; right-half drags look. Per-half two-finger swipe state.
var _touches: Dictionary = {}
var _touch_move_id := -1
var _touch_move_origin := Vector2.ZERO
var _touch_move := Vector2.ZERO
var _swipe_start_y := {"left": -1.0, "right": -1.0}
var _swipe_fired := {"left": false, "right": false}

# Test/dev hook: when active, _input_dir() returns this vector.
var _input_override := Vector3.ZERO
var _input_override_on := false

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
var _face_patch: MeshInstance3D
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
# Front cloth (this pass): the kimono front is two overlapping
# parametric panels on the chest (wearer's-left panel over the right
# — 左前), and the cream collar band is no longer two rigid boxes but
# a pair of soft cloth strips in the hagoromo's language: segmented
# strips rebuilt every frame, sine wave + velocity lag, same toon
# material family. The main strip runs neck -> throat -> diagonally
# down the overlap seam to the obi, the path a kimono collar band
# actually takes; the short sub strip forms the other leg of the
# neck V and tucks under at the throat.
const RIB_SEGMENTS := 22
var _ribbon_meshes: Array = []  # One ArrayMesh per collar strip.
var _ribbon_paths: Array = []  # Per strip: {pts, widths, phase}.
var _ribbon_lag := Vector3.ZERO  # Smoothed local velocity (cloth lag).
var _front_panel_meshes: Array = []  # The two static overlap panels.
# Face mask (Phase 2.4): an opaque black annulus on the helmet front
# — a circular frame with a round hole; the face shows through the
# hole instead of floating in the open bubble with the dark socket
# peeking at the jaw sides. The hole's lower edge is raised (a lip)
# and each face variant is pitched slightly on its spherical patch,
# so the illustration's chin / jaw line stays hidden behind the
# frame: eyes, nose and mouth show, the jaw contour does not.
var _mask_mi: MeshInstance3D
var _skirt  # Skirt (skirt.gd): waist cloth, fluttered like the collar ribbons.
var _ears_mi: MeshInstance3D  # Cat ears (ears.gd).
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
var _cam_gin_t := 99.0          # s since entering the ground facet (eases the target hand-over).
var _cam_gin_started := false
var _cam_corr := Vector3.ZERO      # Low-passed final-constraint correction.
var _cam_ready_prev := false
var _cam_gin_from := Vector3.ZERO  # Old target at entry, then the offset being blended out.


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
	_capsule_shape = cap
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
	var dip_layer := CanvasLayer.new()
	dip_layer.layer = 3  # Over the world, under the HUD and settings.
	add_child(dip_layer)
	_dip_rect = ColorRect.new()
	_dip_rect.color = DIP_COLOR
	_dip_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dip_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dip_rect.modulate.a = 0.0
	dip_layer.add_child(_dip_rect)

	floor_snap_length = 0.4
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


const Settings := preload("res://settings.gd")
const ToonShader := preload("res://toon.gdshader")
const Skirt := preload("res://skirt.gd")
const Ears := preload("res://ears.gd")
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

	# --- Kimono front (this pass): two overlapping parametric panels
	# on the chest (wearer's-left over the right — 左前) and the cream
	# collar band as soft cloth strips over them. The straight rigid
	# collar boxes of Phase 1.9 are gone: they read as straps.
	_build_front_panels()
	_build_front_ribbons()
	_skirt = Skirt.new()
	_skirt.build(_rig, shu)  # Waist skirt (Issue #41).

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
	# Cat ears (Issue #43): white rounded cones on top of the helmet, one mesh.
	_ears_mi = _part(_rig, Ears.make_mesh(), _flat_toon(Ears.COLOR, Ears.RIM, 0.25), Vector3.ZERO)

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


## Chest surface point on a capsule-parallel shell around the torso
## (base radius 0.30, top-cap centre at y = 0.03 — the torso capsule's
## own geometry), pushed out by r_off. phi is the azimuth in degrees
## (0 = front, + toward the wearer's right / +X), y the height.
## Returns [position, outward normal] in rig space.
func _chest_surf(phi_deg: float, y: float, r_off: float) -> Array:
	var r := 0.30 + r_off
	var phi := deg_to_rad(phi_deg)
	var sp := sin(phi)
	var cp := cos(phi)
	if y > 0.03:
		var dy := y - 0.03
		var rr := sqrt(maxf(r * r - dy * dy, 0.000001))
		var pos := Vector3(rr * sp, y, -rr * cp)
		return [pos, (pos - Vector3(0, 0.03, 0)) / r]
	var pos2 := Vector3(r * sp, y, -r * cp)
	return [pos2, Vector3(sp, 0.0, -cp)]


## A rig-space point's offset from the torso capsule surface, in the
## same metric _chest_surf builds on (sphere around the top-cap
## centre above y = 0.03, cylinder radius below it).
func _surf_off(p: Vector3) -> float:
	if p.y > 0.03:
		return (p - Vector3(0, 0.03, 0)).length() - 0.30
	return Vector2(p.x, p.z).length() - 0.30


## The kimono overlap seam on the chest: the azimuth (degrees) of the
## over panel's free edge at height y. Near the throat it sits almost
## at the centre; it runs diagonally down toward the wearer's right
## (+X) and reaches the obi at +38 degrees — a kimono collar line.
func _seam_phi(y: float) -> float:
	return lerpf(-3.0, 38.0, clampf((0.315 - y) / 0.375, 0.0, 1.0))


## One front panel: a parametric patch on the chest shell. The over
## panel spans from the wearer's-left side to the seam; the under
## panel starts tucked 8 degrees below the seam and runs to the
## wearer's-right side. Rows run from y_top down to y_bot.
func _front_panel_mesh(r_off: float, rows: int, cols: int,
		y_top: float, y_bot: float, over: bool) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,
		_front_panel_arrays(r_off, rows, cols, y_top, y_bot, over, false))
	return mesh


## Surface arrays of a front panel. With flutter, the over panel's
## free side (toward the seam, lower half) lifts off the chest by
## _panel_lift (Issue #42); the lift is never negative, so the panel
## never sinks below its base shell.
func _front_panel_arrays(r_off: float, rows: int, cols: int,
		y_top: float, y_bot: float, over: bool, flutter: bool) -> Array:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in rows + 1:
		var y := lerpf(y_top, y_bot, float(j) / rows)
		var seam := _seam_phi(y)
		var lo := seam - 8.0
		var hi := 56.0
		if over:
			lo = -56.0
			hi = seam
		for i in cols + 1:
			var phi := lerpf(lo, hi, float(i) / cols)
			var off := r_off
			if flutter:
				off += _panel_lift(phi, y)
			var s := _chest_surf(phi, y, off)
			verts.append(s[0])
			normals.append(s[1])
			uvs.append(Vector2(float(i) / cols, float(j) / rows))
	for j in rows:
		for i in cols:
			var a := j * (cols + 1) + i
			var b := a + 1
			var c := a + cols + 1
			var d := c + 1
			idx.append_array([a, b, c, b, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	return arrays


## Kimono flutter (Issue #42). How far the over panel's cloth lifts off
## the chest at (phi, y): zero at the wearer's-left side, the neck and
## the obi tuck, growing toward the seam edge and the lower half — the
## free edge of a kimono. Always >= 0 (the base shell is the floor, so
## nothing sinks into the chest). Slow travelling sines, stronger with
## walking / zero-G; at rest only a faint drift remains.
const PANEL_FLUTTER_AMP := 0.036   # Max lift of the free edge (m). 0 = off.
const PANEL_FLUTTER_REST := 0.45   # Share of the flutter left at rest.
const PANEL_FLOAT_LIFT := 0.020    # Extra lift of the free edge in zero-G.
const PANEL_SHIFT := 0.30          # Sideways slide toward the seam per metre of lift (the hem "turns up").
const RIB_WAVE_GAIN := 3.2         # Collar-strip wave amplitude vs the old one.
const RIB_ROOM := 0.030            # Extra headroom above the panel for the strips.
const PANEL_ROWS := 10
const PANEL_COLS := 12
var _panel_energy := 0.0


## Where the flutter applies: 0 at the wearer's-left side, the neck, and
## the obi tuck (the bottom row returns to 0 so the hem stays tucked
## behind the obi), up to 1 on the free edge in the lower half.
func _panel_lift_weight(phi: float, y: float) -> float:
	var u := clampf((phi + 56.0) / (_seam_phi(y) + 56.0), 0.0, 1.0)
	var vr := clampf((0.315 - y) / 0.375, 0.0, 1.0)
	return smoothstep(0.30, 1.0, u) * smoothstep(0.20, 0.60, vr) * (1.0 - smoothstep(0.86, 1.0, vr))


func _panel_lift(phi: float, y: float) -> float:
	return _panel_lift_w(_panel_lift_weight(phi, y), phi, y)


func _panel_lift_w(w: float, phi: float, y: float) -> float:
	if w <= 0.0:
		return 0.0
	var vr := clampf((0.315 - y) / 0.375, 0.0, 1.0)
	var u := clampf((phi + 56.0) / (_seam_phi(y) + 56.0), 0.0, 1.0)
	var wave := 0.5 + 0.5 * sin(_anim_t * 1.7 - vr * 4.2 + u * 2.4)
	wave += 0.25 * sin(_anim_t * 2.9 - vr * 6.0 + 1.3)
	var lift := PANEL_FLUTTER_AMP * w * (0.35 + 0.65 * clampf(wave, 0.0, 1.5)) * _panel_energy
	lift += PANEL_FLOAT_LIFT * _float_amt * w
	return maxf(lift, 0.0)


var _panel_arrays: Array = []                 # Rest arrays of the over panel.
var _panel_free_idx := PackedInt32Array()     # Vertices that can lift.
var _panel_free_phi := PackedFloat32Array()
var _panel_free_y := PackedFloat32Array()
var _panel_free_w := PackedFloat32Array()


func _update_front_panels() -> void:
	if _front_panel_meshes.size() < 2:
		return
	if _panel_arrays.is_empty():
		_panel_arrays = _front_panel_arrays(0.016, PANEL_ROWS, PANEL_COLS, 0.315, -0.06, true, false)
		for j in PANEL_ROWS + 1:
			var y := lerpf(0.315, -0.06, float(j) / PANEL_ROWS)
			var seam := _seam_phi(y)
			for i in PANEL_COLS + 1:
				var phi := lerpf(-56.0, seam, float(i) / PANEL_COLS)
				var w := _panel_lift_weight(phi, y)
				if w > 0.0:
					_panel_free_idx.append(j * (PANEL_COLS + 1) + i)
					_panel_free_phi.append(phi)
					_panel_free_y.append(y)
					_panel_free_w.append(w)
	_panel_energy = PANEL_FLUTTER_REST + (1.0 - PANEL_FLUTTER_REST) * clampf(_swing + _float_amt, 0.0, 1.0)
	var arrays := _panel_arrays.duplicate()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL].duplicate()
	var n_free := _panel_free_idx.size()
	for k in n_free:
		var phi := _panel_free_phi[k]
		var lift := _panel_lift_w(_panel_free_w[k], phi, _panel_free_y[k])
		# The lifted edge also slides toward the seam, so it reads as turned up.
		var sf := _chest_surf(phi + rad_to_deg(lift * PANEL_SHIFT / 0.30),
			_panel_free_y[k], 0.016 + lift)
		verts[_panel_free_idx[k]] = sf[0]
	# Re-derive the normals of moved vertices from the deformed grid, so the
	# toon shading follows the cloth instead of staying the flat chest shade.
	var stride := PANEL_COLS + 1
	var n_all := verts.size()
	for k in n_free:
		var vi := _panel_free_idx[k]
		var col := vi % stride
		var row := vi / stride
		var vu := verts[vi + (1 if col < PANEL_COLS else 0)] - verts[vi - (1 if col > 0 else 0)]
		var vv := verts[mini(vi + (stride if row < PANEL_ROWS else 0), n_all - 1)] \
			- verts[maxi(vi - (stride if row > 0 else 0), 0)]
		var n := vu.cross(vv)
		if n.length_squared() > 1e-10:
			n = n.normalized()
			if n.dot(normals[vi]) < 0.0:
				n = -n
			normals[vi] = n
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := _front_panel_meshes[1] as ArrayMesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## Kimono front panels （左前）: the wearer's-right panel lies under,
## the wearer's-left panel overlaps it. The over panel rides 0.011
## further out and keeps the torso's indigo; the under panel is a
## clearly darker shade. The radial step plus the shade difference
## makes the diagonal overlap seam read as a real seam. Both panels
## tuck behind the obi at the bottom and into the helmet at the top.
func _build_front_panels() -> void:
	var ai := _flat_toon(Color(0.34, 0.41, 0.58), Color(0.55, 0.70, 1.0), 0.25)
	var ai_dark := _flat_toon(Color(0.25, 0.31, 0.46), Color(0.48, 0.62, 0.92), 0.22)
	var under := MeshInstance3D.new()
	under.mesh = _front_panel_mesh(0.005, 10, 10, 0.315, -0.06, false)
	under.material_override = ai_dark
	under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rig.add_child(under)
	_front_panel_meshes.append(under.mesh)
	var over := MeshInstance3D.new()
	over.mesh = _front_panel_mesh(0.016, 10, 12, 0.315, -0.06, true)
	over.material_override = ai
	over.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rig.add_child(over)
	_front_panel_meshes.append(over.mesh)


## The collar-cloth texture (96x256): kinari cream with a soft
## lengthwise shading toward the tip, thin indigo edge lines (the
## hagoromo's edge treatment, in the suit's indigo) and faint
## cross-stripes. Image y runs root (neck) to tip, matching the
## strips' v = 0..1.
func _draw_ribbon() -> Image:
	var img := Image.create(96, 256, false, Image.FORMAT_RGBA8)
	var root_c := Color(0.87, 0.82, 0.71)
	var tip_c := Color(0.79, 0.73, 0.61)
	var edge := Color(0.34, 0.41, 0.58)
	for y in 256:
		var t := float(y) / 255.0
		var c := root_c.lerp(tip_c, t)
		var ph := fmod(float(y) * 0.045, 1.0)
		if ph < 0.14:
			c = c.lerp(Color(0.93, 0.89, 0.77), 0.08 * (1.0 - ph / 0.14))
		for x in 96:
			var cc := c
			if x < 3 or x > 92:
				cc = edge
			img.set_pixel(x, y, cc)
	return img


func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


## Catmull-Rom resample of a control path given as Vector3s of
## (phi degrees, y, surface offset) into segments+1 points.
func _resample_path(ctrl: Array, segments: int) -> Array:
	var pts: Array = []
	var n := ctrl.size()
	for j in segments + 1:
		var t := float(j) / segments * float(n - 1)
		var k := mini(int(t), n - 2)
		var f := t - float(k)
		var p0: Vector3 = ctrl[maxi(k - 1, 0)]
		var p1: Vector3 = ctrl[k]
		var p2: Vector3 = ctrl[k + 1]
		var p3: Vector3 = ctrl[mini(k + 2, n - 1)]
		pts.append(_catmull(p0, p1, p2, p3, f))
	return pts


## One collar strip: resample its control path, precompute its width
## profile (full at the collar, tapering at the free/tucked tip), and
## register its (initially empty) ArrayMesh for the per-frame rebuild.
## floor_a/floor_b bound the strip's surface offset from below (the
## panel it rides on + clearance, at the root / at the tip), ceil_b
## bounds it from above at the tip (the panel it must stay tucked
## under), tip_t0 is where the tip bounds start blending in, and
## ceil_head is how much headroom the ceiling still grants before
## the blend (it closes cubically, so the dive into the tuck bites
## over the last rows instead of only at the final one). The
## per-frame update clamps into these bounds, so the wave and the
## lag can ripple the cloth but never sink it through the chest or
## pop a tucked tip back out.
func _make_ribbon(ctrl: Array, phase: float, mat: Material, wide: float,
		floor_a: float, floor_b: float, ceil_b: float, tip_t0: float,
		ceil_head: float) -> void:
	var pts := _resample_path(ctrl, RIB_SEGMENTS)
	var widths := PackedFloat32Array()
	for j in pts.size():
		var t := float(j) / (pts.size() - 1)
		var w := wide * lerpf(0.82, 1.0, smoothstep(0.0, 0.25, t))
		w *= lerpf(1.0, 0.42, smoothstep(0.78, 1.0, t))
		widths.append(w)
	var mesh := ArrayMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1.5, -1.5, -1.5), Vector3(3, 3, 3))
	_rig.add_child(mi)
	_ribbon_meshes.append(mesh)
	_ribbon_paths.append({"pts": pts, "widths": widths, "phase": phase,
		"floor_a": floor_a, "floor_b": floor_b, "ceil_b": ceil_b,
		"tip_t0": tip_t0, "ceil_head": ceil_head,
		"rides_over": floor_a > 0.01})


## The cream collar band as cloth: two segmented strips in the
## hagoromo's language — same toon material family, procedural cloth
## texture, rebuilt every frame with a travelling sine wave and a
## velocity lag (see _update_front_ribbons), so the band reads as
## fabric lying on the chest instead of a rigid strap. The main strip
## runs from the left of the neck down to the throat and then
## diagonally along the overlap seam to the obi — the path a kimono
## collar band actually takes. The short sub strip forms the other
## leg of the neck V; its tip dives under the over panel at the
## throat (its surface offset ends below the over panel's).
func _build_front_ribbons() -> void:
	var rib_mat := ShaderMaterial.new()
	rib_mat.shader = ToonShader
	var flat_n := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	flat_n.fill(Color(0.5, 0.5, 1.0))
	rib_mat.set_shader_parameter("albedo_tex", ImageTexture.create_from_image(_draw_ribbon()))
	rib_mat.set_shader_parameter("normal_tex", ImageTexture.create_from_image(flat_n))
	rib_mat.set_shader_parameter("use_texture", true)
	rib_mat.set_shader_parameter("use_triplanar", false)
	rib_mat.set_shader_parameter("tex_scale", 1.0)
	rib_mat.set_shader_parameter("tint", Color.WHITE)
	rib_mat.set_shader_parameter("rim_color", Vector3(0.9, 0.85, 0.7))
	rib_mat.set_shader_parameter("rim_strength", 0.30)
	# Control paths in (phi deg, y, surface offset) space.
	var main_ctrl: Array = [
		Vector3(-21.0, 0.312, 0.0200),
		Vector3(-16.5, 0.288, 0.0200),
		Vector3(-9.0, 0.262, 0.0202),
		Vector3(-2.5, 0.238, 0.0205),
	]
	for y in [0.20, 0.15, 0.10, 0.05, 0.0]:
		main_ctrl.append(Vector3(_seam_phi(y) - 6.5, y, 0.0195))
	main_ctrl.append(Vector3(_seam_phi(-0.03) - 6.0, -0.03, 0.0185))
	main_ctrl.append(Vector3(_seam_phi(-0.055) - 5.0, -0.055, 0.0155))
	# Main strip rides the over panel (offset 0.016): floor is the
	# panel + 0.0025 clearance, easing down at the tip, where a
	# ceiling just under the panel keeps the tuck tucked.
	_make_ribbon(main_ctrl, 0.0, rib_mat, 0.062, 0.0185, 0.0138, 0.0155, 0.82, 0.030)
	var sub_ctrl: Array = [
		Vector3(21.0, 0.312, 0.0105),
		Vector3(14.0, 0.282, 0.0105),
		Vector3(7.0, 0.258, 0.0115),
		Vector3(3.2, 0.244, 0.0135),
	]
	# Sub strip rides the under panel (offset 0.005); its tip ends
	# under the over panel, so it gets the same tip ceiling, with
	# less headroom (it is a short, mostly flat band).
	_make_ribbon(sub_ctrl, 1.9, rib_mat, 0.056, 0.0075, 0.0075, 0.0155, 0.70, 0.012)


## Rebuild both collar strips for this frame. Base points lie on the
## chest shell; a travelling sine lifts them off the surface (more
## toward the free ends), zero-G lets the ends float up, and a
## smoothed velocity lag drags the cloth behind the body's motion.
## Two constraints keep the cloth honest (review, PR #22): the total
## surface offset (base + lift) is clamped into the strip's
## [floor, ceiling] bounds, so a wave trough rests ON the panel
## instead of sinking through it and a tucked tip stays tucked; and
## the lag is projected onto the shell's tangent plane, so it slides
## the band along the chest instead of pushing it in. All smoothing
## is exponential — frame-rate independent, like the hagoromo.
func _update_front_ribbons(delta: float) -> void:
	if _ribbon_meshes.size() < 2:
		return
	var local_vel := _view_basis.inverse() * velocity
	var lag_target := -local_vel * 0.006
	if lag_target.length() > 0.022:
		lag_target = lag_target.normalized() * 0.022
	_ribbon_lag = _ribbon_lag.lerp(lag_target, 1.0 - exp(-5.0 * delta))
	var energy := Skirt.ribbon_energy(_swing, _float_amt)
	for si in _ribbon_meshes.size():
		var data: Dictionary = _ribbon_paths[si]
		var pts: Array = data["pts"]
		var widths: PackedFloat32Array = data["widths"]
		var phase: float = data["phase"]
		var count := pts.size()
		var centres: Array[Vector3] = []
		centres.resize(count)
		for j in count:
			var t := float(j) / float(count - 1)
			var cp: Vector3 = pts[j]
			var lift := Skirt.ribbon_lift(_anim_t, t, phase, energy) * RIB_WAVE_GAIN
			lift += _float_amt * 0.011 * t * t * t
			var tip_mix := smoothstep(float(data["tip_t0"]), 1.0, t)
			# The strips ride the over panel, so they rise with its flutter
			# (floor and ceiling alike: the tuck stays tucked).
			var pl := _panel_lift(cp.x, cp.y) if data["rides_over"] else 0.0
			var floor_off := lerpf(float(data["floor_a"]), float(data["floor_b"]), tip_mix) + pl
			var ceil_off := float(data["ceil_b"]) + pl \
				+ pow(1.0 - tip_mix, 3.0) * (float(data["ceil_head"]) + RIB_ROOM)
			var eff_off := clampf(cp.z + lift, floor_off, ceil_off)
			var s := _chest_surf(cp.x, cp.y, eff_off)
			var pos: Vector3 = s[0]
			var nrm: Vector3 = s[1]
			var lag_tan := _ribbon_lag - nrm * _ribbon_lag.dot(nrm)
			pos += lag_tan * (t * t)
			# Tangent-plane geometry: sliding along the plane slightly
			# inflates the radial offset. Pull the point back onto the
			# clamped shell if the lag pushed it past the ceiling.
			var off_now := _surf_off(pos)
			if off_now > ceil_off:
				pos -= nrm * (off_now - ceil_off)
			centres[j] = pos
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var idx := PackedInt32Array()
		for j in count:
			var t := float(j) / float(count - 1)
			var tanv: Vector3
			if j == 0:
				tanv = centres[1] - centres[0]
			elif j == count - 1:
				tanv = centres[j] - centres[j - 1]
			else:
				tanv = centres[j + 1] - centres[j - 1]
			var cp2: Vector3 = pts[j]
			var nrm2: Vector3 = _chest_surf(cp2.x, cp2.y, cp2.z)[1]
			var wdir := nrm2.cross(tanv)
			if wdir.length() < 0.001:
				wdir = Vector3.RIGHT
			wdir = wdir.normalized()
			var hw := widths[j] * 0.5
			verts.append(centres[j] - wdir * hw)
			verts.append(centres[j] + wdir * hw)
			normals.append(nrm2)
			normals.append(nrm2)
			uvs.append(Vector2(0.0, t))
			uvs.append(Vector2(1.0, t))
		for j in count - 1:
			var a := j * 2
			idx.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = idx
		var mesh := _ribbon_meshes[si] as ArrayMesh
		mesh.clear_surfaces()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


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
	_face_mat.vertex_color_use_as_albedo = true
	_face_mat.render_priority = 1
	_face_patch = MeshInstance3D.new()
	_face_patch.mesh = _make_face_patch_mesh()
	_face_patch.material_override = _face_mat
	_face_patch.position = FACE_CENTER
	_rig.add_child(_face_patch)

	# Blink lid overlay: the same patch a hair further out (priority 2),
	# carrying a per-variant skin wash + closed-eye arcs over the eye
	# band. Hidden except during a blink.
	_lid_mat = StandardMaterial3D.new()
	_lid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_lid_mat.vertex_color_use_as_albedo = true
	_lid_mat.render_priority = 2
	_lid = MeshInstance3D.new()
	_lid.mesh = _make_face_patch_mesh(0.2155)
	_lid.material_override = _lid_mat
	_lid.position = FACE_CENTER
	_lid.visible = false
	_rig.add_child(_lid)

	# Black circular mask frame over the face (see _build_mask).
	_build_mask()

	_build_face_variants()
	set_face_variant(0)


## The black mask frame: an opaque spherical annulus centred on
## FACE_CENTER, its hole axis tilted to the face's centre (elevation
## +13 deg). The hole (angular radius ~45 deg) frames the face; the
## disc runs out to 83 deg, where its rim dives into the helmet
## shell, so the composition reads helmet -> black circular frame
## -> face through the round hole. A short lip steps back from the
## hole's edge so the opening has a finished thickness. The frame
## covers the dark socket everywhere around the face — the old "face
## floating in the bubble, socket diamonds peeking at the jaw sides"
## read is gone. The transparent visor still floats over it.
##
## Chin framing (Phase 2.5): the Issue #2 framing let the whole
## face show, bangs to chin — but a real mask opening should cut
## the face off before the jaw: the chin line of the illustration
## was visible inside the hole, which reads wrong. So the hole's
## edge now dips inward around its bottom (polar radius 44.3 ->
## 39.5 deg at the bottom centre, blended by the direction's
## downward component) and each face variant is pitched a few
## degrees on its patch (see "pitch_down" in _build_face_variants),
## tuned from the measured textures: every variant's jaw outline
## lands at least ~2 deg behind the frame all along the bottom,
## while every mouth stays at least ~2.5 deg inside the opening.
## How far the mask hole's lower edge pulls in at the bottom centre
## (deg of polar angle), hiding the jaw line behind the frame.
const MASK_LIP_DEG := 4.8


func _build_mask() -> void:
	var mask_mat := _flat_toon(Color(0.03, 0.035, 0.05), Color(0.5, 0.62, 0.85), 0.55)
	_mask_mi = MeshInstance3D.new()
	_mask_mi.mesh = _make_mask_mesh()
	_mask_mi.material_override = mask_mat
	_mask_mi.position = FACE_CENTER
	_mask_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rig.add_child(_mask_mi)


func _make_mask_mesh() -> ArrayMesh:
	var axis := Vector3(0.0, sin(deg_to_rad(13.0)), -cos(deg_to_rad(13.0)))
	var u := Vector3.RIGHT
	var v := axis.cross(u).normalized()
	# (polar angle deg from the hole axis, shell radius): a short lip
	# stepping back from the hole's edge first, then the disc running
	# outward, its rim radius easing back so it tucks into the shell.
	var rings: Array = [
		[44.3, 0.2185], [45.2, 0.2215], [54.0, 0.2215],
		[64.0, 0.2210], [74.0, 0.2195], [83.0, 0.2160],
	]
	var segs := 40
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in rings.size():
		var r := float(rings[j][1])
		for i in segs + 1:
			var ph := TAU * float(i) / segs
			# Chin lip: v points down-forward, so sin(ph) is the ring
			# direction's downward component. Around the bottom of the
			# hole the two edge rings pull in by up to MASK_LIP_DEG,
			# raising the frame's lower edge over the jaw line; the
			# outer rings keep their base angles, so the frame simply
			# reads thicker across its chin, like a mask's chin guard.
			var lip := smoothstep(0.64, 0.94, sin(ph)) * MASK_LIP_DEG
			var ang := float(rings[j][0])
			if j == 0:
				ang -= lip
			elif j == 1:
				ang = float(rings[0][0]) - lip + 0.9  # The step-back ring dips with the edge.
			var th := deg_to_rad(ang)
			var dir: Vector3 = axis * cos(th) + (u * cos(ph) + v * sin(ph)) * sin(th)
			verts.append(dir * r)
			normals.append(dir)
			uvs.append(Vector2(float(i) / segs, float(j) / float(rings.size() - 1)))
	for j in rings.size() - 1:
		for i in segs:
			var a := j * (segs + 1) + i
			var b := a + 1
			var c := a + segs + 1
			var d := c + 1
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


## Curved patch matching the head sphere (radius 0.2135 around
## FACE_CENTER), spanning the front of the face. UVs map the drawn
## face texture: u across the azimuth (-60..60 deg), v up the
## elevation (-34..64 deg). Issue #2: the span was widened and
## shifted up (from -50..50 / -36..40) and the face textures
## re-cropped per variant, so the illustrated face fills the
## visor's dark round window instead of floating small in its
## middle: the bangs sit just under the shell rim. (Phase 2.5:
## the chin end of the span is deliberately covered by the mask
## frame's raised lower lip — see _build_mask and "pitch_down".)
## The patch corners reach past the rim and are clipped by the
## shell, which is intended: only hair lives out there.
func _make_face_patch_mesh(radius := 0.2135) -> ArrayMesh:
	var az_steps := 14
	var el_steps := 10
	var az0 := deg_to_rad(-60.0)
	var az1 := deg_to_rad(60.0)
	var el0 := deg_to_rad(-34.0)
	var el1 := deg_to_rad(64.0)
	var r := radius
	# Soft contact shadow under the visor rim. Bake it into both the
	# illustration and its blink overlay, with no per-frame work.
	var rim_axis := Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(13.0))
	var colors := PackedColorArray()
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
			var shade := smoothstep(28.0, 46.0, rad_to_deg(dir.angle_to(rim_axis)))
			colors.append(Color.WHITE.lerp(Color(0.64, 0.67, 0.76), shade))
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
	arrays[Mesh.ARRAY_COLOR] = colors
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
## measured on the generated art and re-mapped into the Issue #2
## re-cropped canvas (girl/monster textures were cropped to a square
## window around the face; boy keeps his full canvas — in all three
## the bangs->chin span now sits at ~80-89% of the canvas height.
## lid_scale = 1/crop-side keeps the blink wash sized to the eyes).
##
## pitch_down (Phase 2.5) pitches the patch (and the lid with it)
## around FACE_CENTER, moving the painted face down on its sphere
## by that many degrees (negative = up). It is tuned per variant
## from the measured jaw / mouth rows of each texture (canvas
## fraction t -> patch elevation -34 + 98 * (1 - t) deg; angular
## distance measured from the mask hole axis at +13 deg):
##   boy:     chin t=0.926 (dist 39.7), mouth t=0.816 (29.0)
##   girl:    chin t=0.910 (dist 38.2), mouth t=0.838 (31.1)
##   monster: chin t=0.998 (dist 46.8), mouth t=0.914 (38.6)
## Boy and girl pitch down so their chins sink behind the frame's
## raised lower lip (edge at 39.5 deg at the bottom centre);
## monster's face is cropped larger — its chin is already covered
## but its mouth rides low, so it pitches up to keep the mouth
## comfortably inside the opening.
const FACE_FILES := ["res://faces/face_boy.png", "res://faces/face_girl.png", "res://faces/face_monster.png"]


func _build_face_variants() -> void:
	_face_variants = [
		{  # 0: boy — dark brown hair/eyes, gentle smile.
			"skin": Color(1.0, 0.87, 0.74), "hair": Color(0.16, 0.11, 0.08),
			"locks": false, "horns": false,
			"eye_l": Vector2(0.352, 0.650), "eye_r": Vector2(0.660, 0.650),
			"lid_scale": 1.0, "pitch_down": 3.0,
		},
		{  # 1: girl — chestnut hair, lashes, open smile, side locks.
			"skin": Color(1.0, 0.88, 0.76), "hair": Color(0.48, 0.27, 0.14),
			"locks": true, "horns": false,
			"eye_l": Vector2(0.333, 0.624), "eye_r": Vector2(0.680, 0.624),
			"lid_scale": 1.111, "pitch_down": 3.5,
		},
		{  # 2: monster — mint skin, teal hair, purple eyes, horns.
			"skin": Color(0.66, 0.95, 0.80), "hair": Color(0.24, 0.62, 0.57),
			"locks": false, "horns": true,
			"eye_l": Vector2(0.309, 0.722), "eye_r": Vector2(0.691, 0.722),
			"lid_scale": 1.151, "pitch_down": -2.0,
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
	# Per-variant pitch on the shared sphere (Phase 2.5): rotating
	# the patch and lid nodes around FACE_CENTER slides the painted
	# face up/down without leaving the head sphere. Positive
	# pitch_down lowers the face (rotation.x raises elevation, so
	# the sign flips). The lid rotates identically, so the blink
	# wash stays registered on the eyes.
	var pitch := deg_to_rad(-float(v.get("pitch_down", 0.0)))
	_face_patch.rotation = Vector3(pitch, 0.0, 0.0)
	_lid.rotation = Vector3(pitch, 0.0, 0.0)
	_locks.visible = bool(v["locks"])
	_horns.visible = bool(v["horns"])


func _set_eyes_closed(closed: bool) -> void:
	if closed == _eyes_closed or _face_variants.is_empty():
		return
	_eyes_closed = closed  # The lid wash fades toward it (see _update_lid).


func _update_lid(delta: float) -> void:
	_lid_a = move_toward(_lid_a, 1.0 if _eyes_closed else 0.0, delta / BLINK_FADE)
	_lid.visible = _lid_a > 0.001
	_lid_mat.albedo_color.a = _lid_a


## Dip to dark, run `mid` while fully dark, fade back. Returns false (and
## does nothing) if a dip is already running.
func _dip(mid: Callable) -> bool:
	if instant_transitions or _dip_rect == null:
		mid.call()
		return true
	if _dip_tween != null and _dip_tween.is_running():
		return false
	if _veil_tween != null:
		_veil_tween.kill()
	_dip_tween = create_tween()
	_dip_tween.tween_property(_dip_rect, "modulate:a", 1.0, DIP_OUT) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_dip_tween.tween_callback(mid)
	_dip_tween.tween_interval(DIP_HOLD)
	_dip_tween.tween_property(_dip_rect, "modulate:a", 0.0, DIP_IN) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	return true


## Run `mid` behind a dip now, or (if one is running) remember it as the
## single pending action, replacing any older one, and run it afterwards.
func _dip_or_queue(mid: Callable) -> void:
	if not _dip(mid):
		_queued_action = mid


## The shift itself is instant (move, ray, gas); only this soft, brief dimming
## masks the camera cut. Skipped while a view/face dip already covers the screen.
func _shift_veil() -> void:
	if instant_transitions or _dip_rect == null or _dip_busy():
		return
	if _veil_tween != null:
		_veil_tween.kill()
	_dip_rect.modulate.a = SHIFT_VEIL_ALPHA
	_veil_tween = create_tween()
	_veil_tween.tween_property(_dip_rect, "modulate:a", 0.0, SHIFT_VEIL_TIME) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _dip_busy() -> bool:
	return _dip_tween != null and _dip_tween.is_running()


func _toggle_view() -> void:
	_fps = not _fps
	_body.visible = not _fps
	if _body.visible:
		_skirt.update(_anim_t, _swing, _float_amt, _ribbon_lag)  # Fresh shape on re-show.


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


func _closed_eye(img: Image, cx: int, cy: int, col: Color, half_w := 13.0) -> void:
	# A relaxed downward-bulging line.
	var hw := int(round(half_w))
	for x in range(cx - hw, cx + hw + 1):
		var t := float(x - cx) / half_w
		var y := cy + int(5.0 * half_w / 13.0 * (1.0 - t * t))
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
	# Issue #2: the re-crop zoomed the face inside the canvas, so the
	# wash ellipses and closed-eye arcs scale with the same factor or
	# they would shrink relative to the (now larger) eyes.
	var ls: float = v.get("lid_scale", 1.0)
	var mid_y := int((el.y + er.y) * 0.5 * 256.0)
	# One wide wash covering both eyes and their highlights.
	_fill_ellipse(img, 128, mid_y, int(100 * ls), int(34 * ls), wash)
	# A second, tighter wash per eye for full coverage of the iris.
	_fill_ellipse(img, int(el.x * 256.0), int(el.y * 256.0), int(34 * ls), int(30 * ls), wash)
	_fill_ellipse(img, int(er.x * 256.0), int(er.y * 256.0), int(34 * ls), int(30 * ls), wash)
	_closed_eye(img, int(el.x * 256.0), int(el.y * 256.0), Color(0.10, 0.06, 0.05), 13.0 * ls)
	_closed_eye(img, int(er.x * 256.0), int(er.y * 256.0), Color(0.10, 0.06, 0.05), 13.0 * ls)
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
		var target_e := 0.25 + _dash_flash * 2.0
		if not in_gravity:
			target_e = 0.8 + clampf(velocity.length() / SPEED_DRIFT, 0.0, 1.0) * 2.4 + _dash_flash * 1.5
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
	_update_lid(delta)

	# Tennyo robe (Phase 2.1): furisode sleeve pendulums and the
	# hagoromo ribbon strips follow the body's motion.
	# (Skipped while the body is hidden in FPS: they rebuild meshes every
	# frame and nothing can see them.)
	if _body.visible:
		_update_sleeves(delta)
		_update_hagoromo(delta)
		# Collar cloth (this pass): the kimono front's cream band ripples
		# gently on the chest, in the same cloth language.
		_update_front_panels()
		_update_front_ribbons(delta)
		_skirt.update(_anim_t, _swing, _float_amt, _ribbon_lag)


func _unhandled_input(event: InputEvent) -> void:
	if Settings.ui_open:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		var k := _ui_px()
		_apply_look(mm.relative.x * k, mm.relative.y * k)
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			if k.keycode == KEY_V:
				_dip_or_queue(_toggle_view)
			elif k.keycode == KEY_X:
				_dip_or_queue(func() -> void: set_face_variant(_face_idx + 1))
			elif k.keycode == KEY_SHIFT:
				perform_dash()
			elif k.keycode == KEY_Q:
				perform_shift()
			elif k.keycode == KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			if mb.button_index == MOUSE_BUTTON_RIGHT:
				perform_shift()
	elif event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.pressed:
			if jb.button_index == JOY_BUTTON_LEFT_SHOULDER:
				perform_dash()
			elif jb.button_index == JOY_BUTTON_RIGHT_SHOULDER:
				perform_shift()


## Touch controls (Issue #1): no on-screen buttons — the screen is
## two invisible zones. Left half: the first touch is a floating move
## stick (drag = stick). Right half: drag = camera. Two or more
## fingers swiping downward on a half fire that hand's tool. The
## split is by viewport fraction, so portrait works identically.
func _input(event: InputEvent) -> void:
	if Settings.ui_open:
		# The settings popup owns input: drop any in-flight touch gesture.
		_touches.clear()
		_touch_move_id = -1
		_touch_move = Vector2.ZERO
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		var half := "left" if t.position.x < get_viewport().get_visible_rect().size.x * 0.5 else "right"
		if t.pressed:
			_touches[t.index] = {"pos": t.position, "half": half}
			if half == "left" and _touch_move_id == -1:
				_touch_move_id = t.index
				_touch_move_origin = t.position
				_touch_move = Vector2.ZERO
			if _half_touch_count(half) == 2:
				# A fresh two-finger gesture arms a new swipe (and the
				# move stick freezes while it is being made).
				_swipe_start_y[half] = _half_centroid_y(half)
				_swipe_fired[half] = false
				if half == "left":
					_touch_move = Vector2.ZERO
		else:
			# The gesture's half is the one recorded at PRESS time —
			# the release position may have drifted across the midline.
			var rec: Dictionary = _touches.get(t.index, {})
			var rhalf := String(rec.get("half", half))
			_touches.erase(t.index)
			if t.index == _touch_move_id:
				_touch_move_id = -1
				_touch_move = Vector2.ZERO
			elif rhalf == "left" and _touch_move_id >= 0 and _touches.has(_touch_move_id):
				# The stick finger survives a lifted second LEFT finger:
				# re-origin it where it is now, so the stick doesn't
				# jump against its stale press point. A right-half
				# (look) finger lifting must not touch the left stick.
				_touch_move_origin = (_touches[_touch_move_id] as Dictionary)["pos"]
				_touch_move = Vector2.ZERO
			if _half_touch_count(rhalf) < 2:
				_swipe_start_y[rhalf] = -1.0
				_swipe_fired[rhalf] = false
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if not _touches.has(d.index):
			return
		var rec: Dictionary = _touches[d.index]
		rec["pos"] = d.position
		_touches[d.index] = rec
		var half: String = rec["half"]
		if _half_touch_count(half) >= 2:
			# Multi-finger gesture on this half: only the tool swipe is
			# tracked; stick/look stay frozen so the camera never jumps
			# while a tool is being fired.
			if not _swipe_fired[half] and float(_swipe_start_y[half]) >= 0.0:
				if (_half_centroid_y(half) - float(_swipe_start_y[half])) * _ui_px() > TOOL_SWIPE_PX:
					_swipe_fired[half] = true
					_use_tool(half)
			return
		if d.index == _touch_move_id:
			var off := (d.position - _touch_move_origin) * _ui_px() / 90.0
			_touch_move = off.limit_length(1.0)
		elif half == "right":
			var k := 2.2 * _ui_px()
			_apply_look(d.relative.x * k, d.relative.y * k)


## Physical pixels per UI unit (the window content scale factor, main.gd
## "UI scale"). Input positions and deltas arrive in UI units; the touch and
## mouse-look feel is tuned in physical pixels, so gesture maths multiplies
## by this to stay unchanged at any scale.
func _ui_px() -> float:
	return get_window().content_scale_factor


func _half_touch_count(half: String) -> int:
	var n := 0
	for idx in _touches:
		if String((_touches[idx] as Dictionary)["half"]) == half:
			n += 1
	return n


func _half_centroid_y(half: String) -> float:
	var sum := 0.0
	var n := 0
	for idx in _touches:
		var rec: Dictionary = _touches[idx]
		if String(rec["half"]) == half:
			sum += (rec["pos"] as Vector2).y
			n += 1
	return sum / maxf(float(n), 1.0)


## Fire one hand's tool. The tools themselves arrive with Issue #9;
## for now this is the agreed stub: a signal the HUD (and later the
## ring command) listens to.
func _use_tool(hand: String) -> void:
	tool_use_count += 1
	last_tool_hand = hand
	tool_used.emit(hand)


## Dev/test hook: force the move-input vector (used by the harness).
func set_input_override(v: Vector3, on: bool) -> void:
	_input_override = v
	_input_override_on = on


func _apply_look(dx: float, dy: float) -> void:
	if Settings.ui_open:
		return
	var inv := Settings.look_sign()
	dx *= inv.x
	dy *= inv.y
	var sens := 0.0025
	if _facet_active:
		# Ground mode: look is pure yaw/pitch inside the facet frame —
		# the horizon is the facet plane and can never roll.
		_yaw -= dx * sens
		_pitch = clampf(_pitch - dy * sens, -1.45, 1.45)
		return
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


## An orthonormal basis with the given up, its forward taken from
## the given world forward reference (falling back to the previous
## basis when the reference is degenerate).
func _basis_with_up(up: Vector3, fwd_ref: Vector3, prev: Basis) -> Basis:
	var back := -(fwd_ref - up * fwd_ref.dot(up))
	if back.length() < 0.01:
		back = -(prev.z - up * prev.z.dot(up))
	if back.length() < 0.01:
		back = up.cross(Vector3.RIGHT)
	if back.length() < 0.01:
		back = up.cross(Vector3.BACK)
	back = back.normalized()
	var right := up.cross(back).normalized()
	return Basis(right, up, back)


## Build the facet basis from _facet_up, with the facet's forward
## taken from the given world forward reference (the direction the
## avatar faces when the ground is generated).
func _build_facet_basis(fwd_ref: Vector3) -> void:
	_facet_basis = _basis_with_up(_facet_up, fwd_ref, _facet_basis)


## Derive _yaw/_pitch so the current view keeps pointing along the
## given world forward, expressed in the facet frame.
func _derive_yaw_pitch(fwd_world: Vector3) -> void:
	var l := (_facet_basis.inverse() * fwd_world.normalized()).normalized()
	_pitch = clampf(asin(clampf(l.y, -1.0, 1.0)), -1.45, 1.45)
	_yaw = atan2(-l.x, -l.z)


## A new transparent ground is generated: its up is the surface
## normal here, its forward is where the avatar currently faces.
func _enter_facet() -> void:
	# Issue #34: start from the horizon the view already has (in drift it
	# is the stale _smooth_up) and let the eased re-base swing it to the
	# surface normal, instead of popping the horizon (measured 160 rad/s).
	_facet_up = _smooth_up.normalized() if _smooth_up.length() > 0.5 else gravity_up
	_build_facet_basis(-_view_basis.z)
	_derive_yaw_pitch(-_view_basis.z)
	_facet_active = true
	_cam_gin_t = 0.0
	_cam_gin_started = false
	_cam_gin_from = _cam_want_prev
	_facet_rebasing = false


## Facet upkeep: while the facet up and the true surface normal stay
## within FACET_REBASE_ANGLE the ground — and therefore the camera —
## does not move at all. Past that, a new ground is eased in: the up
## rotates toward the surface normal at a capped rate while the view
## direction is preserved, so only the horizon re-levels, gently.
func _update_facet(delta: float) -> void:
	var ang := _facet_up.angle_to(gravity_up)
	if not _facet_rebasing and ang <= FACET_REBASE_ANGLE:
		return
	if not _facet_rebasing:
		_facet_ease_t = 0.0
	_facet_rebasing = true
	_facet_ease_t += delta
	# The view direction to preserve is the CURRENT one — rebuilt
	# from _yaw/_pitch against the old facet basis, so look input
	# accumulated since the last basis rebuild is not thrown away
	# (it lives only in _yaw/_pitch until the next rebuild).
	var fwd := -(_facet_basis * Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)).z
	# Near-vertical looks magnify horizon twist, so slow the re-base there.
	var rate := minf(FACET_REBASE_RATE * smoothstep(0.0, 1.0, _facet_ease_t / FACET_EASE_TIME)
		* maxf(cos(_pitch), 0.15), ang * FACET_STOP_GAIN)
	_facet_up = _rotate_toward(_facet_up, gravity_up, rate * delta)
	_build_facet_basis(fwd)
	_derive_yaw_pitch(fwd)
	if _facet_up.angle_to(gravity_up) < FACET_SETTLE_ANGLE:
		_facet_rebasing = false


## Dash: a short sole-thruster burst in the current move direction
## (or straight ahead when no direction is held). Free, short
## cooldown. Returns false when still cooling down.
func perform_dash() -> bool:
	if dash_cooldown_left > 0.0:
		return false
	var dir := _dash_direction()
	if dir.length() < 0.01:
		return false
	if in_gravity:
		_dash_dir = dir
		_dash_time = DASH_TIME
	else:
		velocity += dir * DASH_IMPULSE
	dash_cooldown_left = DASH_COOLDOWN
	_dash_flash = 1.0
	return true


func _dash_direction() -> Vector3:
	var wish := _view_basis * _input_dir()
	if in_gravity:
		wish -= gravity_up * wish.dot(gravity_up)
		if wish.length() < 0.1:
			var fwd := -_view_basis.z
			wish = fwd - gravity_up * fwd.dot(gravity_up)
	else:
		if wish.length() < 0.1:
			wish = -_view_basis.z
	if wish.length() < 0.01:
		return Vector3.ZERO
	return wish.normalized()


## Uchumushi-field shift: hook the field of 宇虫 and move instantly
## to the camera's aim point — a point in empty space is fine, no
## wall needed. Paid in potato gas (SHIFT_GAS_COST from the home
## rock). The teleport itself runs in _physics_process (the ray query
## needs the physics space), so this only books the shift; it returns
## false when cooling down or out of gas.
func perform_shift() -> bool:
	if shift_cooldown_left > 0.0 or _shift_pending:
		return false
	if asteroid == null or float(asteroid.get("gas")) < SHIFT_GAS_COST:
		return false
	if _dip_busy():
		_queued_action = Callable(self, "perform_shift")  # Runs right after the dip.
		return false
	_shift_pending = true
	return true


func _execute_shift() -> void:
	_shift_pending = false
	# Recheck the fare at execution time: a same-frame gas burn (G)
	# must not drive the store negative — abort free of charge.
	if asteroid == null or float(asteroid.get("gas")) < SHIFT_GAS_COST:
		return
	var from := _cam.global_position
	var dir := -_cam.global_transform.basis.z.normalized()
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * SHIFT_RANGE)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target := from + dir * SHIFT_RANGE
	if not hit.is_empty():
		target = (hit["position"] as Vector3) - dir * 0.9  # Stop short of the surface.
	# Validate the destination: the capsule must fit there. A
	# near-tangential stop-short (or a camera that dipped inside the
	# shell and aimed from within) can leave the target intersecting
	# the rock — back off along the ray until the capsule is free,
	# and abort (no charge, no cooldown) if nowhere fits.
	var space := get_world_3d().direct_space_state
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = _capsule_shape
	sq.exclude = [get_rid()]
	sq.margin = 0.04
	var found := false
	for step in 13:
		var cand := target - dir * (0.3 * float(step))
		if step > 0 and cand.distance_to(global_position) < 0.5:
			break
		sq.transform = Transform3D(global_transform.basis, cand)
		if space.intersect_shape(sq, 4).is_empty():
			target = cand
			found = true
			break
	if not found:
		return
	var start := global_position
	asteroid.set("gas", float(asteroid.get("gas")) - SHIFT_GAS_COST)
	global_position = target
	velocity = Vector3.ZERO
	_cam_gin_t = 99.0
	_cam_ready_prev = false
	_cam_ready = false  # A shift is a teleport: the camera cuts with it instead of chasing 12 m.
	_dash_time = 0.0  # A shift must not resume a pre-shift ground dash.
	_dash_dir = Vector3.ZERO
	shift_cooldown_left = SHIFT_COOLDOWN
	shift_count += 1
	if uchumushi != null:
		uchumushi.call("react_shift", start, target)
	_spawn_streak(start, target)
	_shift_veil()


## A brief additive streak along the shift path — the visible trace
## of the 宇虫 field being hooked. One thin box, eased in and out (Issue #50).
func _spawn_streak(a: Vector3, b: Vector3) -> void:
	var len := a.distance_to(b)
	if len < 0.5:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_color = Color(0.55, 0.95, 1.0, 0.0)  # Starts invisible; _update_streaks fades it in.
	var box := BoxMesh.new()
	box.size = Vector3(0.035, 0.035, 1.0)
	var mi := MeshInstance3D.new()
	mi.top_level = true
	mi.mesh = box
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var sdir := (b - a) / len
	var up_ref := _smooth_up
	if absf(sdir.dot(up_ref)) > 0.99:
		up_ref = Vector3.RIGHT if absf(sdir.x) < 0.9 else Vector3.BACK
	mi.global_transform = Transform3D(Basis.looking_at(sdir, up_ref), (a + b) * 0.5)
	mi.scale = Vector3(1.0, 1.0, len)
	_streaks.append({"mi": mi, "mat": mat, "life": STREAK_LIFE})


func _update_streaks(delta: float) -> void:
	for i in range(_streaks.size() - 1, -1, -1):
		var s: Dictionary = _streaks[i]
		var life: float = float(s["life"]) - delta
		if life <= 0.0:
			(s["mi"] as Node).queue_free()
			_streaks.remove_at(i)
		else:
			s["life"] = life
			# Eased in over STREAK_FADE_IN, eased out over the rest.
			var age := STREAK_LIFE - life
			var a_in := smoothstep(0.0, STREAK_FADE_IN, age)
			var a_out := smoothstep(0.0, STREAK_LIFE - STREAK_FADE_IN, life)
			(s["mat"] as StandardMaterial3D).albedo_color.a = 0.85 * minf(a_in, a_out)


# Remap the entire travel outside the radial dead zone to 0..1.
# Preserve direction and cap square-gate diagonal input at full speed.
func _stick_response(raw: Vector2, dead_zone: float) -> Vector2:
	var amount := raw.length()
	if amount <= dead_zone:
		return Vector2.ZERO
	return raw / amount * inverse_lerp(dead_zone, 1.0, minf(amount, 1.0))


func _input_dir() -> Vector3:
	if _input_override_on:
		return _input_override
	if Settings.ui_open:
		return Vector3.ZERO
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
	# Twin stick: left stick moves (left half touch drag feeds in too).
	var lx := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	var ly := Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)
	var move_stick := _stick_response(Vector2(lx, ly), 0.2)
	v.x += move_stick.x
	v.z += move_stick.y
	if not in_gravity:
		# Rise/sink are drift-only; on the ground A is the jump (see
		# _step_gravity) and its view-Y would otherwise leak a small
		# horizontal nudge into the walk vector.
		if Input.is_joy_button_pressed(0, JOY_BUTTON_A):
			v.y += 1.0
		if Input.is_joy_button_pressed(0, JOY_BUTTON_B):
			v.y -= 1.0
	v.x += _touch_move.x
	v.z += _touch_move.y
	if v.length() > 1.0:
		v = v.limit_length(1.0)
	return v


func _physics_process(delta: float) -> void:
	dash_cooldown_left = maxf(dash_cooldown_left - delta, 0.0)
	shift_cooldown_left = maxf(shift_cooldown_left - delta, 0.0)
	_dash_time = maxf(_dash_time - delta, 0.0)
	_dash_flash = maxf(_dash_flash - delta * 3.0, 0.0)
	if _queued_action.is_valid() and not _dip_busy():
		var q := _queued_action
		_queued_action = Callable()
		q.call()
	if _shift_pending:
		_execute_shift()
	_update_streaks(delta)

	# Right stick looks (twin-stick layout), at a steady radian rate.
	var rs := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X),
		Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	rs = _stick_response(rs, 0.15)
	if rs != Vector2.ZERO:
		_apply_look(rs.x * 900.0 * delta, rs.y * 900.0 * delta)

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
		# Transparent ground: generate the facet on entry, then only
		# re-base it past the divergence threshold (see _update_facet).
		# The camera frame is the facet frame — walking rotates nothing.
		if not _facet_active:
			_enter_facet()
		else:
			_update_facet(delta)
		_smooth_up = _facet_up
		_view_basis = _facet_basis * Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)
	else:
		_grav_strength = 0.0
		_facet_active = false
		_realign_view()
	up_direction = gravity_up

	var wish := _view_basis * _input_dir()

	if in_gravity:
		_step_gravity(wish, delta)
	else:
		_step_drift(wish, delta)

	# Stand the physics capsule on the ground frame: the capsule is
	# radially symmetric, so only its up matters — aligned to the
	# facet up in ground mode (the transparent ground made literal:
	# the body stands ON the facet, not on the world Y axis), and to
	# the smoothed up while drifting. Only the collision shape follows
	# this rotation; camera, body visuals and lamp are global/top-level.
	var stand_basis := _basis_with_up(_smooth_up, -_view_basis.z, global_transform.basis)
	if in_gravity and _facet_active:
		# Issue #34: the avatar (capsule and body visuals) stands on the
		# TRUE surface, not on the facet. The facet may lag the surface
		# normal by up to FACET_REBASE_ANGLE (26 deg); a body aligned to
		# it dips its boot edges (and, with look pitch, its toes) into
		# the rock. Facing is the view's yaw only: no pitch tilt either.
		stand_basis = _basis_with_up(gravity_up, \
			-(_facet_basis * Basis(Vector3.UP, _yaw)).z, global_transform.basis)
		_ground_basis = stand_basis
	global_transform = Transform3D(stand_basis, global_position)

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
	if _dash_time > 0.0:
		# Sustained ground dash: hold the tangent velocity at dash
		# speed along the (re-projected) dash direction.
		var dv := _dash_dir - gravity_up * _dash_dir.dot(gravity_up)
		if dv.length() > 0.01:
			v_tan = v_tan.lerp(dv.normalized() * DASH_SPEED, 1.0 - exp(-18.0 * delta))
		else:
			v_tan = v_tan.lerp(wish_tan * SPEED_WALK, 1.0 - exp(-10.0 * delta))
	else:
		v_tan = v_tan.lerp(wish_tan * SPEED_WALK, 1.0 - exp(-10.0 * delta))

	if is_on_floor():
		if not Settings.ui_open and (Input.is_physical_key_pressed(KEY_SPACE) \
				or Input.is_joy_button_pressed(0, JOY_BUTTON_A)):
			v_up = JUMP_SPEED
		else:
			v_up = -0.5  # Stay stuck to the surface.
	else:
		# Terminal velocity: a fall (or a wedged capsule's accumulated
		# gravity) must never build up unbounded speed.
		v_up = maxf(v_up - GRAVITY_ACCEL * _grav_strength * delta, -14.0)

	velocity = v_tan + gravity_up * v_up


## Issue #34 — the TPS camera. The old camera sat at -view_forward * 3.4,
## so looking up swung it up to ~2 m BELOW the rock (nothing stopped it):
## the rock swallowed the view and the avatar. Design (every step is a
## continuous function — no ray/contact switching, so no snaps):
##  1. Target: the orbit ELEVATION is raised by a smooth function of the
##     terrain (_cam_orbit_offset), never shortening the arm.
##  2. Inertia: the position follows the target through a critically
##     damped spring: soft while the target moves (gentle start,
##     CAM_START_TIME), stiff once it stops (CAM_STOP_TIME: quick, no
##     tail). The look DIRECTION is not delayed — it follows the input.
##  3. Final guarantees on the spring's OUTPUT, as soft-max functions:
##     a minimum distance to the avatar (CAM_MIN_DIST) and a minimum
##     height above the collision shell (CAM_CLEARANCE).
func _cam_orbit_offset(eye: Vector3) -> Vector3:
	var yb := _facet_basis * Basis(Vector3.UP, _yaw)
	var u := yb.z  # Horizontal "behind" direction.
	var upf := yb.y
	var e := -_pitch
	var g := _cam_outside_w()
	if asteroid != null and g > 0.0:
		var lo := -1.45
		var hi := 1.2
		var emin := lo
		if _cam_clearance(eye, u, upf, lo) < CAM_CLEARANCE:
			# 12 steps: the elevation floor is resolved to ~0.0014 rad (~5 mm
			# at the 3.4 m arm), so no visible stair-stepping.
			for i in 12:
				var mid := 0.5 * (lo + hi)
				if _cam_clearance(eye, u, upf, mid) < CAM_CLEARANCE:
					lo = mid
				else:
					hi = mid
			# Not assumed smooth or monotonic: on a step or crater rim the
			# bisection may land anywhere on the ledge, but the result only
			# steers the target (and is low-passed by the spring); the final
			# position guarantee is _cam_constrain, which is continuous.
			# If even `hi` (1.2 rad, ~69 deg above the horizon) does not
			# clear the floor, `hi` is what we take: the camera tops out
			# there instead of flying straight up.
			emin = hi
		e = lerpf(e, emin + _softplus(e - emin, CAM_SOFT), g)
	return (u * cos(e) + upf * sin(e)) * CAM_ARM


## 0 inside the rock (room / window tunnel), 1 standing on the outer
## surface, smooth in between (a hard gate would jump the camera).
func _cam_outside_w() -> float:
	if asteroid == null:
		return 0.0
	var r := (global_position - asteroid.global_position).length()
	var sr := float(asteroid.get("surface_radius"))
	return smoothstep(sr + 0.2, sr + 0.5, r)


## Smooth max(x, 0): ~x for x >> k, ~0 for x << -k, C-infinity.
func _softplus(x: float, k: float) -> float:
	var z := x / k
	return x if z > 20.0 else k * log(1.0 + exp(z))


func _cam_clearance(eye: Vector3, u: Vector3, upf: Vector3, e: float) -> float:
	var pos := eye + _smooth_up * 0.3 + (u * cos(e) + upf * sin(e)) * CAM_ARM
	var rel := pos - asteroid.global_position
	var r := rel.length()
	return r - float(asteroid.call("_collision_radius", rel / maxf(r, 0.001)))


## Critically damped spring step (exact for any delta): moves `pos`
## toward `target` with time constant `smooth_time`; no overshoot.
func _spring(pos: Vector3, vel: Vector3, target: Vector3, smooth_time: float,
		delta: float) -> Array:
	var omega := 2.0 / maxf(smooth_time, 0.0001)
	var x := omega * delta
	var ex := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := pos - target
	var temp := (vel + omega * change) * delta
	var nv := (vel - omega * temp) * ex
	return [target + (change + temp) * ex, nv]


## Soft guarantees on the final camera position (see the block above).
func _cam_constrain(pos: Vector3, eye: Vector3) -> Vector3:
	# Four passes: lifting off the ground can bring the camera closer to
	# the eye, and pushing out from the eye can sink it again.
	for pass_i in 4:
		var off := pos - eye
		var d := off.length()
		if d > 0.001:
			off = off / d * (CAM_MIN_DIST + _softplus(d - CAM_MIN_DIST, CAM_SOFT_POS))
			pos = eye + off
		var g := _cam_outside_w()
		if in_gravity and g > 0.0:
			var rel := pos - asteroid.global_position
			var r := rel.length()
			if r > 0.001:
				var dir := rel / r
				var f := float(asteroid.call("_collision_radius", dir)) + CAM_CLEARANCE
				var lifted := asteroid.global_position + dir * (f + _softplus(r - f, CAM_SOFT_POS))
				pos = pos.lerp(lifted, g)
	return pos


func _update_camera(delta: float) -> void:
	var eye := global_position + _smooth_up * 0.45
	if _fps:
		_cam.global_transform = Transform3D(_view_basis, eye)
		_cam_ready = false
		_cam_ready_prev = false
		_cam_gin_t = 99.0
	else:
		var fwd := -_view_basis.z
		var want := eye - fwd * CAM_ARM + _smooth_up * 0.3
		if in_gravity and _facet_active:
			want = eye + _cam_orbit_offset(eye) + _smooth_up * 0.3
		if not _cam_ready:
			_cam_gin_t = 99.0  # A camera cut also cancels any pending hand-over.
			_cam_w = 0.0  # ...and forgets the stop-detection state.
			_cam_vt_prev = 0.0
			_cam_pos = want
			_cam_vel = Vector3.ZERO
			_cam_want_prev = want
			_cam_ready = true
		else:
			# Entering gravity switches the target from the drift offset to
			# the facet orbit; hand over smoothly instead of in one frame.
			# Blend the OFFSET (old target - new target at entry) to zero, so
			# the target keeps moving with the avatar during the hand-over.
			if _cam_gin_t < CAM_GIN_TIME:
				if not _cam_gin_started:
					_cam_gin_from = _cam_gin_from - want
					_cam_gin_started = true
				_cam_gin_t += delta
				want += _cam_gin_from * (1.0 - smoothstep(0.0, CAM_GIN_TIME, _cam_gin_t))
			# Lazy start, brisk stop: the spring is soft while the target
			# moves and stiffens as the target's own speed dies away.
			var vt := (want - _cam_want_prev).length() / maxf(delta, 0.0001)
			var at := (vt - _cam_vt_prev) / maxf(delta, 0.0001)
			# Stiff only when the target is braking to a stop or at rest;
			# soft otherwise, including from the very first frames of a start.
			var w_brake := clampf(-at / 4.0, 0.0, 1.0) * (1.0 - smoothstep(1.0, 3.0, vt))
			var w_rest := 1.0 - smoothstep(0.05, 0.3, vt)
			# Filter the stiffness weight so noise in the target speed
			# cannot flip the spring constant frame to frame.
			# While the camera is still far from the target (a landing
			# stops the avatar in one frame) stay soft: never slam a
			# 14 m/s camera to a halt in 0.06 s. Stiffen as it closes in.
			var w_err := 1.0 - smoothstep(0.25, 0.8, _cam_pos.distance_to(want))
			_cam_w += (maxf(w_brake, w_rest) * w_err - _cam_w) * (1.0 - exp(-delta / 0.05))
			var tau := lerpf(CAM_START_TIME, CAM_STOP_TIME, _cam_w)
			_cam_vt_prev = vt
			var st := _spring(_cam_pos, _cam_vel, want, tau, delta)
			_cam_pos = st[0]
			_cam_vel = st[1]
			if vt < 0.05 and _cam_pos.distance_to(want) < 0.005 and _cam_vel.length() < 0.05:
				_cam_pos = want  # Settled: exact rest, no crawling tail.
				_cam_vel = Vector3.ZERO
		_cam_want_prev = want
		var cpos := _cam_constrain(_cam_pos, eye)
		# Low-pass the constraint's correction (cpos - spring state) so a camera
		# falling onto the shell is pushed out over ~CAM_CORR_TIME, not in one frame.
		var corr := cpos - _cam_pos
		if _cam_ready_prev:
			_cam_corr += (corr - _cam_corr) * (1.0 - exp(-delta / CAM_CORR_TIME))
		else:
			_cam_corr = corr
		_cam_ready_prev = true
		cpos = _cam_pos + _cam_corr
		_cam_final_pos = cpos
		_cam_eye_last = eye
		_cam.global_transform = Transform3D(_view_basis, cpos)
	# Body faces the view direction, standing on the local "ground".
	_body.global_transform = Transform3D(
		_ground_basis if in_gravity and _facet_active else _view_basis, global_position)
	# The follow lamp hovers at the helmet, a touch toward the facing.
	_lamp.global_position = global_position + _smooth_up * 0.55 - _view_basis.z * 0.15
