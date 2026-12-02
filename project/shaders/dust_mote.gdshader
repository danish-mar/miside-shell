shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled;

uniform vec4 mote_color : source_color = vec4(1.0, 0.88, 0.62, 1.0);
uniform float brightness = 0.42;

void vertex() {
	float sc = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0] * sc,
		INV_VIEW_MATRIX[1] * sc,
		INV_VIEW_MATRIX[2] * sc,
		MODEL_MATRIX[3]
	);
}

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float soft = smoothstep(1.0, 0.0, d);
	ALBEDO = mote_color.rgb;
	ALPHA = soft * soft * brightness;
}
