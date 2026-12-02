class_name WeatherController
extends Node3D

## Cycles room mood, lighting, window rays, exterior backdrop, and window rain via [Shift+F7].

const RAIN_SHADER := preload("res://shaders/rain.gdshader")
const BEAM_SHADER := preload("res://shaders/sunbeam.gdshader")

const PRESETS := [
	{
		"name": "Golden Sunset",
		"bg": Color(0.92, 0.64, 0.62),
		"amb_col": Color(0.98, 0.74, 0.68),
		"amb_eng": 0.16,
		"exposure": 0.80,
		"sun_col": Color(1.0, 0.66, 0.60),
		"sun_eng": 0.62,
		"sun_rot": Vector3(-26, -148, 0),
		"fill_scale": 1.15,
		"proj_scale": 0.0,
		"beam_scale": 1.0,
		"sun_shadow": true,
		"mote_bright": 0.0,
		"ray_tint": Color(1.0, 0.78, 0.74),
		"ext_tint": Color(0.95, 0.62, 0.60),
		"mote_col": Color(1.0, 0.82, 0.70, 0.55),
		"rain": false,
		"lamps_on": false,
		# rose haze lifts the shadows to pink and the bloom softens bright windows, like the game's sunset
		"glow_int": 0.5, "glow_bloom": 0.06, "glow_thr": 1.3,
		"adj_sat": 1.0, "adj_con": 1.12,
	},
	{
		"name": "Clear Afternoon",
		"bg": Color(0.48, 0.62, 0.78),
		"amb_col": Color(0.84, 0.90, 1.0),
		"amb_eng": 0.18,
		"exposure": 0.80,
		"sun_col": Color(1.0, 0.96, 0.88),
		"sun_eng": 0.64,
		"sun_rot": Vector3(-48, -142, 0),
		"fill_scale": 1.05,
		"proj_scale": 0.0,
		"beam_scale": 0.6,
		"sun_shadow": true,
		"mote_bright": 0.0,
		"ray_tint": Color(1.0, 0.98, 0.92),
		"ext_tint": Color(0.68, 0.74, 0.82),
		"mote_col": Color(1.0, 0.95, 0.82, 0.50),
		"rain": false,
		"lamps_on": false,
	},
	{
		"name": "Rainy Overcast",
		"bg": Color(0.18, 0.22, 0.28),
		"amb_col": Color(0.48, 0.56, 0.68),
		"amb_eng": 0.12,
		"exposure": 0.76,
		"sun_col": Color(0.62, 0.72, 0.88),
		"sun_eng": 0.08,
		"sun_rot": Vector3(-52, -145, 0),
		"fill_scale": 0.70,
		"proj_scale": 0.0,
		"beam_scale": 0.0,
		"mote_bright": 0.0,
		"ray_tint": Color(0.62, 0.74, 0.90),
		"ext_tint": Color(0.20, 0.24, 0.32),
		"rain": true,
		"lamps_on": true,
	},
	{
		"name": "Cozy Night",
		"bg": Color(0.07, 0.05, 0.17),
		"amb_col": Color(0.46, 0.34, 0.62),
		"amb_eng": 0.14,
		"exposure": 0.90,
		"sun_col": Color(0.64, 0.60, 1.0),
		"sun_eng": 0.30,
		"sun_rot": Vector3(-36, -146, 0),
		"fill_scale": 0.0,
		"proj_scale": 0.0,
		"beam_scale": 0.0,
		"mote_bright": 0.0,
		"ray_tint": Color(0.62, 0.58, 1.0),
		"ext_tint": Color(0.16, 0.12, 0.34),
		"mote_col": Color(0.72, 0.66, 1.0, 0.35),
		"rain": false,
		"lamps_on": true,
		"fog_col": Color(0.34, 0.22, 0.52), "fog_dens": 0.014,
		"glow_int": 0.5, "glow_bloom": 0.06, "glow_thr": 1.3,
		"adj_sat": 1.10, "adj_con": 1.06,
	},
	{
		"name": "Sunset Pure",
		"bg": Color(0.95, 0.52, 0.38),
		"amb_col": Color(0.95, 0.62, 0.58),
		"amb_eng": 0.22,
		"exposure": 0.80,
		"sun_col": Color(1.0, 0.62, 0.36),
		"sun_eng": 1.15,
		"sun_rot": Vector3(-12, 180, 0),
		"fill_scale": 0.9,
		"proj_scale": 0.0,
		"beam_scale": 1.3,
		"sun_shadow": true,
		"mote_bright": 0.0,
		"ray_tint": Color(1.0, 0.62, 0.36),
		"ext_tint": Color(0.95, 0.50, 0.32),
		"mote_col": Color(1.0, 0.70, 0.40, 0.60),
		"rain": false,
		"lamps_on": false,
		"glow_int": 0.5, "glow_bloom": 0.06, "glow_thr": 1.3,
		"adj_sat": 0.95, "adj_con": 1.08,
	},
	{
		"name": "Sunrise",
		"bg": Color(0.95, 0.72, 0.78),
		"amb_col": Color(0.86, 0.76, 0.92),
		"amb_eng": 0.20,
		"exposure": 0.82,
		"sun_col": Color(1.0, 0.82, 0.62),
		"sun_eng": 0.58,
		"sun_rot": Vector3(-15, 180, 0),
		"fill_scale": 0.8,
		"proj_scale": 0.0,
		"beam_scale": 0.9,
		"sun_shadow": true,
		"mote_bright": 0.0,
		"ray_tint": Color(1.0, 0.86, 0.72),
		"ext_tint": Color(0.82, 0.66, 0.78),
		"mote_col": Color(1.0, 0.90, 0.76, 0.50),
		"rain": false,
		"lamps_on": false,
		"glow_int": 0.5, "glow_bloom": 0.06, "glow_thr": 1.3,
		"adj_sat": 0.98, "adj_con": 1.06,
	},
]

const RAIN_SHEETS := [
	{"pos": Vector3(-2.67, 1.73, -4.34), "rot_y": 0.0, "size": Vector2(1.9, 2.0)},
	{"pos": Vector3(1.46, 1.73, -4.34), "rot_y": 0.0, "size": Vector2(1.9, 2.0)},
	{"pos": Vector3(7.65, 1.73, -4.52), "rot_y": 0.0, "size": Vector2(2.0, 2.0)},
	{"pos": Vector3(-8.82, 1.95, -3.28), "rot_y": 0.0, "size": Vector2(2.2, 2.0)},
	{"pos": Vector3(-10.42, 1.73, 0.10), "rot_y": PI * 0.5, "size": Vector2(1.5, 2.0)},
	{"pos": Vector3(-10.42, 1.73, 3.00), "rot_y": PI * 0.5, "size": Vector2(1.5, 2.0)},
]

var current_index := 0

var _env: Environment
var _sun: DirectionalLight3D
var _window_lighting: Node3D
var _electricity: ElectricityManager
var _room_lights_ref := {}
var _base_light_energies := {}
var _room_lamps_ref := {}
var _lamp_defaults := {}
var _street_mats := [] # {mat: StandardMaterial3D, orig: Color}
var _rain_group: Node3D
var _beams: Array[MeshInstance3D] = []
var _beam_mat: ShaderMaterial
var _mote_col := Color(0, 0, 0, 0)
var _beam_motes: Array[CPUParticles3D] = []
var _beam_on := []
var _rain_audio: AudioStreamPlayer
var _rain_pb: AudioStreamGeneratorPlayback
var _lp_l := 0.0
var _lp_r := 0.0


func setup(env: Environment, sun: DirectionalLight3D, wl: Node3D,
		room_lights: Dictionary, room_lamps: Dictionary, house: Node3D,
		electricity: ElectricityManager = null) -> void:
	name = "WeatherController"
	_env = env
	_sun = sun
	_window_lighting = wl
	_electricity = electricity
	_room_lights_ref = room_lights
	_room_lamps_ref = room_lamps

	for r in _room_lights_ref:
		var arr := []
		for l in _room_lights_ref[r]:
			arr.append((l as Light3D).light_energy)
		_base_light_energies[r] = arr
	for r in _room_lamps_ref:
		for lamp in _room_lamps_ref[r]:
			_lamp_defaults[lamp] = bool(lamp.get("_is_on"))

	if house:
		_strip_curtain_and_frame_emission(house)
		for n in house.find_children("QuadStreet*", "", true, false):
			var mi := n as MeshInstance3D
			if mi and mi.mesh and mi.mesh.get_surface_count() > 0:
				var orig := mi.mesh.surface_get_material(0) as StandardMaterial3D
				if orig:
					var dup := orig.duplicate() as StandardMaterial3D
					dup.emission_enabled = true
					mi.set_surface_override_material(0, dup)
					_street_mats.append({"mat": dup, "orig": orig.albedo_color, "orig_em": orig.emission})
		for n in house.find_children("Windows*", "", true, false):
			var wmi := n as MeshInstance3D
			var glass_node := wmi.find_child("*_Glass", false, false) as MeshInstance3D if wmi else null
			if glass_node and glass_node.mesh and glass_node.mesh.get_surface_count() > 0:
				var orig_g := glass_node.mesh.surface_get_material(0) as StandardMaterial3D
				if orig_g:
					var dup_g := orig_g.duplicate() as StandardMaterial3D
					dup_g.emission_enabled = true
					glass_node.set_surface_override_material(0, dup_g)
					_street_mats.append({"mat": dup_g, "orig": orig_g.albedo_color, "orig_em": orig_g.emission})
			elif wmi and wmi.mesh and wmi.mesh.get_surface_count() > 1:
				var orig_g := wmi.mesh.surface_get_material(1) as StandardMaterial3D
				if orig_g:
					var dup_g := orig_g.duplicate() as StandardMaterial3D
					dup_g.emission_enabled = true
					wmi.set_surface_override_material(1, dup_g)
					_street_mats.append({"mat": dup_g, "orig": orig_g.albedo_color, "orig_em": orig_g.emission})


func _strip_curtain_and_frame_emission(house: Node3D) -> void:
	for pat in ["*Curtains*", "Windows*"]:
		for n in house.find_children(pat, "", true, false):
			var mi := n as MeshInstance3D
			if not mi or not mi.mesh:
				continue
			for s in range(mi.mesh.get_surface_count()):
				if pat == "Windows*" and s == 1 and mi.mesh.get_surface_count() > 1:
					continue
				var orig := mi.mesh.surface_get_material(s) as StandardMaterial3D
				if orig and orig.emission_enabled:
					var dup := orig.duplicate() as StandardMaterial3D
					dup.emission_enabled = false
					mi.set_surface_override_material(s, dup)
			for ch in mi.get_children():
				var gmi := ch as MeshInstance3D
				if gmi and gmi.mesh and pat.contains("Curtains"):
					for gs in range(gmi.mesh.get_surface_count()):
						var go := gmi.mesh.surface_get_material(gs) as StandardMaterial3D
						if go and go.emission_enabled:
							var gd := go.duplicate() as StandardMaterial3D
							gd.emission_enabled = false
							gmi.set_surface_override_material(gs, gd)

	_build_rain_sheets()
	_build_rain_audio()
	_build_beams()
	apply_preset(0)



# Soft god-ray shafts: one prism per window, from the pane down to where the light lands on the floor.
func _build_beams() -> void:
	_beam_mat = ShaderMaterial.new()
	_beam_mat.shader = BEAM_SHADER
	for rs in RAIN_SHEETS:
		var mi := MeshInstance3D.new()
		mi.name = "SunBeam"
		mi.material_override = _beam_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_beams.append(mi)
		_beam_motes.append(_make_beam_motes())
		_beam_on.append(false)


func _update_beams(scale: float, tint: Color) -> void:
	if _beams.is_empty():
		return
	var d := (-_sun.global_transform.basis.z).normalized() if _sun else Vector3(0.0, -0.4, 1.0)
	_beam_mat.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	_beam_mat.set_shader_parameter("strength", 0.30 * scale)
	for i in range(RAIN_SHEETS.size()):
		var rs: Dictionary = RAIN_SHEETS[i]
		var rot: float = rs["rot_y"]
		var n := Vector3(sin(rot), 0.0, cos(rot))   # window normal, pointing into the room
		var mi := _beams[i]
		if scale <= 0.0 or d.dot(n) < 0.25 or d.y > -0.05:
			mi.visible = false
			_beam_on[i] = false
			continue
		var c: Vector3 = rs["pos"]
		var sz: Vector2 = rs["size"]
		var r := Vector3(cos(rot), 0.0, -sin(rot)) * sz.x * 0.5
		var u := Vector3.UP * sz.y * 0.5
		var near := [c - r - u, c + r - u, c + r + u, c - r + u]
		var far := []
		for p in near:
			far.append(p + d * minf(p.y / -d.y, 6.0))   # lands on the floor, capped for very low sun
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in range(4):
			var k2 := (k + 1) % 4
			for v in [[near[k], 0.0, 0.0], [near[k2], 1.0, 0.0], [far[k2], 1.0, 1.0], [near[k], 0.0, 0.0], [far[k2], 1.0, 1.0], [far[k], 0.0, 1.0]]:
				st.set_uv(Vector2(v[1], v[2]))
				st.add_vertex(v[0])
		st.generate_normals()
		mi.mesh = st.commit()
		mi.visible = true
		_beam_on[i] = true
		var pts := PackedVector3Array()
		for _k in range(160):
			var a1 := randf()
			var b1 := randf()
			var start: Vector3 = c + (r * (a1 * 2.0 - 1.0)) + (u * (b1 * 2.0 - 1.0))
			var tt := pow(randf(), 1.6)   # denser near the window, thinning toward the floor
			pts.append(start + d * minf(start.y / -d.y, 6.0) * tt)
		_beam_motes[i].emission_points = pts



# Dust motes are emitted only inside each sun shaft (like specks catching the light in real life).
func _make_beam_motes() -> CPUParticles3D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 32
	tex.height = 32
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = tex
	var quad := QuadMesh.new()
	quad.size = Vector2(0.026, 0.026)
	quad.material = mat
	var pt := CPUParticles3D.new()
	pt.name = "BeamMotes"
	pt.mesh = quad
	pt.amount = 36
	pt.lifetime = 9.0
	pt.preprocess = 9.0
	pt.local_coords = false
	pt.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	pt.direction = Vector3(0.3, 1.0, 0.2)
	pt.spread = 180.0
	pt.initial_velocity_min = 0.008
	pt.initial_velocity_max = 0.03
	pt.gravity = Vector3(0.0, -0.003, 0.0)
	pt.scale_amount_min = 0.6
	pt.scale_amount_max = 1.7
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.add_point(0.2, Color(1, 1, 1, 1))
	fade.add_point(0.8, Color(1, 1, 1, 1))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
	pt.color_ramp = fade
	pt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pt.visible = false
	add_child(pt)
	return pt


func _set_motes(p: Dictionary) -> void:
	_mote_col = p.get("mote_col", Color(0, 0, 0, 0))


func _build_rain_sheets() -> void:
	_rain_group = Node3D.new()
	_rain_group.name = "WindowRainSheets"
	_rain_group.visible = false
	add_child(_rain_group)

	var rmat := ShaderMaterial.new()
	rmat.shader = RAIN_SHADER
	for rs in RAIN_SHEETS:
		var q := QuadMesh.new()
		q.size = rs["size"]
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.material_override = rmat
		mi.position = rs["pos"]
		mi.rotation.y = float(rs["rot_y"])
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_rain_group.add_child(mi)


func _build_rain_audio() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050
	gen.buffer_length = 0.25
	_rain_audio = AudioStreamPlayer.new()
	_rain_audio.name = "RainAmbientAudio"
	_rain_audio.stream = gen
	_rain_audio.volume_db = -18.0
	add_child(_rain_audio)


func _process(_delta: float) -> void:
	var cc := get_tree().get_first_node_in_group("curtains")
	for i in range(_beams.size()):
		var shaft_on: bool = _beam_on[i]
		if shaft_on and cc:
			shaft_on = cc.call("closed_near", (RAIN_SHEETS[i] as Dictionary)["pos"]) < 0.55
		_beams[i].visible = shaft_on
		_beam_motes[i].visible = shaft_on and _mote_col.a > 0.0
		_beam_motes[i].color = _mote_col
	if not _rain_group or not _rain_group.visible or not _rain_pb:
		return
	var avail := mini(_rain_pb.get_frames_available(), 1024)
	if avail <= 0:
		return
	var buf := PackedVector2Array()
	buf.resize(avail)
	for i in range(avail):
		var n_l := randf_range(-1.0, 1.0)
		var n_r := randf_range(-1.0, 1.0)
		_lp_l = lerpf(_lp_l, n_l, 0.14)
		_lp_r = lerpf(_lp_r, n_r, 0.14)
		buf[i] = Vector2(_lp_l * 0.26, _lp_r * 0.26)
	_rain_pb.push_buffer(buf)


func cycle_weather() -> String:
	return apply_preset((current_index + 1) % PRESETS.size())


func apply_preset(idx: int) -> String:
	current_index = posmod(idx, PRESETS.size())
	var p: Dictionary = PRESETS[current_index]

	if _env:
		_env.background_color = p["bg"]
		_env.ambient_light_color = p["amb_col"]
		_env.ambient_light_energy = float(p["amb_eng"])
		_env.tonemap_exposure = float(p["exposure"])
		_env.fog_enabled = p.has("fog_col")
		if _env.fog_enabled:
			_env.fog_light_color = p["fog_col"]
			_env.fog_density = float(p["fog_dens"])
			_env.fog_sky_affect = 0.0
		_env.glow_intensity = float(p.get("glow_int", 0.32))
		_env.glow_bloom = float(p.get("glow_bloom", 0.06))
		_env.glow_hdr_threshold = float(p.get("glow_thr", 1.12))
		_env.adjustment_enabled = p.has("adj_sat")
		_env.adjustment_saturation = float(p.get("adj_sat", 1.0))
		_env.adjustment_contrast = float(p.get("adj_con", 1.0))
	if _sun:
		_sun.light_color = p["sun_col"]
		_sun.light_energy = float(p["sun_eng"])
		_sun.rotation_degrees = p["sun_rot"]
		_sun.shadow_enabled = bool(p.get("sun_shadow", false))
		if _sun.shadow_enabled:
			_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			_sun.directional_shadow_split_1 = 0.12
			_sun.directional_shadow_split_2 = 0.30
			_sun.directional_shadow_split_3 = 0.60
			_sun.directional_shadow_blend_splits = true
			_sun.directional_shadow_max_distance = 14.0
			_sun.light_angular_distance = 0.0
			_sun.shadow_bias = 0.03
			_sun.shadow_normal_bias = 0.8
			_sun.shadow_blur = 1.5

	_update_beams(float(p["beam_scale"]), p["ray_tint"] as Color)
	_set_motes(p)

	var fscale := float(p["fill_scale"])
	if _electricity:
		_electricity.set_day_fill_scale(fscale)
	else:
		for r in _room_lights_ref:
			var ls: Array = _room_lights_ref[r]
			var bs: Array = _base_light_energies.get(r, [])
			for i in range(mini(ls.size(), bs.size())):
				(ls[i] as Light3D).light_energy = float(bs[i]) * fscale

	if _window_lighting and _window_lighting.has_method("set_weather_scale"):
		_window_lighting.set_weather_scale(
			float(p["proj_scale"]), float(p["beam_scale"]),
			float(p["mote_bright"]), p["ray_tint"] as Color
		)

	var etint: Color = p["ext_tint"]
	for sm in _street_mats:
		var m := sm["mat"] as StandardMaterial3D
		var oc: Color = sm["orig"]
		m.albedo_color = Color(oc.r * etint.r, oc.g * etint.g, oc.b * etint.b, oc.a)
		if sm.has("orig_em"):
			var oe: Color = sm["orig_em"]
			m.emission = Color(oe.r * etint.r, oe.g * etint.g, oe.b * etint.b)
			m.emission_energy_multiplier = 0.72 if current_index != 3 else 0.35

	var is_rain := bool(p["rain"])
	if _rain_group:
		_rain_group.visible = is_rain
	if _rain_audio:
		if is_rain and is_inside_tree():
			if not _rain_audio.playing:
				_rain_audio.play()
			_rain_pb = _rain_audio.get_stream_playback() as AudioStreamGeneratorPlayback
		else:
			_rain_pb = null
			if _rain_audio.playing:
				_rain_audio.stop()

	var auto_lamps := bool(p["lamps_on"])
	for r in _room_lamps_ref:
		for lamp in _room_lamps_ref[r]:
			if lamp.has_method("set_lit"):
				var lit: bool = true if auto_lamps else bool(_lamp_defaults.get(lamp, false))
				lamp.call("set_lit", lit)

	return str(p["name"])
