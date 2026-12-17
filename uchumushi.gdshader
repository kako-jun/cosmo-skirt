shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
// Additive billboard particle with a camera-near fade (Issue #50): a mote
// drifting up to the camera dissolves instead of growing huge and then
// being cut off by the near plane.
uniform sampler2D glow : source_color, filter_linear;
uniform vec4 tint : source_color = vec4(1.0);
uniform float near_full = 2.0;   // Fully visible from this distance (m).
uniform float near_zero = 0.5;   // Fully faded at/below this distance (m).
varying float fade;

void vertex() {
	// Camera-facing particle quad (what BILLBOARD_PARTICLES does).
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
	float d = length((MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz);
	fade = smoothstep(near_zero, near_full, d);
}

void fragment() {
	vec4 t = texture(glow, UV);
	ALBEDO = t.rgb * COLOR.rgb * tint.rgb;
	ALPHA = t.a * COLOR.a * tint.a * fade;
}
