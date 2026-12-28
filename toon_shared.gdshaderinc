render_mode cull_disabled;

// Cosmo Skirt — BotW-style toon material (Phase 1.6).
// "Light but rich": low-poly geometry, detail carried by textures.
// - Diffuse is quantised into 3 clear steps with slightly soft edges.
// - A fresnel rim, tinted per material, gives the cel silhouette pop.
// - Two texture routes: plain UV, or world-space triplanar (for the rock
//   shell, whose displaced sphere UVs would pinch). Triplanar samples the
//   albedo at a second, finer scale and multiplies it in, plus a second
//   normal sample, so the surface holds up at walking distance without
//   any extra polygons.
// - use_texture=false gives a flat tinted material (avatar suit etc.).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_texture = true;
uniform bool use_triplanar = false;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float tex_scale = 0.35;        // UV mode: UV multiplier. Triplanar: world tiles per metre.
uniform float detail_scale = 6.0;      // Fine-detail multiplier over tex_scale.
uniform float detail_strength = 0.45;  // How much the fine layer modulates albedo.
uniform float normal_strength = 1.0;
uniform vec3 rim_color : source_color = vec3(0.55, 0.70, 1.0);
uniform float rim_strength = 0.30;
uniform float local_scale = 1.0; // Pebble LOD scales about each instance origin.
uniform float alpha_scissor_val = 0.0;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	VERTEX *= local_scale;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 tri_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	return w / max(w.x + w.y + w.z, 0.0001);
}

vec3 tri_albedo(vec3 wp, vec3 wn, float s) {
	vec3 w = tri_weights(wn);
	vec3 c = vec3(0.0);
	c += texture(albedo_tex, wp.zy * s).rgb * w.x;
	c += texture(albedo_tex, wp.xz * s).rgb * w.y;
	c += texture(albedo_tex, wp.xy * s).rgb * w.z;
	// Fine detail layer: same texture, much smaller tiles, as a modulator.
	vec3 det = vec3(0.0);
	det += texture(albedo_tex, wp.zy * s * detail_scale).rgb * w.x;
	det += texture(albedo_tex, wp.xz * s * detail_scale).rgb * w.y;
	det += texture(albedo_tex, wp.xy * s * detail_scale).rgb * w.z;
	float dl = dot(det, vec3(0.3333));
	c *= mix(1.0, dl * 1.7, detail_strength);
	return c;
}

vec3 tri_normal(vec3 wp, vec3 wn, float s) {
	vec3 w = tri_weights(wn);
	vec3 tx = texture(normal_tex, wp.zy * s).rgb * 2.0 - 1.0;
	vec3 ty = texture(normal_tex, wp.xz * s).rgb * 2.0 - 1.0;
	vec3 tz = texture(normal_tex, wp.xy * s).rgb * 2.0 - 1.0;
	// Fine normal detail, blended in before the whiteout mapping.
	float ds = s * detail_scale;
	vec3 fx = texture(normal_tex, wp.zy * ds).rgb * 2.0 - 1.0;
	vec3 fy = texture(normal_tex, wp.xz * ds).rgb * 2.0 - 1.0;
	vec3 fz = texture(normal_tex, wp.xy * ds).rgb * 2.0 - 1.0;
	tx = normalize(vec3(tx.xy + fx.xy * 0.7, tx.z));
	ty = normalize(vec3(ty.xy + fy.xy * 0.7, ty.z));
	tz = normalize(vec3(tz.xy + fz.xy * 0.7, tz.z));
	tx.xy *= normal_strength;
	ty.xy *= normal_strength;
	tz.xy *= normal_strength;
	// Whiteout blend into world space (converted to view space by caller).
	vec3 mx = vec3(tx.z * sign(wn.x), tx.y, tx.x);
	vec3 my = vec3(ty.x, ty.z * sign(wn.y), ty.y);
	vec3 mz = vec3(tz.x, tz.y, tz.z * sign(wn.z));
	return normalize(mx * w.x + my * w.y + mz * w.z);
}

void fragment() {
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_val;
	if (use_texture) {
		if (use_triplanar) {
			ALBEDO = tri_albedo(world_pos, world_nrm, tex_scale) * tint.rgb;
			// World -> view for directions is the transpose of the
			// view -> world rotation held in INV_VIEW_MATRIX.
			NORMAL = normalize(tri_normal(world_pos, world_nrm, tex_scale) * mat3(INV_VIEW_MATRIX));
			ALPHA = 1.0;
		} else {
			vec4 tex = texture(albedo_tex, UV * tex_scale);
			ALBEDO = tex.rgb * tint.rgb;
			ALPHA = tex.a;
#ifdef TOON_UV_NORMALS
			// Opt in only for UV-mapped world geometry. Compiling tangent
			// inputs for the suit causes stripes on Intel GL (#69).
			NORMAL_MAP = texture(normal_tex, UV * tex_scale).rgb;
			NORMAL_MAP_DEPTH = normal_strength;
#endif
		}
	} else {
		ALBEDO = tint.rgb;
		ALPHA = tint.a;
	}
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	// 3-step toon diffuse with slightly softened band edges.
	float ndl = dot(NORMAL, LIGHT);
	float band = 0.22
		+ 0.46 * smoothstep(-0.05, 0.10, ndl)
		+ 0.32 * smoothstep(0.45, 0.62, ndl);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * band * ATTENUATION;
	// Rim: strongest on lit, grazing surfaces — the BotW silhouette feel.
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float rim_lit = smoothstep(-0.1, 0.5, ndl);
	DIFFUSE_LIGHT += rim_color * rim * rim_lit * rim_strength * LIGHT_COLOR * ATTENUATION;
	SPECULAR_LIGHT = vec3(0.0);
}
