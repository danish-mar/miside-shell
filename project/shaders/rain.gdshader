shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform float rain_alpha : hint_range(0.0, 1.0) = 0.78;
uniform vec3 rain_color : source_color = vec3(0.84, 0.92, 1.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV * vec2(18.0, 4.5);
	uv.x += uv.y * 0.14;
	uv.y -= TIME * 4.8;
	vec2 cell = floor(uv);
	vec2 f = fract(uv);
	float rnd = hash21(cell);
	float y_off = fract(TIME * (1.2 + rnd * 1.4) + rnd * 7.0);
	float dx = abs(f.x - 0.5 + (rnd - 0.5) * 0.35);
	float streak = smoothstep(0.08, 0.01, dx) * smoothstep(0.0, 0.15, fract(f.y + y_off)) * smoothstep(0.72, 0.18, fract(f.y + y_off));
	float mask = smoothstep(0.32, 0.95, rnd);
	ALBEDO = rain_color;
	ALPHA = streak * mask * rain_alpha;
}
