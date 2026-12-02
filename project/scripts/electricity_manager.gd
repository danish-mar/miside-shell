class_name ElectricityManager
extends Node3D

## Manages apartment-wide electrical power (Main Breaker + 5 circuit breakers),
## 4 room wall switches, physical fixture light placement, and bulb emissive states.

signal power_changed(circuit: String)

const SFX_CLICK := "res://assets/audio/ui_click.ogg"

var main_power := true
var circuits := {
	"main": true,
	"kitchen": true,
	"bedroom": true,
	"bathroom": true,
	"appliances": true,
}
var room_switches := {
	"main": false,
	"kitchen": false,
	"bedroom": false,
	"bathroom": false,
}

var _room_lights := {}      # room -> Array[{light: Light3D, base: float, vis: bool}]
var _day_fills := {}        # room -> Array[{light: Light3D, base: float, vis: bool}]
var _fixture_mats := {}     # room -> Array[{mat: StandardMaterial3D, col: Color, eng: float}]
var _lamps := {}            # room -> Array[Node]
var _wall_switches := {}    # room -> WallSwitchInteractable
var _panel_breakers := []   # Array[BreakerInteractable]
var _visible_rooms := {"main": true, "kitchen": false, "bedroom": false, "bathroom": false}
var _day_fill_scale := 1.0
var _click_stream: AudioStream


class WallSwitchInteractable:
	extends StaticBody3D

	var room_name := ""
	var label := "Light Switch"
	var manager: ElectricityManager
	var button_node: MeshInstance3D
	var _base_rot_x := 0.0
	var _pivot: Node3D
	var _sfx: AudioStreamPlayer3D

	func setup(mgr: ElectricityManager, room: String, lbl: String,
			btn: MeshInstance3D, pivot_pt: Vector3, stream: AudioStream) -> void:
		manager = mgr
		room_name = room
		label = lbl
		button_node = btn
		collision_layer = 2
		collision_mask = 0
		name = "WallSwitch_" + room
		position = pivot_pt

		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.16, 0.20, 0.16)
		col.shape = box
		add_child(col)

		if button_node and button_node.get_parent():
			var par := button_node.get_parent()
			_pivot = Node3D.new()
			_pivot.name = btn.name + "_RockerPivot"
			_pivot.position = pivot_pt
			par.add_child(_pivot)
			par.remove_child(button_node)
			button_node.position = -pivot_pt
			_pivot.add_child(button_node)
			_base_rot_x = _pivot.rotation.x

		_sfx = AudioStreamPlayer3D.new()
		_sfx.stream = stream
		_sfx.volume_db = -6.0
		_sfx.max_distance = 7.0
		add_child(_sfx)
		sync_visual()

	func sync_visual() -> void:
		if _pivot:
			var on := manager.get_switch_state(room_name)
			_pivot.rotation.z = -0.14 if (room_name == "bedroom" or room_name == "kitchen" or room_name == "main" or room_name == "bathroom") and on else (0.14 if not on else 0.0)
			if room_name == "bedroom" or room_name == "bathroom":
				_pivot.rotation.z = -0.15 if on else 0.15
			else:
				_pivot.rotation.z = 0.15 if on else -0.15

	func get_prompt() -> String:
		var on := manager.get_switch_state(room_name)
		var state := "Off" if on else "On"
		if not manager.is_circuit_powered(room_name):
			return "[E] Flip %s %s (No Power)" % [label, state]
		return "[E] Turn %s %s" % [state, label]

	func interact() -> void:
		manager.toggle_room_switch(room_name)
		sync_visual()
		if _sfx and _sfx.stream:
			_sfx.pitch_scale = 1.15 if manager.get_switch_state(room_name) else 0.88
			_sfx.play()

	func interact_from(_actor: Node) -> void:
		interact()


class BreakerInteractable:
	extends StaticBody3D

	var breaker_key := "ALL"
	var label := "Main Power Breaker"
	var manager: ElectricityManager
	var switch_mesh: MeshInstance3D
	var _pivot: Node3D
	var _sfx: AudioStreamPlayer3D

	func setup(mgr: ElectricityManager, key: String, lbl: String,
			sw_mesh: MeshInstance3D, ctr: Vector3, stream: AudioStream) -> void:
		manager = mgr
		breaker_key = key
		label = lbl
		switch_mesh = sw_mesh
		collision_layer = 2
		collision_mask = 0
		name = "Breaker_" + key
		position = ctr

		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.085, 0.075, 0.06) if key == "ALL" else Vector3(0.042, 0.075, 0.06)
		col.shape = box
		add_child(col)

		if switch_mesh and switch_mesh.get_parent():
			var par := switch_mesh.get_parent()
			_pivot = Node3D.new()
			_pivot.name = sw_mesh.name + "_BreakerPivot"
			_pivot.position = ctr
			par.add_child(_pivot)
			par.remove_child(switch_mesh)
			switch_mesh.position = -ctr
			_pivot.add_child(switch_mesh)

		_sfx = AudioStreamPlayer3D.new()
		_sfx.stream = stream
		_sfx.volume_db = -2.0 if key == "ALL" else -5.0
		_sfx.max_distance = 9.0
		add_child(_sfx)
		sync_visual()

	func is_on() -> bool:
		if breaker_key == "ALL":
			return manager.main_power
		return bool(manager.circuits.get(breaker_key, true))

	func sync_visual() -> void:
		if _pivot:
			_pivot.rotation.x = 0.0 if is_on() else 0.55

	func get_prompt() -> String:
		if breaker_key == "ALL":
			return "[E] Cut Main Home Power" if is_on() else "[E] Restore Main Home Power"
		return ("[E] Trip %s" if is_on() else "[E] Reset %s") % label

	func interact() -> void:
		if breaker_key == "ALL":
			manager.set_main_power(not manager.main_power)
		else:
			manager.set_circuit_power(breaker_key, not is_on())
		sync_visual()
		if _sfx and _sfx.stream:
			_sfx.pitch_scale = (0.72 if is_on() else 0.55) if breaker_key == "ALL" else (1.05 if is_on() else 0.78)
			_sfx.play()

	func interact_from(_actor: Node) -> void:
		interact()


func setup(house: Node3D, room_lamps: Dictionary) -> void:
	name = "ElectricityManager"
	_lamps = room_lamps
	if ResourceLoader.exists(SFX_CLICK):
		_click_stream = load(SFX_CLICK) as AudioStream

	_build_fixture_lights()
	if house:
		_wire_fixture_materials(house)
		_wire_wall_switches(house)
		_wire_breaker_panel(house)
	_refresh_all()


func is_circuit_powered(circuit: String) -> bool:
	return main_power and bool(circuits.get(circuit, true))


func get_switch_state(room: String) -> bool:
	return bool(room_switches.get(room, false))


func is_room_lit(room: String) -> bool:
	return is_circuit_powered(room) and get_switch_state(room)


func set_main_power(on: bool) -> void:
	if main_power == on:
		return
	main_power = on
	_refresh_all()
	power_changed.emit("ALL")
	_notify_hud("Main Electricity: ON" if main_power else "Main Electricity: CUT OFF")


func set_circuit_power(circuit: String, on: bool) -> void:
	circuits[circuit] = on
	_refresh_all()
	power_changed.emit(circuit)
	_notify_hud("%s Breaker: %s" % [circuit.capitalize(), "ON" if on else "OFF"])


func toggle_room_switch(room: String) -> void:
	room_switches[room] = not bool(room_switches.get(room, false))
	_refresh_room(room)
	if _wall_switches.has(room):
		(_wall_switches[room] as WallSwitchInteractable).sync_visual()
	if not is_circuit_powered(room):
		_notify_hud("No Electricity (%s)" % room.capitalize())


func set_room_switch(room: String, on: bool) -> void:
	room_switches[room] = on
	_refresh_room(room)
	if _wall_switches.has(room):
		(_wall_switches[room] as WallSwitchInteractable).sync_visual()


func get_day_fills_dict() -> Dictionary:
	# Compatible dictionary of daylight-bounce omnis for WeatherController scaling
	return _day_fills


func set_day_fill_scale(scale_val: float) -> void:
	_day_fill_scale = scale_val
	for r in _day_fills:
		for entry in _day_fills[r]:
			var l := entry["light"] as Light3D
			l.light_energy = float(entry["base"]) * _day_fill_scale
			l.visible = bool(_visible_rooms.get(r, true)) and l.light_energy > 0.005


func set_visible_rooms(vis: Dictionary) -> void:
	_visible_rooms = vis.duplicate()
	_refresh_all()


func register_day_fill(room: String, pos: Vector3, col: Color, energy: float, rng: float, atten: float) -> OmniLight3D:
	var light := _make_omni(pos, col, energy, rng, atten)
	if not _day_fills.has(room):
		_day_fills[room] = []
	_day_fills[room].append({"light": light, "base": energy})
	return light


func register_room_light(room: String, pos: Vector3, col: Color, energy: float, rng: float, atten: float = 0.85, cast_shadows := false) -> OmniLight3D:
	var light := _make_omni(pos, col, energy, rng, atten, cast_shadows)
	if not _room_lights.has(room):
		_room_lights[room] = []
	_room_lights[room].append({"light": light, "base": energy})
	return light


func _make_omni(pos: Vector3, col: Color, energy: float, rng: float, atten: float, cast_shadows := false) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = atten
	l.light_specular = 0.0   # no hot specular streaks on the thin ceiling trim next to these lights
	l.shadow_enabled = cast_shadows
	if cast_shadows:
		l.omni_shadow_mode = OmniLight3D.SHADOW_CUBE
		l.light_size = 0.0
		l.shadow_bias = 0.04
		l.shadow_normal_bias = 1.2
		l.shadow_blur = 1.5
	add_child(l)
	return l


func _build_fixture_lights() -> void:
	# Switch-controlled ceiling & vanity lights placed right under real scene fixtures
	# Primary ceiling fixture per room casts real-time dynamic shadows
	register_room_light("main", Vector3(-0.49, 2.45, -0.48), Color(1.0, 0.87, 0.70), 0.56, 7.2, 0.85, true)
	register_room_light("main", Vector3(-2.15, 2.86, -1.55), Color(1.0, 0.88, 0.74), 0.18, 4.5, 0.95)
	register_room_light("main", Vector3( 1.25, 2.86,  0.65), Color(1.0, 0.88, 0.74), 0.18, 4.5, 0.95)
	register_room_light("main", Vector3(-0.54, 2.82,  3.49), Color(1.0, 0.90, 0.76), 0.24, 4.2, 0.95)

	register_room_light("kitchen", Vector3(-7.80, 2.08, -1.00), Color(1.0, 0.86, 0.70), 0.48, 5.6, 0.88, true)
	register_room_light("kitchen", Vector3(-7.80, 2.02,  2.52), Color(1.0, 0.86, 0.70), 0.42, 5.2, 0.88)

	register_room_light("bedroom", Vector3(7.66, 2.64,  0.88), Color(1.0, 0.85, 0.75), 0.46, 5.8, 0.90, true)
	register_room_light("bedroom", Vector3(7.66, 2.64, -1.65), Color(1.0, 0.85, 0.75), 0.36, 5.0, 0.90)

	register_room_light("bathroom", Vector3(12.30, 2.78,  0.50), Color(0.98, 0.94, 0.90), 0.40, 4.5, 0.92, true)
	register_room_light("bathroom", Vector3(13.91, 2.78,  0.50), Color(0.98, 0.94, 0.90), 0.30, 4.0, 0.92)
	register_room_light("bathroom", Vector3(12.74, 2.46, -1.24), Color(1.00, 0.92, 0.82), 0.24, 3.0, 0.95)

	# Subtle daylight bounce fills (zeroed at Cozy Night by WeatherController)
	register_day_fill("main",     Vector3(-0.50, 1.92, -1.10), Color(1.0, 0.80, 0.68), 0.11, 9.5, 0.78)
	register_day_fill("main",     Vector3(-0.50, 1.92,  2.20), Color(1.0, 0.80, 0.68), 0.06, 7.5, 0.82)
	register_day_fill("kitchen",  Vector3(-7.80, 1.95,  0.50), Color(1.0, 0.82, 0.68), 0.11, 9.5, 0.78)
	register_day_fill("bedroom",  Vector3( 7.65, 1.95, -1.40), Color(1.0, 0.80, 0.80), 0.10, 9.0, 0.80)
	register_day_fill("bathroom", Vector3(13.10, 2.00,  0.50), Color(0.96, 0.90, 0.88), 0.08, 6.5, 0.85)


func _wire_fixture_materials(house: Node3D) -> void:
	var specs := [
		["main",     ["FloorLamp", "RoomFloorLamp", "Bathroom Lamp"], Color(1.0, 0.86, 0.66), 0.85],
		["kitchen",  ["Kitchen Lamp 1", "Kitchen Lamp 2"],            Color(1.0, 0.85, 0.64), 0.85],
		["bedroom",  ["BedroomFloorLamp 1", "BedroomFloorLamp 2"],    Color(1.0, 0.84, 0.70), 0.82],
		["bathroom", ["Bathroom Lamp 1", "Bathroom Lamp 2", "Bathroom Lamp 3"], Color(0.98, 0.94, 0.90), 0.88],
	]
	for sp in specs:
		var r: String = sp[0]
		var names: Array = sp[1]
		var col: Color = sp[2]
		var eng: float = float(sp[3])
		_fixture_mats[r] = []
		for mn in names:
			var mi := house.find_child(str(mn), true, false) as MeshInstance3D
			if not mi or not mi.mesh or mi.mesh.get_surface_count() == 0:
				continue
			var orig := mi.mesh.surface_get_material(0) as StandardMaterial3D
			var dup := (orig.duplicate() as StandardMaterial3D) if orig else StandardMaterial3D.new()
			dup.emission_enabled = false
			mi.set_surface_override_material(0, dup)
			_fixture_mats[r].append({"mat": dup, "col": col, "eng": eng})


func _wire_wall_switches(house: Node3D) -> void:
	var specs := [
		{"room": "main",     "lbl": "Living Room Lights", "btn": "SwitcherButton3", "pos": Vector3(-4.976, 1.505, -0.305)},
		{"room": "kitchen",  "lbl": "Kitchen Lights",     "btn": "SwitcherButton2", "pos": Vector3(-5.329, 1.692,  1.382)},
		{"room": "bedroom",  "lbl": "Bedroom Lights",     "btn": "SwitcherButton",  "pos": Vector3( 4.329, 1.505,  1.267)},
		{"room": "bathroom", "lbl": "Bathroom Lights",    "btn": "SwitcherButton4", "pos": Vector3(11.331, 1.505, -0.366)},
	]
	for sp in specs:
		var r: String = sp["room"]
		var btn := house.find_child(str(sp["btn"]), true, false) as MeshInstance3D
		var sw := WallSwitchInteractable.new()
		add_child(sw)
		sw.setup(self, r, str(sp["lbl"]), btn, sp["pos"] as Vector3, _click_stream)
		_wall_switches[r] = sw


func _wire_breaker_panel(house: Node3D) -> void:
	var panel_specs := [
		{"node": "Switch 6", "key": "ALL",        "lbl": "Main Power",          "ctr": Vector3(-1.215, 1.391, 4.458)},
		{"node": "Switch 1", "key": "main",       "lbl": "Living Room Circuit", "ctr": Vector3(-1.193, 1.571, 4.458)},
		{"node": "Switch 2", "key": "kitchen",    "lbl": "Kitchen Circuit",     "ctr": Vector3(-1.281, 1.571, 4.458)},
		{"node": "Switch 3", "key": "bedroom",    "lbl": "Bedroom Circuit",     "ctr": Vector3(-1.326, 1.571, 4.458)},
		{"node": "Switch 4", "key": "bathroom",   "lbl": "Bathroom Circuit",    "ctr": Vector3(-1.372, 1.571, 4.458)},
		{"node": "Switch 5", "key": "appliances", "lbl": "AC & Outlets",        "ctr": Vector3(-1.418, 1.571, 4.458)},
	]
	for sp in panel_specs:
		var mi := house.find_child(str(sp["node"]), true, false) as MeshInstance3D
		var br := BreakerInteractable.new()
		add_child(br)
		br.setup(self, str(sp["key"]), str(sp["lbl"]), mi, sp["ctr"] as Vector3, _click_stream)
		_panel_breakers.append(br)


func _refresh_all() -> void:
	for r in ["main", "kitchen", "bedroom", "bathroom"]:
		_refresh_room(r)
	set_day_fill_scale(_day_fill_scale)


func _refresh_room(room: String) -> void:
	var vis := bool(_visible_rooms.get(room, true))
	var lit := is_room_lit(room)
	for entry in _room_lights.get(room, []):
		var l := entry["light"] as Light3D
		l.light_energy = float(entry["base"])
		l.visible = lit and vis
	for f in _fixture_mats.get(room, []):
		var m := f["mat"] as StandardMaterial3D
		m.emission_enabled = lit
		if lit:
			m.emission = f["col"] as Color
			m.emission_energy_multiplier = float(f["eng"])
	var circuit_ok := is_circuit_powered(room)
	for lamp in _lamps.get(room, []):
		if lamp and is_instance_valid(lamp) and lamp.has_method("set_powered"):
			lamp.call("set_powered", circuit_ok)


func _notify_hud(msg: String) -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p and p.has_method("show_toast"):
		p.call("show_toast", msg)
