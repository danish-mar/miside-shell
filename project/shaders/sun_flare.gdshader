shader_type canvas_item;
render_mode blend_add;

uniform vec2 sun_uv = vec2(0.5, 0.5);
uniform vec3 sun_color = vec3(1.0, 0.76, 0.48);
uniform float intensity : hint_range(0.0, 2.0) = 0.0;
uniform float aspect = 1.7777778;

float circle_glow(vec2 d, float radius, float power) {
	float dist = length(d);
	return pow(clamp(1.0 - dist / max(radius, 0.0001), 0.0, 1.0), power);
}

float ring_band(float d, float r, float w) {
	float x = (d - r) / max(w, 0.0001);
	return exp(-x * x);
}

void fragment() {
	if (intensity <= 0.001) {
		COLOR = vec4(0.0);
	} else {
		vec2 uv = UV;
		vec2 delta = uv - sun_uv;
		vec2 adelta = vec2(delta.x * aspect, delta.y);
		float d = length(adelta);

		// Soft sunlit bloom & subtle anamorphic streak
		float core = exp(-d * 22.0) * 1.15;
		float halo = exp(-d * 5.8) * 0.42;
		float warm_wash = exp(-d * 2.0) * 0.22;

		float streak_y = exp(-abs(delta.y) * 66.0);
		float streak_x = exp(-abs(delta.x * aspect) * 2.6);
		float streak = streak_y * streak_x * 0.26;

		vec3 col = sun_color * (core + halo + streak);
		col += mix(sun_color, vec3(1.0, 0.56, 0.26), 0.40) * warm_wash;

		// Delicate rainbow-ring flare + small teal/amber aperture ghosts
		vec2 axis = vec2(0.5) - sun_uv;
		vec2 ring_uv = sun_uv + axis * 0.42;
		vec2 rdelta = vec2((uv.x - ring_uv.x) * aspect, uv.y - ring_uv.y);
		float rd = length(rdelta);

		float inner_disc = exp(-rd * 40.0) * 0.36;
		float gold_ring = ring_band(rd, 0.038, 0.008) * 0.78;
		float rainbow_outer = ring_band(rd, 0.052, 0.012) * 0.32;
		float rainbow_inner = ring_band(rd, 0.027, 0.0075) * 0.34;

		col += vec3(1.0, 0.96, 0.80) * inner_disc;
		col += vec3(1.0, 0.88, 0.38) * gold_ring;
		col += vec3(1.0, 0.45, 0.36) * rainbow_outer;
		col += vec3(0.40, 0.96, 0.68) * rainbow_inner;

		vec2 g1_uv = sun_uv + axis * 0.85;
		vec2 g2_uv = sun_uv + axis * 1.32;
		vec2 g3_uv = sun_uv + axis * 1.78;

		float g1 = circle_glow(vec2((uv.x - g1_uv.x) * aspect, uv.y - g1_uv.y), 0.020, 1.7) * 0.34;
		float g2 = circle_glow(vec2((uv.x - g2_uv.x) * aspect, uv.y - g2_uv.y), 0.048, 2.3) * 0.12;
		float g3 = circle_glow(vec2((uv.x - g3_uv.x) * aspect, uv.y - g3_uv.y), 0.032, 2.0) * 0.14;

		col += vec3(0.32, 0.95, 0.72) * g1;
		col += mix(sun_color, vec3(1.0, 0.74, 0.46), 0.35) * g2;
		col += mix(sun_color, vec3(0.95, 0.54, 0.78), 0.45) * g3;

		COLOR = vec4(col * intensity, 1.0);
	}
}
