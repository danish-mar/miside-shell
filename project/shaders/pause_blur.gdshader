shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float blur_lod : hint_range(0.0, 5.0) = 2.8;
uniform float blur_radius : hint_range(0.0, 0.02) = 0.0055;
uniform vec4 tint_left : source_color = vec4(0.30, 0.11, 0.34, 0.44);
uniform vec4 tint_right : source_color = vec4(0.86, 0.38, 0.68, 0.24);

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 col = textureLod(screen_tex, uv, blur_lod).rgb * 0.20;
	vec2 offs[8] = vec2[](
		vec2( 1.0,  0.0), vec2(-1.0,  0.0),
		vec2( 0.0,  1.0), vec2( 0.0, -1.0),
		vec2( 0.707,  0.707), vec2(-0.707,  0.707),
		vec2( 0.707, -0.707), vec2(-0.707, -0.707)
	);
	for (int i = 0; i < 8; i++) {
		vec2 suv = clamp(uv + offs[i] * blur_radius, vec2(0.002), vec2(0.998));
		col += textureLod(screen_tex, suv, blur_lod).rgb * 0.10;
	}
	vec4 tint = mix(tint_left, tint_right, smoothstep(0.05, 0.85, uv.x));
	col = mix(col, tint.rgb, tint.a);
	COLOR = vec4(col, 1.0);
}
