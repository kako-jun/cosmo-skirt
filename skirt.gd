extends RefCounted
## Waist skirt (Issue #41): a ring of cloth panels hanging from the hips,
## flaring over the hakama-like flare. It flutters the SAME way the collar
## ribbons do: ribbon_lift() below is the one shared travelling-sine
## function (the collar strips in player.gd call it too), the hem lifts off
## the base shell by that wave, the wave strengthens with walking / zero-G
## (energy), and a smoothed velocity lag drags the hem behind the motion.
## Troughs rest ON the base shell (lift is clamped at 0), so the cloth never
## sinks into the hakama or the legs. One ArrayMesh, one draw call.
##
## Everything tweakable lives in the constants below.

const PANELS := 10             # Panels around the waist.
const COLS := 3                # Columns per panel (>=3 keeps the chord off the hakama).
const ROWS := 5                # Rows from waist to hem.
const WAIST_Y := -0.115        # Rig-space height of the waist edge.
const HEM_Y := -0.32           # Rest height of the hem (hakama peeks out below; boots start ~ -0.48).
const HEM_FLARE := 0.095       # Extra radius at the hem beyond the hakama surface.
const FLARE_CURVE := 1.35      # >1 keeps the top snug and flares toward the hem.
const CLEARANCE := 0.018       # Gap kept above the hakama surface (radial).
const PANEL_GAP := 0.06        # Fraction of a panel's angle left open between panels.
const WAVE_GAIN := 7.0         # Wave strength vs the collar ribbon's (hem is far larger).
const LAG_GAIN := 0.9          # How much the velocity lag drags the hem.
const LAG_MAX := 0.10          # Max hem displacement from the lag (metres).
const FLOAT_LIFT := 0.07       # Hem rise in zero-G (the skirt floats up).
const FLOAT_FLARE := 0.05      # Extra flare in zero-G.
const PHASE_PER_PANEL := 0.9   # Wave phase offset between neighbouring panels.
const HAKAMA_TOP_R := 0.295    # Mirrors the hakama mesh in player.gd.
const HAKAMA_BOT_R := 0.345
const HAKAMA_TOP_Y := -0.12
const HAKAMA_BOT_Y := -0.42

var mesh := ArrayMesh.new()
var instance: MeshInstance3D


## The shared ribbon flutter: two travelling sines along the cloth
## parameter t (0 = root, 1 = free end), scaled by energy. Used by the
## collar strips (player.gd) and the skirt hem.
static func ribbon_lift(anim_t: float, t: float, phase: float, energy: float) -> float:
	var lift := sin(anim_t * 2.4 - t * 5.5 + phase) * (0.0030 + 0.0080 * t)
	lift += sin(anim_t * 3.7 - t * 9.0 + phase * 1.7) * 0.0022 * t
	return lift * energy


## Same energy mix the collar ribbons use.
static func ribbon_energy(swing: float, float_amt: float) -> float:
	return 0.7 + swing * 0.45 + float_amt * 0.9


func build(parent: Node3D, mat: Material) -> void:
	instance = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = mat
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.custom_aabb = AABB(Vector3(-1.0, -1.0, -1.0), Vector3(2.0, 2.0, 2.0))
	parent.add_child(instance)


static func _hakama_r(y: float) -> float:
	return lerpf(HAKAMA_TOP_R, HAKAMA_BOT_R,
		clampf((HAKAMA_TOP_Y - y) / (HAKAMA_TOP_Y - HAKAMA_BOT_Y), 0.0, 1.0))


## Rebuild the skirt for this frame. lag is the smoothed rig-local lag
## vector (the collar's _ribbon_lag, shared), swing/float_amt as in player.
func update(anim_t: float, swing: float, float_amt: float, lag: Vector3) -> void:
	var energy := ribbon_energy(swing, float_amt)
	var lag_h := Vector3(lag.x, 0.0, lag.z) * (LAG_GAIN / 0.022) * LAG_MAX
	if lag_h.length() > LAG_MAX:
		lag_h = lag_h.normalized() * LAG_MAX
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var panel_ang := TAU / PANELS
	# Per-row values are the same for every panel: compute them once.
	var row_y := PackedFloat32Array()
	var row_r := PackedFloat32Array()
	var row_min := PackedFloat32Array()
	var flare_amt := HEM_FLARE + FLOAT_FLARE * float_amt
	for ri in ROWS + 1:
		var t := float(ri) / ROWS
		var y := lerpf(WAIST_Y, HEM_Y, t) + FLOAT_LIFT * float_amt * t * t * t
		row_y.append(y)
		row_r.append(_hakama_r(lerpf(WAIST_Y, HEM_Y, t)) + CLEARANCE + flare_amt * pow(t, FLARE_CURVE))
		row_min.append(_hakama_r(y) + CLEARANCE * 0.6)
	for pi in PANELS:
		var phase := pi * PHASE_PER_PANEL
		var base_vert := verts.size()
		for ri in ROWS + 1:
			var t := float(ri) / ROWS
			var t2 := t * t
			for ci in COLS:
				var u := float(ci) / (COLS - 1)
				var phi := (pi + PANEL_GAP * 0.5 + u * (1.0 - PANEL_GAP)) * panel_ang
				var lift := ribbon_lift(anim_t, t, phase + u * 0.6, energy) * WAVE_GAIN
				lift = maxf(lift, 0.0)  # Troughs rest on the base shell.
				var dir := Vector3(sin(phi), 0.0, -cos(phi))
				var pos := dir * (row_r[ri] + lift)
				pos.y = row_y[ri]
				pos += lag_h * t2
				var xz := Vector2(pos.x, pos.z)
				var min_r := row_min[ri]
				if xz.length_squared() < min_r * min_r:
					xz = xz.normalized() * min_r
					pos.x = xz.x
					pos.z = xz.y
				verts.append(pos)
				normals.append((dir + Vector3(0.0, 0.35, 0.0)).normalized())
				uvs.append(Vector2(u, t))
		for ri in ROWS:
			for ci in COLS - 1:
				var a := base_vert + ri * COLS + ci
				var c := a + COLS
				idx.append_array([a, c, a + 1, a + 1, c, c + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
