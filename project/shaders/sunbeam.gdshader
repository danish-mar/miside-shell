shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform vec3 tint : source_color = vec3(1.0, 0.8, 0.7);
uniform float strength = 0.2;

void fragment() {
	// UV.y runs window (0) -> floor (1); UV.x runs 0 -> 1 across each face so prism corners fade softly
	float fade = smoothstep(0.0, 0.16, UV.y) * pow(1.0 - smoothstep(0.05, 0.90, UV.y), 1.6);
	float side = pow(sin(clamp(UV.x, 0.0, 1.0) * 3.14159265), 1.8);
	// soft silhouette: faces seen edge-on vanish, so the shaft has no hard outline
	float edge = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 2.2);
	ALBEDO = tint;
	// vanish when the camera is inside/near a shaft so it never whites out the view
	float near = smoothstep(0.8, 3.5, length(VERTEX));
	ALPHA = clamp(fade * side * edge * near * strength, 0.0, 0.28);
}
