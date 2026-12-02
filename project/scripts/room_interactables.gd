class_name RoomInteractables
extends Node3D

## Wires interactive Bedroom, Bathroom, Living Room AC, and Kitchen appliances/fixtures,
## plus realistic procedural 3D spatial sound effects and power-grid coupling.

const SMALL_PROP_SCRIPT := preload("res://scripts/small_prop.gd")


class PowerNoiseFixture:
	extends StaticBody3D

	var kind := "ac" # "ac" | "hood" | "washer" | "vent" | "stove" | "faucet" | "shower" | "toilet" | "vanity_mirror" | "simple"
	var prop_label := "Device"
	var circuit_name := "main"
	var needs_power := true
	var is_on := false

	var _electricity: ElectricityManager
	var _led_mat: StandardMaterial3D
	var _fx_nodes: Array[Node3D] = []
	var _fx_mats: Array[StandardMaterial3D] = []
	var _light: OmniLight3D
	var _target_mesh: MeshInstance3D
	var _base_target_pos := Vector3.ZERO
	var _audio: AudioStreamPlayer3D
	var _pb: AudioStreamGeneratorPlayback
	var _chime_timer := 0.0
	var _chime_on := true
	var _spin_level := 0.0
	var _flush_timer := 0.0
	var _phase := 0.0
	var _lp := 0.0
	var _t := 0.0
	var _occluded := false

	func setup(cfg: Dictionary, electricity: ElectricityManager) -> void:
		kind = str(cfg.get("kind", "simple"))
		prop_label = str(cfg.get("label", "Device"))
		circuit_name = str(cfg.get("circuit", "main"))
		needs_power = bool(cfg.get("needs_power", true))
		_electricity = electricity
		name = "Fixture_" + prop_label.replace(" ", "")
		position = cfg.get("pos", Vector3.ZERO) as Vector3
		collision_layer = 2
		collision_mask = 0

		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = cfg.get("col_size", Vector3(0.4, 0.4, 0.4)) as Vector3
		col.shape = bs
		add_child(col)

		_target_mesh = cfg.get("target_mesh", null) as MeshInstance3D
		if _target_mesh:
			_base_target_pos = _target_mesh.position

		_build_fx(cfg)
		_build_audio()

		if _electricity and needs_power and not _electricity.power_changed.is_connected(_on_power_changed):
			_electricity.power_changed.connect(_on_power_changed)
		_sync_visuals()

	func _build_fx(cfg: Dictionary) -> void:
		if kind == "ac":
			var led_s := SphereMesh.new()
			led_s.radius = 0.011
			led_s.height = 0.022
			_led_mat = StandardMaterial3D.new()
			_led_mat.albedo_color = Color(0.18, 0.22, 0.24)
			var led := MeshInstance3D.new()
			led.mesh = led_s
			led.material_override = _led_mat
			led.position = Vector3(0.42, -0.08, -0.145)
			led.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(led)

			var louvre := BoxMesh.new()
			louvre.size = Vector3(0.92, 0.018, 0.04)
			var lmat := StandardMaterial3D.new()
			lmat.albedo_color = Color(0.92, 0.94, 0.98)
			var lmi := MeshInstance3D.new()
			lmi.mesh = louvre
			lmi.material_override = lmat
			lmi.position = Vector3(0.0, -0.15, -0.12)
			lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(lmi)
			_fx_nodes.append(lmi)

			var bmat := StandardMaterial3D.new()
			bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			bmat.albedo_color = Color(0.84, 0.94, 1.0, 0.22)
			for i in range(4):
				var ribbon := MeshInstance3D.new()
				var q := BoxMesh.new()
				q.size = Vector3(0.16, 0.008, 0.08)
				ribbon.mesh = q
				ribbon.material_override = bmat
				ribbon.position = Vector3(-0.32 + float(i) * 0.21, -0.22, -0.14)
				ribbon.visible = false
				ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(ribbon)
				_fx_nodes.append(ribbon)

		elif kind == "hood":
			_light = OmniLight3D.new()
			_light.position = Vector3(0.0, -0.18, 0.0)
			_light.light_color = Color(1.0, 0.92, 0.78)
			_light.light_energy = 0.85
			_light.omni_range = 3.2
			_light.visible = false
			add_child(_light)

		elif kind == "vanity_mirror":
			_light = OmniLight3D.new()
			_light.position = Vector3(-0.22, 0.02, 0.0)
			_light.light_color = Color(1.0, 0.92, 0.84)
			_light.light_energy = 0.65
			_light.omni_range = 2.8
			_light.visible = false
			add_child(_light)
			var strip := BoxMesh.new()
			strip.size = Vector3(0.015, 0.56, 0.03)
			var sm := StandardMaterial3D.new()
			sm.albedo_color = Color(1.0, 0.94, 0.86)
			for sz in [-0.21, 0.21]:
				var mi := MeshInstance3D.new()
				mi.mesh = strip
				mi.material_override = sm
				mi.position = Vector3(-0.09, 0.0, sz)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mi)
				_fx_mats.append(sm)

		elif kind == "stove":
			var cm := CylinderMesh.new()
			cm.top_radius = 0.105
			cm.bottom_radius = 0.105
			cm.height = 0.008
			var smat := StandardMaterial3D.new()
			smat.albedo_color = Color(0.95, 0.34, 0.12)
			smat.emission_enabled = true
			smat.emission = Color(1.0, 0.35, 0.10)
			smat.emission_energy_multiplier = 1.65
			var ring := MeshInstance3D.new()
			ring.mesh = cm
			ring.material_override = smat
			ring.position = cfg.get("fx_offset", Vector3(0.0, 0.04, 0.0)) as Vector3
			ring.visible = false
			ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(ring)
			_fx_nodes.append(ring)

		elif kind == "washer":
			var ls := SphereMesh.new()
			ls.radius = 0.011
			ls.height = 0.022
			_led_mat = StandardMaterial3D.new()
			_led_mat.albedo_color = Color(0.18, 0.20, 0.22)
			var led := MeshInstance3D.new()
			led.mesh = ls
			led.material_override = _led_mat
			led.position = Vector3(0.355, 0.32, -0.26)
			led.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(led)

		elif kind == "faucet" or kind == "shower":
			var wmat := StandardMaterial3D.new()
			wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			wmat.albedo_color = Color(0.72, 0.88, 1.0, 0.56)
			wmat.roughness = 0.10
			var cnt := 1 if kind == "faucet" else 5
			for i in range(cnt):
				var stream := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.011 if kind == "faucet" else 0.007
				cm.bottom_radius = 0.015 if kind == "faucet" else 0.009
				cm.height = 0.24 if kind == "faucet" else 1.55
				stream.mesh = cm
				stream.material_override = wmat
				var ox := 0.0 if kind == "faucet" else (float(i % 3) - 1.0) * 0.085
				var oz := 0.0 if kind == "faucet" else (float(i / 3) - 0.5) * 0.085
				stream.position = (cfg.get("fx_offset", Vector3(0.0, -0.14, 0.0)) as Vector3) + Vector3(ox, 0.0, oz)
				stream.visible = false
				stream.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(stream)
				_fx_nodes.append(stream)

	func _build_audio() -> void:
		if kind == "simple":
			_audio = AudioStreamPlayer3D.new()
			_audio.stream = load("res://assets/audio/ui_click.ogg") as AudioStream
			_audio.max_distance = 6.0
			_audio.volume_db = -8.0
			add_child(_audio)
			return
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = 22050
		gen.buffer_length = 0.25
		_audio = AudioStreamPlayer3D.new()
		_audio.name = "SpatialFixtureAudio"
		_audio.stream = gen
		if kind == "washer":   # real recording, looped while the machine runs
			var wash := load("res://assets/audio/washing_machine.mp3") as AudioStreamMP3
			wash.loop = true
			_audio.stream = wash
		_audio.max_distance = 11.5 if kind == "ac" else 8.5
		_audio.unit_size = 2.4
		_audio.attenuation_filter_cutoff_hz = 6500.0
		_audio.volume_db = -7.0 if kind == "ac" else (-4.0 if kind == "washer" else -10.0)
		add_child(_audio)

	func set_occluded(occ: bool) -> void:
		_occluded = occ
		if _audio and kind != "simple":
			var base_db := -7.0 if kind == "ac" else -10.0
			_audio.volume_db = (base_db - 12.0) if occ else base_db
			_audio.attenuation_filter_cutoff_hz = 950.0 if occ else 6500.0

	func is_powered() -> bool:
		if not needs_power or not _electricity:
			return true
		var need_app := (kind == "ac" or kind == "hood" or kind == "washer" or kind == "stove")
		return _electricity.is_circuit_powered(circuit_name) and (not need_app or _electricity.is_circuit_powered("appliances"))

	func _on_power_changed(_c: String) -> void:
		if not is_powered() and is_on:
			is_on = false
			_chime_timer = 0.0
			_sync_visuals()
		else:
			_sync_visuals()

	func _held_cup() -> SmallProp:
		var pl := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
		if pl:
			var h = pl.get("_held_small")
			if h and is_instance_valid(h) and h is SmallProp and (h as SmallProp).action_mode == "coffee":
				return h as SmallProp
		return null

	func accepts_item(item) -> bool:
		return kind == "faucet" and item is SmallProp and (item as SmallProp).action_mode == "coffee"

	func get_prompt() -> String:
		var cup := _held_cup()
		if kind == "faucet" and cup:
			return ("[E] Pour Out %s" if cup.liquid_kind == "coffee" else "[E] Fill %s With Water") % cup.prop_label
		if needs_power and not is_powered():
			return "[%s — No Electricity]" % prop_label
		match kind:
			"toilet":
				return "[E] Flush Toilet" if _flush_timer <= 0.0 else "Flushing Toilet..."
			"simple":
				return "[E] Check %s" % prop_label if ("Bin" in prop_label or "Backpack" in prop_label) else "[E] Inspect %s" % prop_label
			"ac":
				return "[E] Turn %s Air Conditioner" % ("Off" if is_on else "On")
			"washer":
				return "[E] %s Washing Machine" % ("Stop" if is_on else "Start")
			_:
				return "[E] Turn %s %s" % ["Off" if is_on else "On", prop_label]

	func interact() -> void:
		if needs_power and not is_powered():
			var p := get_tree().get_first_node_in_group("player")
			if p and p.has_method("show_toast"):
				p.call("show_toast", "No Electricity — check Breaker Panel")
			return
		if kind == "simple":
			if is_inside_tree() and _audio and _audio.stream:
				_audio.pitch_scale = randf_range(0.92, 1.12)
				_audio.play()
			if _target_mesh and is_inside_tree():
				var tw := create_tween()
				tw.tween_property(_target_mesh, "rotation_degrees:z", 6.0, 0.08)
				tw.tween_property(_target_mesh, "rotation_degrees:z", 0.0, 0.14)
			var msg := "All clear."
			if "Mirror" in prop_label: msg = "Mirror wiped clean."
			elif "Backpack" in prop_label: msg = "Packed with notebooks and pens."
			elif "Trash" in prop_label: msg = "Just crumpled scratch paper."
			var pl := get_tree().get_first_node_in_group("player")
			if pl and pl.has_method("show_toast"):
				pl.call("show_toast", msg)
			return

		if kind == "toilet":
			is_on = true
			_flush_timer = 3.0
			if _audio and is_inside_tree():
				_audio.play()
				_pb = _audio.get_stream_playback() as AudioStreamGeneratorPlayback
			return

		is_on = not is_on
		if kind == "ac":
			_chime_timer = 0.28
			_chime_on = is_on
		_ensure_audio_running()
		_sync_visuals()

	func interact_from(actor: Node) -> void:
		var cup := _held_cup() if kind == "faucet" else null
		if cup:
			if cup.liquid_kind == "coffee" or cup.liquid_level > 0.95:
				cup.pour_out()
				_play_synth_splash()
			else:
				cup.set_liquid("water", 1.0)
				_play_synth_splash()
			return
		interact()

	func _play_synth_splash() -> void:
		if _audio and is_inside_tree():
			_audio.play()
			var pb := _audio.get_stream_playback() as AudioStreamGeneratorPlayback
			if pb:
				var buf := PackedVector2Array()
				var n := mini(pb.get_frames_available(), 5000)
				buf.resize(n)
				var lp := 0.0
				for i in range(n):
					lp = lerpf(lp, randf_range(-1.0, 1.0), 0.3)
					var env := sin(float(i) / float(maxi(n, 1)) * PI)
					buf[i] = Vector2(lp * env * 0.3, lp * env * 0.3)
				pb.push_buffer(buf)

	func _ensure_audio_running() -> void:
		if not _audio or kind == "simple" or not is_inside_tree():
			return
		var need_stream := is_on or _spin_level > 0.02 or _chime_timer > 0.0 or _flush_timer > 0.0
		if need_stream:
			if not _audio.playing:
				_audio.play()
			_pb = _audio.get_stream_playback() as AudioStreamGeneratorPlayback

	func _sync_visuals() -> void:
		var active := is_on and is_powered()
		if _light:
			_light.visible = active
		if _led_mat:
			_led_mat.emission_enabled = active
			if active:
				var col := Color(0.26, 0.88, 0.96) if kind == "ac" else Color(0.24, 0.92, 0.55)
				_led_mat.albedo_color = col
				_led_mat.emission = col
				_led_mat.emission_energy_multiplier = 1.4
			else:
				_led_mat.albedo_color = Color(0.18, 0.20, 0.22)
		for i in range(_fx_nodes.size()):
			if kind == "ac" and i == 0:
				continue
			_fx_nodes[i].visible = active
		for sm in _fx_mats:
			sm.emission_enabled = active
			if active:
				sm.emission = Color(1.0, 0.92, 0.82)
				sm.emission_energy_multiplier = 1.25

	func _process(delta: float) -> void:
		_t += delta
		var active := is_on and is_powered()

		if kind == "ac":
			_spin_level = lerpf(_spin_level, 1.0 if active else 0.0, clampf(delta * 1.4, 0.0, 1.0))
			if _fx_nodes.size() >= 1:
				_fx_nodes[0].rotation_degrees.x = lerpf(8.0, 42.0 + sin(_t * 0.9) * 14.0, _spin_level)
			for i in range(1, _fx_nodes.size()):
				var ph := fmod(_t * 0.95 + float(i) * 0.25, 1.0)
				_fx_nodes[i].position = Vector3(-0.32 + float(i - 1) * 0.21, -0.22 - ph * 0.42, -0.14 - ph * 0.35)
		elif kind == "washer":
			_spin_level = lerpf(_spin_level, 1.0 if active else 0.0, clampf(delta * 1.6, 0.0, 1.0))
			if _target_mesh:
				_target_mesh.position = _base_target_pos + (Vector3(sin(_t * 48.0) * 0.004, cos(_t * 44.0) * 0.002, 0.0) if active else Vector3.ZERO)
		elif kind == "vent" or kind == "hood":
			_spin_level = lerpf(_spin_level, 1.0 if active else 0.0, clampf(delta * 2.2, 0.0, 1.0))
			if kind == "vent" and _target_mesh and active:
				_target_mesh.position = _base_target_pos + Vector3(0.0, sin(_t * 36.0) * 0.001, 0.0)
		elif kind == "faucet" or kind == "shower":
			_spin_level = 1.0 if active else 0.0
			if active:
				for i in range(_fx_nodes.size()):
					_fx_nodes[i].scale.x = 0.9 + 0.18 * sin(_t * 24.0 + float(i) * 1.7)
		elif kind == "stove":
			_spin_level = 0.45 if active else 0.0
		elif kind == "toilet":
			if _flush_timer > 0.0:
				_flush_timer = maxf(_flush_timer - delta, 0.0)
				_spin_level = clampf(_flush_timer * 0.85, 0.0, 1.0)
				if _flush_timer <= 0.0:
					is_on = false
			else:
				_spin_level = 0.0

		if _chime_timer > 0.0:
			_chime_timer = maxf(_chime_timer - delta, 0.0)

		if _audio and kind != "simple":
			var running := active or _spin_level > 0.015 or _chime_timer > 0.0
			if running:
				_ensure_audio_running()
				_fill_synth_audio(delta)
			elif _audio.playing:
				_audio.stop()
				_pb = null

	func _fill_synth_audio(_delta: float) -> void:
		if not _pb:
			return
		var avail := mini(_pb.get_frames_available(), 768)
		if avail <= 0:
			return
		var buf := PackedVector2Array()
		buf.resize(avail)
		for i in range(avail):
			var n := randf_range(-1.0, 1.0)
			var lp_k := 0.10 if (kind == "ac" or kind == "hood" or kind == "vent") else 0.24
			_lp = lerpf(_lp, n, lp_k)
			var sample := 0.0
			if kind == "ac":
				_phase += TAU * 108.0 / 22050.0
				sample = (_lp * 0.28 + sin(_phase) * 0.045 + sin(_phase * 1.75) * 0.025) * _spin_level
				if _chime_timer > 0.0:
					var cf := (980.0 if _chime_timer < 0.14 else 740.0) if _chime_on else (620.0 if _chime_timer < 0.14 else 880.0)
					sample += sin(_t * TAU * cf + float(i) * TAU * cf / 22050.0) * 0.18
			elif kind == "washer":
				_phase += TAU * 56.0 / 22050.0
				var slosh := 0.5 + 0.5 * sin(_t * 4.5)
				sample = (_lp * (0.14 + 0.18 * slosh) + sin(_phase) * 0.07) * _spin_level
			elif kind == "faucet" or kind == "shower" or kind == "toilet":
				sample = (_lp * 0.30 + (n - _lp) * 0.10) * _spin_level
			elif kind == "stove":
				sample = _lp * 0.12 * _spin_level
			else:
				_phase += TAU * 88.0 / 22050.0
				sample = (_lp * 0.22 + sin(_phase) * 0.04) * _spin_level
			buf[i] = Vector2(sample, sample)
		_pb.push_buffer(buf)


var _fixtures: Array[PowerNoiseFixture] = []
var _room_fx := {"main": [], "kitchen": [], "bedroom": [], "bathroom": []}


func setup(house: Node3D, electricity: ElectricityManager, out_small_props: Array) -> void:
	name = "RoomInteractables"
	if not house:
		return

	var main_room := house.find_child("Main", true, false) as Node3D
	var kitchen_room := house.find_child("Kitchen", true, false) as Node3D
	var bedroom_room := house.find_child("Bedroom", true, false) as Node3D
	var bathroom_room := house.find_child("Toilet*", true, false) as Node3D

	# Living Room AC (Conder)
	_add_fx(main_room, "main", {
		"kind": "ac", "label": "Air Conditioner", "circuit": "main",
		"pos": Vector3(-3.48, 2.70, 2.87), "col_size": Vector3(1.18, 0.42, 0.34),
	}, electricity)

	# Kitchen Faucet, Range Hood, Electric Burner
	_add_fx(kitchen_room, "kitchen", {
		"kind": "faucet", "label": "Kitchen Faucet", "circuit": "kitchen", "needs_power": false,
		"pos": Vector3(-8.82, 1.06, -2.62), "col_size": Vector3(0.32, 0.36, 0.32),
		"fx_offset": Vector3(0.0, -0.10, 0.10),
	}, electricity)
	_add_fx(kitchen_room, "kitchen", {
		"kind": "hood", "label": "Range Hood", "circuit": "kitchen",
		"pos": Vector3(-5.83, 2.02, -2.50), "col_size": Vector3(0.95, 0.32, 0.90),
	}, electricity)
	_add_fx(kitchen_room, "kitchen", {
		"kind": "stove", "label": "Stove Burner", "circuit": "kitchen",
		"pos": Vector3(-5.98, 0.98, -2.28), "col_size": Vector3(0.36, 0.12, 0.36),
		"fx_offset": Vector3(0.0, -0.02, 0.0),
	}, electricity)

	# Bathroom Sink Faucet, Shower, Toilet, Washing Machine, Exhaust Vent
	_add_fx(bathroom_room, "bathroom", {
		"kind": "faucet", "label": "Bathroom Faucet", "circuit": "bathroom", "needs_power": false,
		"pos": Vector3(12.75, 1.08, -1.35), "col_size": Vector3(0.30, 0.32, 0.32),
		"fx_offset": Vector3(0.0, -0.10, 0.12),
	}, electricity)
	_add_fx(bathroom_room, "bathroom", {
		"kind": "shower", "label": "Shower", "circuit": "bathroom", "needs_power": false,
		"pos": Vector3(14.13, 1.50, -0.73), "col_size": Vector3(1.25, 1.40, 1.25),
		"fx_offset": Vector3(0.0, 0.05, 0.0),
	}, electricity)
	_add_fx(bathroom_room, "bathroom", {
		"kind": "toilet", "label": "Toilet", "circuit": "bathroom", "needs_power": false,
		"pos": Vector3(14.44, 0.65, 2.03), "col_size": Vector3(0.76, 0.85, 0.78),
	}, electricity)
	var wash_mi := house.find_child("WashMachine", true, false) as MeshInstance3D
	_add_fx(bathroom_room, "bathroom", {
		"kind": "washer", "label": "Washing Machine", "circuit": "bathroom",
		"pos": Vector3(11.69, 0.62, 1.83), "col_size": Vector3(0.72, 1.05, 0.88),
		"target_mesh": wash_mi,
	}, electricity)
	var vent_mi := house.find_child("VentsCap", true, false) as MeshInstance3D
	_add_fx(bathroom_room, "bathroom", {
		"kind": "vent", "label": "Bathroom Exhaust Vent", "circuit": "bathroom",
		"pos": Vector3(12.42, 0.45, 2.47), "col_size": Vector3(0.68, 0.68, 0.14),
		"target_mesh": vent_mi,
	}, electricity)

	# Bedroom fixtures (Vanity Mirror Light, Full Mirror, Backpack, Trash Bin)
	_add_fx(bedroom_room, "bedroom", {
		"kind": "vanity_mirror", "label": "Vanity Mirror Light", "circuit": "bedroom",
		"pos": Vector3(10.88, 1.30, -0.98), "col_size": Vector3(0.24, 0.64, 0.48),
	}, electricity)
	var bmir := house.find_child("Bedroom Mirror", true, false) as MeshInstance3D
	_add_fx(bedroom_room, "bedroom", {
		"kind": "simple", "label": "Full-Length Mirror", "circuit": "bedroom", "needs_power": false,
		"pos": Vector3(9.64, 1.05, -3.72), "col_size": Vector3(0.58, 1.80, 0.40),
		"target_mesh": bmir,
	}, electricity)
	var pack := house.find_child("SchoolBag", true, false) as MeshInstance3D
	_add_fx(bedroom_room, "bedroom", {
		"kind": "simple", "label": "Backpack", "circuit": "bedroom", "needs_power": false,
		"pos": Vector3(10.11, 1.14, 2.66), "col_size": Vector3(0.46, 0.34, 0.42),
		"target_mesh": pack,
	}, electricity)
	var bin_mi := house.find_child("Bedroom TrashBucket", true, false) as MeshInstance3D
	_add_fx(bedroom_room, "bedroom", {
		"kind": "simple", "label": "Trash Bin", "circuit": "bedroom", "needs_power": false,
		"pos": Vector3(6.59, 0.25, -3.59), "col_size": Vector3(0.34, 0.50, 0.34),
		"target_mesh": bin_mi,
	}, electricity)

	# Carryable SmallProps in Bathroom & Bedroom (can be carried & stored in drawers!)
	for sp in [
		["BathDuck", "Rubber Duck", "bathroom", "duck"],
		["ToothBrushesCup", "Toothbrush Cup", "bathroom", "brush"],
		["BathroomSinkCup", "Rinse Cup", "bathroom", "drink"],
		["Teddy", "Teddy Bear", "bedroom", "teddy"],
		["Bag", "Tote Bag", "bedroom", ""],
	]:
		var mi := house.find_child(str(sp[0]), true, false) as MeshInstance3D
		if mi and mi.mesh:
			var prop := SMALL_PROP_SCRIPT.new() as SmallProp
			prop.setup(mi, str(sp[1]), str(sp[2]), str(sp[3]))
			add_child(prop)
			out_small_props.append(prop)

	_spawn_procedural_bottles(bathroom_room, bedroom_room, out_small_props)


func _spawn_procedural_bottles(bathroom_room: Node3D, bedroom_room: Node3D, out_small_props: Array) -> void:
	# Liquid Hand Soap on Bathroom Sink
	var soap_root := Node3D.new()
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.62, 0.88, 0.90)
	sm.roughness = 0.22
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.95, 0.95, 0.96)
	var b1 := CylinderMesh.new()
	b1.top_radius = 0.032
	b1.bottom_radius = 0.036
	b1.height = 0.11
	var mi1 := MeshInstance3D.new()
	mi1.mesh = b1
	mi1.material_override = sm
	mi1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	soap_root.add_child(mi1)
	var spout := BoxMesh.new()
	spout.size = Vector3(0.014, 0.016, 0.045)
	var sp_mi := MeshInstance3D.new()
	sp_mi.mesh = spout
	sp_mi.material_override = pm
	sp_mi.position = Vector3(0.0, 0.068, 0.012)
	sp_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	soap_root.add_child(sp_mi)

	var soap := SMALL_PROP_SCRIPT.new() as SmallProp
	soap.setup_node(soap_root, Vector3(0.038, 0.065, 0.038), Vector3(13.06, 1.07, -1.36), "Hand Soap", "bathroom", "soap")
	add_child(soap)
	out_small_props.append(soap)

	# Perfume Bottle on Bedroom Vanity Desk
	var p_root := Node3D.new()
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.95, 0.66, 0.78)
	pmat.roughness = 0.16
	var pbox := BoxMesh.new()
	pbox.size = Vector3(0.048, 0.075, 0.034)
	var pmi := MeshInstance3D.new()
	pmi.mesh = pbox
	pmi.material_override = pmat
	pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p_root.add_child(pmi)
	var cap := CylinderMesh.new()
	cap.top_radius = 0.012
	cap.bottom_radius = 0.012
	cap.height = 0.025
	var cmi := MeshInstance3D.new()
	cmi.mesh = cap
	cmi.material_override = pm
	cmi.position = Vector3(0.0, 0.048, 0.0)
	cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p_root.add_child(cmi)

	var perf := SMALL_PROP_SCRIPT.new() as SmallProp
	perf.setup_node(p_root, Vector3(0.032, 0.055, 0.028), Vector3(10.50, 1.05, -0.60), "Vanity Perfume", "bedroom", "perfume")
	add_child(perf)
	out_small_props.append(perf)


func _add_fx(parent: Node3D, room: String, cfg: Dictionary, electricity: ElectricityManager) -> PowerNoiseFixture:
	var fx := PowerNoiseFixture.new()
	(parent if parent else self).add_child(fx)
	fx.setup(cfg, electricity)
	_fixtures.append(fx)
	if _room_fx.has(room):
		_room_fx[room].append(fx)
	return fx


func update_room_acoustics(vis: Dictionary) -> void:
	for r in _room_fx:
		var rvis := bool(vis.get(r, true))
		for fx in _room_fx[r]:
			(fx as PowerNoiseFixture).set_occluded(not rvis)
