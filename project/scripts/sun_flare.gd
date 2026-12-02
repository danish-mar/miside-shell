class_name SunFlare
extends CanvasLayer

## True sun-ray-through-window optical lens flare (only fires when in the sun ray & looking toward the sun).

const SHADER := preload("res://shaders/sun_flare.gdshader")

var _sun: DirectionalLight3D
var _player: Node
var _weather: Node
var _rect: ColorRect
var _mat: ShaderMaterial
var _intensity := 0.0
var _cur_uv := Vector2(0.5, 0.5)


func setup(sun: DirectionalLight3D, player: Node, weather: Node) -> void:
	_sun = sun
	_player = player
	_weather = weather
	layer = 4

	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_rect.material = _mat
	add_child(_rect)


func _process(delta: float) -> void:
	if not _mat or not _sun:
		return
	var cam := get_viewport().get_camera_3d()
	if not cam:
		_set_intensity(0.0, delta)
		return

	if _player and _player.has_method("is_ui_locked") and bool(_player.call("is_ui_locked")):
		_set_intensity(0.0, delta)
		return

	var sun_energy := _sun.light_energy
	if sun_energy <= 0.08 or not _sun.visible:
		_set_intensity(0.0, delta)
		return
	if _weather and _weather.get("PRESETS") is Array:
		var presets: Array = _weather.get("PRESETS")
		var idx := int(_weather.get("current_index"))
		if idx >= 0 and idx < presets.size() and not bool(presets[idx].get("sun_shadow", true)):
			_set_intensity(0.0, delta)
			return

	var vp_size := get_viewport().get_visible_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		return

	# DirectionalLight3D shines along -basis.z, so +basis.z points toward the sun in the sky.
	var sun_dir := _sun.global_transform.basis.z.normalized()
	var cam_pos := cam.global_position
	var cam_fwd := -cam.global_transform.basis.z.normalized()

	# Must actually be looking toward the sun direction (within ~48 degrees).
	var view_dot := cam_fwd.dot(sun_dir)
	if view_dot <= 0.66:
		_set_intensity(0.0, delta)
		return

	var sp := cam.unproject_position(cam_pos + sun_dir * 60.0)
	var suv := sp / vp_size
	var edge_x := minf(smoothstep(-0.15, 0.08, suv.x), smoothstep(1.15, 0.92, suv.x))
	var edge_y := minf(smoothstep(-0.15, 0.08, suv.y), smoothstep(1.15, 0.92, suv.y))
	var edge_fade := edge_x * edge_y
	if edge_fade <= 0.001:
		_set_intensity(0.0, delta)
		return

	# True ray-through-window test: does cam_pos + sun_dir * t pass through a window opening in our room?
	var win_pass := _ray_passes_window(cam_pos, sun_dir)
	if win_pass <= 0.001:
		_set_intensity(0.0, delta)
		return

	var align := smoothstep(0.66, 0.97, view_dot)
	var target := win_pass * align * edge_fade * clampf(sun_energy * 1.25, 0.0, 0.95)

	_cur_uv = suv
	_mat.set_shader_parameter("sun_uv", _cur_uv)
	_mat.set_shader_parameter("aspect", vp_size.x / vp_size.y)
	_mat.set_shader_parameter("sun_color", Vector3(_sun.light_color.r, _sun.light_color.g, _sun.light_color.b))
	_set_intensity(target, delta)


func _ray_passes_window(cam_pos: Vector3, sun_dir: Vector3) -> float:
	var best := 0.0
	for rs in WeatherController.RAIN_SHEETS:
		var win_pos: Vector3 = rs["pos"]
		var rot: float = rs["rot_y"]
		var sz: Vector2 = rs["size"]
		var out_n := -Vector3(sin(rot), 0.0, cos(rot))
		if not _same_room_wing(cam_pos.x, win_pos.x):
			continue
		var denom := sun_dir.dot(out_n)
		if denom <= 0.15:
			continue
		var t := (win_pos - cam_pos).dot(out_n) / denom
		if t <= 0.1 or t > 10.0:
			continue
		var hit_pt := cam_pos + sun_dir * t
		var right_w := Vector3(cos(rot), 0.0, -sin(rot))
		var u_norm := absf((hit_pt - win_pos).dot(right_w)) / maxf(sz.x * 0.46, 0.1)
		var v_norm := absf(hit_pt.y - win_pos.y) / maxf(sz.y * 0.46, 0.1)
		var edge := maxf(u_norm, v_norm)
		var pass_w := 1.0 - smoothstep(0.65, 1.05, edge)
		best = maxf(best, pass_w)
	return best


func _same_room_wing(cam_x: float, win_x: float) -> bool:
	return _wing_id(cam_x) == _wing_id(win_x)


func _wing_id(px: float) -> int:
	if px < -5.15:
		return 0
	if px < 4.15:
		return 1
	if px < 11.15:
		return 2
	return 3


func _set_intensity(target: float, delta: float) -> void:
	var dt := clampf(delta / maxf(Engine.time_scale, 0.001), 0.0, 0.1)
	_intensity = lerpf(_intensity, target, 1.0 - exp(-14.0 * dt))
	_mat.set_shader_parameter("intensity", _intensity)
