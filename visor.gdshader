shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_back;

// Cosmo Skirt — transparent bubble visor (Phase 1.7).
// The visor is SEE-THROUGH glass now: inside it sits a real chibi face
// (procedural face textures on a curved patch over a skin head). The
// glass itself is only a thin reflective layer over the face:
// - a faint blue vertical gradient tint (lighter at the top),
// - two soft diagonal highlight streaks, like light raking across glass,
// - a faint procedural starfield + nebula smudge: the *hint* of the
//   environment reflected in the glass,
// - a fresnel gloss rim so the silhouette shines like a curved visor.
// Alpha stays low (0.10 base) so the face reads clearly; the fresnel
// and streaks raise it only at grazing angles and in the highlights.
// All faked in-shader — no probes, no extra passes, stays light.

uniform vec3 top_color : source_color = vec3(0.35, 0.55, 0.85);
uniform vec3 bottom_color : source_color = vec3(0.10, 0.18, 0.38);
uniform vec3 streak_color : source_color = vec3(0.80, 0.90, 1.0);
uniform vec3 rim_color : source_color = vec3(0.60, 0.80, 1.0);
uniform float inv_radius = 3.704;  // 1 / visor sphere radius (0.27).
uniform float base_alpha = 0.10;
uniform float streak_strength = 0.8;

varying vec3 obj_pos;  // Object-space position / radius, roughly [-1, 1].

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void vertex() {
	obj_pos = VERTEX * inv_radius;
}

void fragment() {
	vec2 p = obj_pos.xy;  // Face projection: x right, y up.
	float grad = clamp(obj_pos.y * 0.5 + 0.5, 0.0, 1.0);
	ALBEDO = mix(bottom_color, top_color, pow(grad, 1.5));

	// Fade face-space effects toward the silhouette so they sit "on"
	// the glass instead of wrapping around the sphere.
	float face = smoothstep(1.05, 0.55, length(p));

	// Diagonal highlight streaks: two parallel soft bands running
	// upper-left to lower-right, kept toward the TOP of the glass and
	// faded over the face's eye/mouth zone — the reflection is a thin
	// layer over the face, never a glare that washes it out.
	float d = p.x * 0.72 + p.y * 0.72;
	float streak = exp(-pow((d - 0.62) * 3.4, 2.0)) * 0.85
		+ exp(-pow((d - 0.08) * 5.5, 2.0)) * 0.35;
	streak *= streak_strength * face * (0.30 + 0.70 * grad);

	// Faint reflected starfield: hashed grid points on the face
	// projection, brighter toward the top of the glass.
	vec2 g = p * vec2(9.0, 7.0);
	vec2 cell = floor(g);
	vec2 f = fract(g) - 0.5;
	float h = hash21(cell);
	vec2 offs = (vec2(hash21(cell + 7.1), hash21(cell + 3.7)) - 0.5) * 0.6;
	float star = smoothstep(0.16, 0.02, length(f + offs)) * step(0.82, h);
	star *= face * (0.35 + 0.65 * grad);

	// Nebula smudge low on the glass — a whisper of reflected cosmos.
	float neb = exp(-pow((p.y + 0.55) * 1.6, 2.0)) * exp(-pow(p.x * 0.9, 2.0));
	neb *= face;

	// Fresnel: glass gets more present (and more reflective) at
	// grazing angles, staying clear when looked at straight on.
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);

	EMISSION = streak_color * streak * 0.32
		+ vec3(0.75, 0.85, 1.0) * star * 0.35
		+ vec3(0.20, 0.12, 0.38) * neb * 0.30
		+ rim_color * fres * 0.55;
	ALPHA = clamp(base_alpha + fres * 0.50 + streak * 0.30 + star * 0.15,
		0.0, 0.88);
	ROUGHNESS = 0.15;
	SPECULAR = 0.6;
}

void light() {
	// Soft toon-ish response so the glass belongs to the scene's
	// lighting, plus a tight view-dependent glint.
	float ndl = dot(NORMAL, LIGHT);
	float band = 0.30 + 0.40 * smoothstep(-0.1, 0.5, ndl);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * band * ATTENUATION;
	vec3 hv = normalize(LIGHT + VIEW);
	float spec = pow(clamp(dot(NORMAL, hv), 0.0, 1.0), 48.0);
	SPECULAR_LIGHT += streak_color * spec * 0.25 * ATTENUATION;
}
