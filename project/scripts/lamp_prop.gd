extends Node3D

const SFX_LAMP_CLICK := "res://assets/audio/ui_click.ogg"

var _label := "Lamp"
var _is_on := true
var _powered := true
var _light: OmniLight3D
var _click_player: AudioStreamPlayer3D
var _click_stream: AudioStream
var _room_visible := true
var _shade_mat: StandardMaterial3D
var _shade_color := Color(1.0, 0.82, 0.56)
var _shade_energy := 0.85


func setup(label: String, lamp_pos: Vector3, light_color: Color, energy: float, rng: float,
		start_on: bool = true, shade_mesh: MeshInstance3D = null) -> void:
	_label = label
	_is_on = start_on
	_shade_color = light_color
	position = lamp_pos

	_light = OmniLight3D.new()
	_light.position = Vector3(0.0, 0.08, 0.0)
	_light.light_color = light_color
	_light.light_energy = energy
	_light.omni_range = rng
	_light.omni_attenuation = 0.85
	_light.shadow_enabled = false
	add_child(_light)

	if shade_mesh and shade_mesh.mesh and shade_mesh.mesh.get_surface_count() > 0:
		var orig := shade_mesh.mesh.surface_get_material(0) as StandardMaterial3D
		if orig:
			_shade_mat = orig.duplicate() as StandardMaterial3D
			shade_mesh.set_surface_override_material(0, _shade_mat)
	_sync_light()

	# Non-blocking interaction target on layer 2 (player interact_ray checks layers 1|2)
	var body := StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.24
	col.shape = sph
	body.add_child(col)
	add_child(body)

	_build_click_sound()


func _sync_light() -> void:
	var lit := _is_on and _powered
	if _light:
		_light.visible = lit and _room_visible
	if _shade_mat:
		_shade_mat.emission_enabled = lit
		if lit:
			_shade_mat.emission = _shade_color
			_shade_mat.emission_energy_multiplier = _shade_energy


func set_room_visible(vis: bool) -> void:
	_room_visible = vis
	_sync_light()


func set_powered(ok: bool) -> void:
	_powered = ok
	_sync_light()


func set_lit(on: bool) -> void:
	_is_on = on
	_sync_light()


func get_prompt() -> String:
	if not _powered:
		return "[E] %s Switch (No Power)" % _label
	return ("[E] Turn off %s" if _is_on else "[E] Turn on %s") % _label


func interact() -> void:
	_is_on = not _is_on
	_sync_light()
	if _click_player and _click_stream:
		_click_player.stream = _click_stream
		_click_player.pitch_scale = 1.04 if (_is_on and _powered) else 0.78
		_click_player.play()


func interact_from(_actor: Node) -> void:
	interact()


func _exit_tree() -> void:
	if _click_player:
		_click_player.stop()
		_click_player.stream = null
	_click_stream = null


func _build_click_sound() -> void:
	if ResourceLoader.exists(SFX_LAMP_CLICK):
		_click_stream = load(SFX_LAMP_CLICK) as AudioStream

	_click_player = AudioStreamPlayer3D.new()
	_click_player.volume_db = -7.0
	_click_player.max_distance = 5.0
	add_child(_click_player)
