shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never;

uniform int win_count = 1;
uniform float max_dist = 11.5;

uniform sampler2D tex0 : filter_nearest, repeat_disable;
uniform vec3 dir0 = vec3(0.36, -0.48, 0.80);
uniform vec3 org0 = vec3(0.0);
uniform vec3 right0 = vec3(1.0, 0.0, 0.0);
uniform vec3 up0 = vec3(0.0, 1.0, 0.0);
uniform vec2 size0 = vec2(2.4, 2.5);
uniform vec3 col0 = vec3(1.0, 0.86, 0.56);
uniform float int0 = 0.55;

uniform sampler2D tex1 : filter_nearest, repeat_disable;
uniform vec3 dir1 = vec3(0.36, -0.48, 0.80);
uniform vec3 org1 = vec3(0.0);
uniform vec3 right1 = vec3(1.0, 0.0, 0.0);
uniform vec3 up1 = vec3(0.0, 1.0, 0.0);
uniform vec2 size1 = vec2(2.4, 2.5);
uniform vec3 col1 = vec3(1.0, 0.86, 0.56);
uniform float int1 = 0.55;

uniform sampler2D tex2 : filter_nearest, repeat_disable;
uniform vec3 dir2 = vec3(0.26, -0.48, 0.83);
uniform vec3 org2 = vec3(0.0);
uniform vec3 right2 = vec3(1.0, 0.0, 0.0);
uniform vec3 up2 = vec3(0.0, 1.0, 0.0);
uniform vec2 size2 = vec2(2.2, 2.0);
uniform vec3 col2 = vec3(1.0, 0.87, 0.58);
uniform float int2 = 0.48;

varying vec3 v_wpos;
varying vec3 v_wnorm;

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnorm = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

vec3 eval_window(
	sampler2D ptex, vec3 wdir, vec3 worg, vec3 wright, vec3 wup, vec2 wsize, vec3 wcol, float wint,
	vec3 wpos, vec3 wnorm
) {
	vec3 rel = wpos - worg;
	float u = dot(rel, wright) / wsize.x + 0.5;
	float v = dot(rel, wup) / wsize.y + 0.5;
	if (u <= 0.004 || u >= 0.996 || v <= 0.004 || v >= 0.996) {
		return vec3(0.0);
	}
	float t = dot(rel, wdir);
	if (t <= 0.4 || t >= max_dist) {
		return vec3(0.0);
	}
	float ndl = dot(wnorm, -wdir);
	if (ndl <= 0.02) {
		return vec3(0.0);
	}

	// 2x2 PCF over nearest-filtered 16-bit RG ray depth + B curtain transmission
	vec2 px = vec2(u, v) * 512.0 - 0.5;
	vec2 f = fract(px);
	vec2 base = (floor(px) + 0.5) / 512.0;
	float st = 1.0 / 512.0;
	float bias = 0.065 + 0.045 * (1.0 - ndl);
	float d_scale = max_dist / 65535.0;

	vec4 s00 = texture(ptex, base);
	vec4 s10 = texture(ptex, base + vec2(st, 0.0));
	vec4 s01 = texture(ptex, base + vec2(0.0, st));
	vec4 s11 = texture(ptex, base + vec2(st, st));

	float d00 = (floor(s00.r * 255.0 + 0.5) * 256.0 + floor(s00.g * 255.0 + 0.5)) * d_scale;
	float d10 = (floor(s10.r * 255.0 + 0.5) * 256.0 + floor(s10.g * 255.0 + 0.5)) * d_scale;
	float d01 = (floor(s01.r * 255.0 + 0.5) * 256.0 + floor(s01.g * 255.0 + 0.5)) * d_scale;
	float d11 = (floor(s11.r * 255.0 + 0.5) * 256.0 + floor(s11.g * 255.0 + 0.5)) * d_scale;

	float v00 = (d00 > 0.01 ? smoothstep(t - bias - 0.05, t - bias, d00) : 0.0) * s00.b;
	float v10 = (d10 > 0.01 ? smoothstep(t - bias - 0.05, t - bias, d10) : 0.0) * s10.b;
	float v01 = (d01 > 0.01 ? smoothstep(t - bias - 0.05, t - bias, d01) : 0.0) * s01.b;
	float v11 = (d11 > 0.01 ? smoothstep(t - bias - 0.05, t - bias, d11) : 0.0) * s11.b;

	float vis = mix(mix(v00, v10, f.x), mix(v01, v11, f.x), f.y);
	if (vis <= 0.002) {
		return vec3(0.0);
	}
	float dist_atten = smoothstep(9.8, 2.2, t);
	vec3 warm_col = pow(max(wcol, vec3(0.0)), vec3(1.16));
	return warm_col * (vis * dist_atten * pow(ndl, 0.78) * wint * 0.36);
}

void fragment() {
	vec3 n = normalize(v_wnorm);
	vec3 sun = eval_window(tex0, dir0, org0, right0, up0, size0, col0, int0, v_wpos, n);
	if (win_count > 1) {
		sun += eval_window(tex1, dir1, org1, right1, up1, size1, col1, int1, v_wpos, n);
	}
	if (win_count > 2) {
		sun += eval_window(tex2, dir2, org2, right2, up2, size2, col2, int2, v_wpos, n);
	}
	if (sun.r + sun.g + sun.b <= 0.003) {
		discard;
	}
	ALBEDO = sun;
}
