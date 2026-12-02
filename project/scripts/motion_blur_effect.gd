@tool
class_name MotionBlurEffect
extends CompositorEffect

## Per-pixel camera motion blur executed as a Forward+ post-transparent compute pass.

const BLUR_SHADER_CODE := """#version 450

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(rgba16f, set = 0, binding = 0) uniform writeonly image2D dst_color;
layout(set = 0, binding = 1) uniform sampler2D src_color;
layout(set = 0, binding = 2) uniform sampler2D depth_tex;

layout(push_constant, std430) uniform Params {
	mat4 reproj;
	vec2 raster_size;
	float blur_scale;
	float max_blur;
} params;

void main() {
	ivec2 uv = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = ivec2(params.raster_size);
	if (uv.x >= size.x || uv.y >= size.y) {
		return;
	}

	vec2 uv_norm = (vec2(uv) + vec2(0.5)) / params.raster_size;
	vec4 center = texelFetch(src_color, uv, 0);
	float depth = texture(depth_tex, uv_norm).r;

	// Taper blur on very close foreground (< ~0.4 m in reversed-Z) so sleeves/held items stay crisp.
	float fg_weight = smoothstep(0.12, 0.045, depth);
	if (fg_weight <= 0.001) {
		imageStore(dst_color, uv, center);
		return;
	}

	vec4 ndc = vec4(uv_norm * 2.0 - 1.0, depth, 1.0);
	vec4 prev_clip = params.reproj * ndc;
	if (abs(prev_clip.w) < 0.0001) {
		imageStore(dst_color, uv, center);
		return;
	}
	prev_clip /= prev_clip.w;
	vec2 prev_uv = prev_clip.xy * 0.5 + 0.5;

	vec2 vel = (uv_norm - prev_uv) * params.blur_scale * fg_weight;
	float speed = length(vel);
	if (speed < 0.00035) {
		imageStore(dst_color, uv, center);
		return;
	}
	if (speed > params.max_blur) {
		vel *= params.max_blur / speed;
	}

	const int SAMPLES = 12;
	vec4 acc = vec4(0.0);
	for (int i = 0; i < SAMPLES; i++) {
		float t = float(i) / float(SAMPLES - 1) - 0.5;
		vec2 suv = clamp(uv_norm + vel * t, vec2(0.001), vec2(0.999));
		acc += texture(src_color, suv);
	}
	imageStore(dst_color, uv, acc / float(SAMPLES));
}
"""

const COPY_SHADER_CODE := """#version 450

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(rgba16f, set = 0, binding = 0) uniform writeonly image2D dst_color;
layout(rgba16f, set = 0, binding = 1) uniform readonly image2D src_color;

layout(push_constant, std430) uniform CopyParams {
	ivec2 raster_size;
} params;

void main() {
	ivec2 uv = ivec2(gl_GlobalInvocationID.xy);
	if (uv.x >= params.raster_size.x || uv.y >= params.raster_size.y) {
		return;
	}
	imageStore(dst_color, uv, imageLoad(src_color, uv));
}
"""

@export_range(0.0, 2.0, 0.05) var blur_intensity: float = 0.65
@export_range(0.005, 0.08, 0.002) var max_blur_uv: float = 0.045

var _rd: RenderingDevice
var _initialized := false
var _blur_shader: RID
var _blur_pipeline: RID
var _copy_shader: RID
var _copy_pipeline: RID
var _sampler_linear: RID
var _sampler_nearest: RID
var _scratch_tex: RID
var _scratch_size := Vector2i.ZERO
var _scratch_format := -1
var _has_prev := false
var _prev_vp := Projection()
var _last_usec := 0


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	enabled = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd:
		if _scratch_tex.is_valid():
			_rd.free_rid(_scratch_tex)
			_scratch_tex = RID()
		if _sampler_linear.is_valid():
			_rd.free_rid(_sampler_linear)
			_sampler_linear = RID()
		if _sampler_nearest.is_valid():
			_rd.free_rid(_sampler_nearest)
			_sampler_nearest = RID()
		if _blur_shader.is_valid():
			_rd.free_rid(_blur_shader)
			_blur_shader = RID()
			_blur_pipeline = RID()
		if _copy_shader.is_valid():
			_rd.free_rid(_copy_shader)
			_copy_shader = RID()
			_copy_pipeline = RID()


func _compile_compute(code: String, label: String) -> Array:
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_compute = code
	var spirv := _rd.shader_compile_spirv_from_source(src)
	if not spirv.compile_error_compute.is_empty():
		push_error("MotionBlurEffect (%s) compile error: %s" % [label, spirv.compile_error_compute])
		return [RID(), RID()]
	var sh := _rd.shader_create_from_spirv(spirv)
	if not sh.is_valid():
		return [RID(), RID()]
	var pl := _rd.compute_pipeline_create(sh)
	return [sh, pl]


func _ensure_rd_resources() -> bool:
	if _initialized:
		return _blur_pipeline.is_valid() and _copy_pipeline.is_valid()
	_initialized = true
	_rd = RenderingServer.get_rendering_device()
	if not _rd:
		return false

	var blur_res := _compile_compute(BLUR_SHADER_CODE, "blur")
	_blur_shader = blur_res[0]
	_blur_pipeline = blur_res[1]

	var copy_res := _compile_compute(COPY_SHADER_CODE, "copy")
	_copy_shader = copy_res[0]
	_copy_pipeline = copy_res[1]

	var lin_state := RDSamplerState.new()
	lin_state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	lin_state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	lin_state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	lin_state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_sampler_linear = _rd.sampler_create(lin_state)

	var near_state := RDSamplerState.new()
	near_state.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	near_state.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	near_state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	near_state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_sampler_nearest = _rd.sampler_create(near_state)

	return _blur_pipeline.is_valid() and _copy_pipeline.is_valid()


func _ensure_scratch_texture(src_tex: RID, size: Vector2i) -> bool:
	var fmt := _rd.texture_get_format(src_tex)
	if not (fmt.usage_bits & RenderingDevice.TEXTURE_USAGE_STORAGE_BIT) or not (fmt.usage_bits & RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT):
		return false
	if _scratch_tex.is_valid() and _scratch_size == size and _scratch_format == int(fmt.format):
		return true
	if _scratch_tex.is_valid():
		_rd.free_rid(_scratch_tex)
		_scratch_tex = RID()

	var scratch_fmt := RDTextureFormat.new()
	scratch_fmt.format = fmt.format
	scratch_fmt.width = size.x
	scratch_fmt.height = size.y
	scratch_fmt.depth = 1
	scratch_fmt.array_layers = 1
	scratch_fmt.mipmaps = 1
	scratch_fmt.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	scratch_fmt.samples = RenderingDevice.TEXTURE_SAMPLES_1
	scratch_fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	_scratch_tex = _rd.texture_create(scratch_fmt, RDTextureView.new())
	_scratch_size = size
	_scratch_format = int(fmt.format)
	return _scratch_tex.is_valid()


func _projection_changed(a: Projection, b: Projection) -> bool:
	return not (
		a.x.is_equal_approx(b.x)
		and a.y.is_equal_approx(b.y)
		and a.z.is_equal_approx(b.z)
		and a.w.is_equal_approx(b.w)
	)


func _render_callback(p_effect_callback_type: int, p_render_data: RenderData) -> void:
	if p_effect_callback_type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT:
		return
	if not _ensure_rd_resources():
		return

	var buffers := p_render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene_data := p_render_data.get_render_scene_data()
	if not buffers or not scene_data:
		return

	var size := buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0:
		return

	var cam_xf := scene_data.get_cam_transform()
	var cam_proj := scene_data.get_cam_projection()
	var curr_vp := cam_proj * Projection(cam_xf.affine_inverse())

	var now_usec := Time.get_ticks_usec()
	var dt := float(now_usec - _last_usec) * 1e-6 if _last_usec > 0 else (1.0 / 60.0)
	_last_usec = now_usec

	if not _has_prev:
		_prev_vp = curr_vp
		_has_prev = true
		return

	if not _projection_changed(curr_vp, _prev_vp) or blur_intensity <= 0.0:
		_prev_vp = curr_vp
		return

	var reproj := _prev_vp * curr_vp.inverse()
	_prev_vp = curr_vp

	# Keep shutter feel consistent across 60 Hz .. 144 Hz frame times.
	var shutter := blur_intensity * clampf((1.0 / 60.0) / maxf(dt, 0.002), 0.5, 2.5)
	var blur_push := PackedFloat32Array([
		reproj.x.x, reproj.x.y, reproj.x.z, reproj.x.w,
		reproj.y.x, reproj.y.y, reproj.y.z, reproj.y.w,
		reproj.z.x, reproj.z.y, reproj.z.z, reproj.z.w,
		reproj.w.x, reproj.w.y, reproj.w.z, reproj.w.w,
		float(size.x), float(size.y), shutter, max_blur_uv,
	]).to_byte_array()
	var copy_push := PackedInt32Array([size.x, size.y]).to_byte_array()

	var gx := ceili(float(size.x) / 8.0)
	var gy := ceili(float(size.y) / 8.0)

	for view in range(buffers.get_view_count()):
		var color_tex := buffers.get_color_layer(view)
		var depth_tex := buffers.get_depth_layer(view)
		if not color_tex.is_valid() or not depth_tex.is_valid():
			continue
		if not _ensure_scratch_texture(color_tex, size):
			continue

		# Pass 1: sample color_tex linearly + write blurred image to _scratch_tex.
		var u_dst := RDUniform.new()
		u_dst.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u_dst.binding = 0
		u_dst.add_id(_scratch_tex)

		var u_src := RDUniform.new()
		u_src.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u_src.binding = 1
		u_src.add_id(_sampler_linear)
		u_src.add_id(color_tex)

		var u_depth := RDUniform.new()
		u_depth.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u_depth.binding = 2
		u_depth.add_id(_sampler_nearest)
		u_depth.add_id(depth_tex)

		var blur_uset := UniformSetCacheRD.get_cache(_blur_shader, 0, [u_dst, u_src, u_depth])
		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _blur_pipeline)
		_rd.compute_list_bind_uniform_set(cl, blur_uset, 0)
		_rd.compute_list_set_push_constant(cl, blur_push, blur_push.size())
		_rd.compute_list_dispatch(cl, gx, gy, 1)
		_rd.compute_list_end()

		# Pass 2: write blurred _scratch_tex back into color_tex.
		var c_dst := RDUniform.new()
		c_dst.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		c_dst.binding = 0
		c_dst.add_id(color_tex)

		var c_src := RDUniform.new()
		c_src.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		c_src.binding = 1
		c_src.add_id(_scratch_tex)

		var copy_uset := UniformSetCacheRD.get_cache(_copy_shader, 0, [c_dst, c_src])
		var cl2 := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl2, _copy_pipeline)
		_rd.compute_list_bind_uniform_set(cl2, copy_uset, 0)
		_rd.compute_list_set_push_constant(cl2, copy_push, copy_push.size())
		_rd.compute_list_dispatch(cl2, gx, gy, 1)
		_rd.compute_list_end()
