class_name SmallProp
extends RigidBody3D

## Carryable & placeable tabletop/desk prop wrapped from house_static.glb.
## Works with Player pickup/drop/precision-place and supports an optional [F] action.

var prop_label := "Item"
var current_room := "kitchen"
var half_size := Vector3(0.12, 0.08, 0.12)
var action_mode := "" # "" | "kettle" | "salt" | "disk" | "coffee" | "duck" | "brush" | "soap" | "drink" | "perfume" | "teddy"
var action_active := false
var coffee_level := 0.0 # 0.0 empty .. 1.0 full hot coffee
var liquid_kind := "" # "" | "water" | "coffee"
var liquid_level := 0.0
var bowl_cereal := false
var bowl_milk := false
var _bowl_fx: Array[MeshInstance3D] = []
var _coffee_fill_mesh: MeshInstance3D
var _coffee_fill_mat: StandardMaterial3D

var _is_held := false
var _col: CollisionShape3D
var _mesh_node: MeshInstance3D
var _steam_dots: Array[MeshInstance3D] = []
var _steam_t := 0.0
var _sfx_audio: AudioStreamPlayer3D
var _click_stream: AudioStream
var _drop_stream: AudioStream
var _synth_audio: AudioStreamPlayer3D


func setup(mesh_node: MeshInstance3D, label: String, room: String, mode := "") -> void:
	name = mesh_node.name.replace(" ", "") + "_Prop"
	var aabb := mesh_node.mesh.get_aabb()
	var ctr := aabb.get_center()
	var ext := Vector3(maxf(aabb.size.x * 0.5, 0.03), maxf(aabb.size.y * 0.5, 0.025), maxf(aabb.size.z * 0.5, 0.03))
	position = mesh_node.position + ctr

	var par := mesh_node.get_parent()
	if par:
		par.remove_child(mesh_node)
	mesh_node.position = -ctr
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_node = mesh_node
	add_child(mesh_node)
	_finish_setup(ext, label, room, mode)


func setup_node(visual_root: Node3D, extents: Vector3, world_pos: Vector3, label: String, room: String, mode := "") -> void:
	name = label.replace(" ", "") + "_Prop"
	position = world_pos
	_mesh_node = visual_root as MeshInstance3D
	add_child(visual_root)
	_finish_setup(extents, label, room, mode)


func _finish_setup(extents: Vector3, label: String, room: String, mode: String) -> void:
	prop_label = label
	current_room = room
	action_mode = mode
	half_size = extents
	collision_layer = 2
	collision_mask = 1 | 8
	freeze = true
	mass = 0.6

	var shape := BoxShape3D.new()
	shape.size = half_size * 2.0
	_col = CollisionShape3D.new()
	_col.shape = shape
	add_child(_col)

	_click_stream = load("res://assets/audio/ui_click.ogg") as AudioStream
	_drop_stream = load("res://assets/audio/book_drop_1.ogg") as AudioStream
	_sfx_audio = AudioStreamPlayer3D.new()
	_sfx_audio.max_distance = 7.0
	_sfx_audio.volume_db = -9.0
	add_child(_sfx_audio)

	if action_mode == "kettle" or action_mode == "coffee":
		_build_steam_puffs(half_size.y)
	if action_mode == "coffee":
		_build_coffee_liquid()
		add_to_group("cups")


func _build_steam_puffs(top_y: float) -> void:
	var smesh := SphereMesh.new()
	smesh.radius = 0.024
	smesh.height = 0.048
	var smat := StandardMaterial3D.new()
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.albedo_color = Color(0.95, 0.96, 1.0, 0.34)
	for i in range(4):
		var puff := MeshInstance3D.new()
		puff.mesh = smesh
		puff.material_override = smat
		puff.position = Vector3(0.0, top_y + 0.06 * float(i), 0.0)
		puff.visible = false
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(puff)
		_steam_dots.append(puff)


func _build_coffee_liquid() -> void:
	var own := find_child("Liquid", true, false) as MeshInstance3D   # CupFactory cups ship their own
	if own:
		_coffee_fill_mesh = own
		_coffee_fill_mat = own.material_override as StandardMaterial3D
		return
	var cyl := CylinderMesh.new()
	cyl.top_radius = maxf(half_size.x * 0.72, 0.025)
	cyl.bottom_radius = cyl.top_radius * 0.92
	cyl.height = 0.008
	cyl.radial_segments = 16
	_coffee_fill_mat = StandardMaterial3D.new()
	_coffee_fill_mat.albedo_color = Color(0.16, 0.08, 0.04)
	_coffee_fill_mat.roughness = 0.12
	_coffee_fill_mesh = MeshInstance3D.new()
	_coffee_fill_mesh.name = "CoffeeLiquid"
	_coffee_fill_mesh.mesh = cyl
	_coffee_fill_mesh.material_override = _coffee_fill_mat
	_coffee_fill_mesh.visible = false
	_coffee_fill_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_coffee_fill_mesh)


func set_coffee_level(lvl: float) -> void:
	set_liquid("coffee", lvl)


func set_liquid(kind: String, lvl: float) -> void:
	liquid_level = clampf(lvl, 0.0, 1.0)
	liquid_kind = kind if liquid_level > 0.01 else ""
	coffee_level = liquid_level if liquid_kind == "coffee" else 0.0
	action_active = liquid_kind == "coffee" and coffee_level > 0.05
	if not _coffee_fill_mesh:
		return
	_coffee_fill_mesh.visible = liquid_level > 0.02
	if _coffee_fill_mat:
		var is_water := liquid_kind == "water"
		_coffee_fill_mat.albedo_color = Color(0.62, 0.82, 0.96, 0.8) if is_water else Color(0.16, 0.08, 0.04)
		_coffee_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if is_water else BaseMaterial3D.TRANSPARENCY_DISABLED
	var base_y: float = _coffee_fill_mesh.get_meta("y0", -half_size.y * 0.45)
	var top_y: float = _coffee_fill_mesh.get_meta("y1", half_size.y * 0.72)
	_coffee_fill_mesh.position.y = lerpf(base_y, top_y, liquid_level)


func pour_out() -> void:
	set_liquid("", 0.0)


func _process(delta: float) -> void:
	if (action_mode == "kettle" or action_mode == "coffee") and not _steam_dots.is_empty():
		var show_steam := action_active and (action_mode != "coffee" or coffee_level > 0.05)
		_steam_t += delta
		for i in range(_steam_dots.size()):
			var puff := _steam_dots[i]
			puff.visible = show_steam
			if show_steam:
				var phase := fmod(_steam_t * 0.75 + float(i) * 0.25, 1.0)
				puff.position = Vector3(sin(phase * TAU) * 0.022, half_size.y + 0.03 + phase * 0.24, cos(phase * TAU) * 0.018)
				var s := (0.45 if action_mode == "coffee" else 0.55) + phase * 0.85
				puff.scale = Vector3(s, s, s)


func get_prompt() -> String:
	var act := ""
	if action_mode == "bowl":
		var h := _held_item()
		if h and accepts_item(h):
			return "[E] Pour %s into the Bowl" % ("Cereal" if h.get_meta("cereal", false) else "Milk")
	match action_mode:
		"kettle":
			act = "   [F] %s" % ("Turn Off Kettle" if action_active else "Boil Kettle")
		"salt":
			act = "   [F] Shake"
		"disk":
			act = "   [F] Read Floppy"
		"coffee":
			if liquid_kind == "water":
				act = "   [F] Drink Water"
			elif coffee_level > 0.05:
				act = "   [F] Sip Hot Coffee"
			else:
				act = "   (Empty Cup)"
		"duck":
			act = "   [F] Squeak Duck"
		"brush":
			act = "   [F] Brush Teeth"
		"soap":
			act = "   [F] Pump Soap"
		"drink":
			act = "   [F] Rinse"
		"perfume":
			act = "   [F] Spritz Perfume"
		"teddy":
			act = "   [F] Hug Teddy"
		"bowl":
			act = "   [F] Eat Cereal" if (bowl_cereal and bowl_milk) else ("   (add %s)" % ("milk" if bowl_cereal else ("cereal" if bowl_milk else "cereal and milk")))
		"eat":
			act = "   [F] Eat"
		"drinkbox":
			act = ("   [F] Drink  (%d%%)" % int(liquid_level * 100.0)) if liquid_level > 0.05 else "   (Empty)"
	return "[E] Take %s%s" % [prop_label, act]


func interact() -> void:
	pass


func accepts_item(item) -> bool:
	if action_mode != "bowl" or not (item is SmallProp) or item == self:
		return false
	var sp := item as SmallProp
	if sp.get_meta("cereal", false) and not bowl_cereal:
		return true
	return sp.get_meta("food_kind", "") == "milk" and sp.liquid_level > 0.05 and not bowl_milk


func _held_item() -> SmallProp:
	var p := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	var h = p.get("_held_small") if p else null
	return h as SmallProp if h and is_instance_valid(h) else null


func interact_from(actor: Node) -> void:
	var held := _held_item() if action_mode == "bowl" else null
	if held and accepts_item(held):
		_pour_into_bowl(held)
		return
	if actor and actor.has_method("pickup_small_prop"):
		actor.pickup_small_prop(self)


func _pour_into_bowl(item: SmallProp) -> void:
	if item.get_meta("cereal", false):
		bowl_cereal = true
		_notify_actor("Poured some cereal into the bowl")
	else:
		bowl_milk = true
		item.liquid_level = maxf(item.liquid_level - 0.34, 0.0)
		if item.liquid_level <= 0.05:
			item.prop_label = "Empty " + str(item.get_meta("base_label", item.prop_label))
		_notify_actor("Poured milk into the bowl")
	_play_synth_tone(400.0, 280.0, 0.18, false)
	_refresh_bowl()


func _refresh_bowl() -> void:
	for n in _bowl_fx:
		if is_instance_valid(n):
			n.queue_free()
	_bowl_fx.clear()
	var info: Dictionary = get_meta("info", {})
	if info.is_empty():
		return
	var ax: Vector3 = info["axis"]
	var r: float = float(info["r_in"]) * 0.8
	var y0: float = float(info["y0"])
	if bowl_cereal:
		_bowl_fx.append(_bowl_disc(r * (0.85 if bowl_milk else 1.0), 0.026, Vector3(ax.x, y0 + (0.034 if bowl_milk else 0.014), ax.z), Color(0.92, 0.66, 0.26), 1.0))
	if bowl_milk:
		_bowl_fx.append(_bowl_disc(r * 1.12, 0.03, Vector3(ax.x, y0 + 0.016, ax.z), Color(0.97, 0.96, 0.92), 1.0))
	if bowl_cereal and bowl_milk:
		prop_label = "Bowl of Cereal"
	elif bowl_cereal:
		prop_label = "Bowl with Cereal"
	elif bowl_milk:
		prop_label = "Bowl with Milk"
	else:
		prop_label = "Bowl"


func _bowl_disc(r: float, h: float, pos: Vector3, col: Color, alpha: float) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r * 0.92
	cm.height = h
	cm.radial_segments = 24
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	m.roughness = 0.4
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func trigger_action() -> void:
	if action_mode.is_empty():
		return
	if action_mode == "bowl":
		if bowl_cereal and bowl_milk:
			bowl_cereal = false
			bowl_milk = false
			_refresh_bowl()
			_play_synth_tone(300.0, 220.0, 0.14, true)
			_notify_actor("Crunchy, milky breakfast. Yum!")
		else:
			_notify_actor("Add cereal and milk first")
		return
	if action_mode == "eat":
		_play_synth_tone(300.0, 210.0, 0.12, true)
		_notify_actor("Crunch... %s eaten" % prop_label)
		var pl := get_tree().get_first_node_in_group("player")
		if pl and pl.get("_held_small") == self:
			pl.set("_held_small", null)
		var tw0 := create_tween()
		tw0.tween_property(self, "scale", Vector3.ONE * 0.05, 0.25)
		tw0.tween_callback(queue_free)
		return
	if action_mode == "drinkbox":
		if liquid_level <= 0.05:
			_notify_actor("The %s is empty" % get_meta("base_label", prop_label))
			return
		liquid_level = maxf(liquid_level - 0.34, 0.0)
		_play_synth_tone(480.0, 340.0, 0.16, false)
		_tilt_bump(0.5)
		if liquid_level <= 0.05:
			prop_label = "Empty " + str(get_meta("base_label", prop_label))
			_notify_actor("Finished it!")
		else:
			_notify_actor("Gulp... %d%% left" % int(liquid_level * 100.0))
		return
	if action_mode == "coffee":
		if liquid_kind == "water":
			set_liquid("water", liquid_level - 0.4)
			_play_synth_tone(520.0, 380.0, 0.14, false)
			_tilt_bump(0.4)
			_notify_actor("Cool water..." if liquid_level > 0.05 else "Finished the water!")
			return
		if coffee_level <= 0.05:
			_notify_actor("The cup is empty — fill it at the sink or put it under the coffee maker")
			return
		set_coffee_level(coffee_level - 0.34)
		_play_synth_tone(290.0, 220.0, 0.16, false)
		_tilt_bump(0.45)
		_notify_actor("Warm espresso sip..." if coffee_level > 0.05 else "Finished the coffee!")
		return
	action_active = not action_active
	if action_mode == "duck":
		_play_synth_tone(640.0, 490.0, 0.18, true)
		_tilt_bump(0.22)
		return
	if action_mode == "teddy":
		_play_synth_tone(420.0, 560.0, 0.16, true)
		_tilt_bump(0.18)
		return
	if action_mode == "soap" or action_mode == "perfume":
		_play_synth_tone(920.0, 320.0, 0.14, false)
		_tilt_bump(0.15)
		return
	if action_mode == "brush" or action_mode == "drink":
		_play_synth_tone(360.0, 480.0, 0.18, false)
		_tilt_bump(0.20)
		return
	if is_inside_tree() and _sfx_audio and _click_stream:
		_sfx_audio.stream = _click_stream
		_sfx_audio.pitch_scale = 1.25 if action_mode == "salt" else (1.38 if action_mode == "disk" else 0.92)
		_sfx_audio.play()
	if action_mode == "salt" and _mesh_node:
		var tw := create_tween()
		tw.tween_property(_mesh_node, "rotation_degrees:z", 16.0, 0.07)
		tw.tween_property(_mesh_node, "rotation_degrees:z", -14.0, 0.08)
		tw.tween_property(_mesh_node, "rotation_degrees:z", 0.0, 0.08)


func _tilt_bump(amt: float) -> void:
	var target: Node3D = _mesh_node if _mesh_node else (get_child(0) as Node3D)
	if not target or not is_inside_tree():
		return
	var tw := create_tween()
	tw.tween_property(target, "rotation:x", amt, 0.10)
	tw.tween_property(target, "rotation:x", 0.0, 0.16)


func _play_synth_tone(f0: float, f1: float, dur: float, sq: bool) -> void:
	if not is_inside_tree():
		return
	if not _synth_audio:
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = 22050
		gen.buffer_length = 0.25
		_synth_audio = AudioStreamPlayer3D.new()
		_synth_audio.stream = gen
		_synth_audio.max_distance = 6.0
		_synth_audio.volume_db = -9.0
		add_child(_synth_audio)
	_synth_audio.play()
	var pb := _synth_audio.get_stream_playback() as AudioStreamGeneratorPlayback
	if not pb:
		return
	var frames := mini(int(22050.0 * dur), pb.get_frames_available())
	var buf := PackedVector2Array()
	buf.resize(frames)
	var ph := 0.0
	for i in range(frames):
		var u := float(i) / maxf(float(frames), 1.0)
		var f := lerpf(f0, f1, u)
		ph += TAU * f / 22050.0
		var env := sin(u * PI)
		var s := sin(ph) + (0.45 * sin(ph * 2.0) if sq else 0.25 * randf_range(-1.0, 1.0))
		buf[i] = Vector2(s * env * 0.28, s * env * 0.28)
	pb.push_buffer(buf)


func _notify_actor(msg: String) -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p and p.has_method("show_toast"):
		p.call("show_toast", msg)


func is_held() -> bool:
	return _is_held


func set_held(held: bool) -> void:
	_is_held = held
	freeze = true
	if _col:
		_col.disabled = held
	collision_layer = 0 if held else 2
	if held:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO


func get_flat_basis(yaw: float) -> Basis:
	return Basis(Vector3.UP, yaw)


func get_flat_half_height() -> float:
	return half_size.y


func get_bounding_extents() -> Vector3:
	return half_size


func drop_at(xf: Transform3D, vel: Vector3, room: String) -> void:
	current_room = room
	set_held(false)
	global_transform = xf
	freeze = false
	sleeping = false
	linear_velocity = vel
	angular_velocity = Vector3.ZERO
	if is_inside_tree() and _sfx_audio and _drop_stream:
		_sfx_audio.stream = _drop_stream
		_sfx_audio.pitch_scale = randf_range(0.94, 1.08)
		_sfx_audio.play()
	get_tree().create_timer(1.5).timeout.connect(func():
		if is_instance_valid(self) and not _is_held:
			freeze = true
	)
