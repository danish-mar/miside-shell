class_name DeskGadget
extends StaticBody3D

## Compact stationary interactive gadgets for Bedroom PC Desk & Kitchen/Dining:
## modes: "fan", "clock", "bobble", "oven".

var gadget_mode := "fan"
var prop_label := "Gadget"
var circuit_name := "bedroom"
var is_active := false

var _electricity: ElectricityManager
var _pivot: Node3D
var _mesh_node: MeshInstance3D
var _clock_label: Label3D
var _use_12h := false
var _t := 0.0
var _wobble := 0.0
var _oven_glow: MeshInstance3D
var _open_sfx: AudioStream
var _close_sfx: AudioStream
var _sfx: AudioStreamPlayer3D


func setup(mesh_node: MeshInstance3D, mode: String, label: String) -> void:
	gadget_mode = mode
	prop_label = label
	circuit_name = "kitchen" if mode == "oven" else "bedroom"
	name = "Gadget_" + label.replace(" ", "")
	collision_layer = 2
	collision_mask = 0

	var aabb := mesh_node.mesh.get_aabb()
	var ctr := aabb.get_center()
	var world_base := mesh_node.position + Vector3(ctr.x, aabb.position.y, ctr.z)
	if mode == "oven":
		world_base = Vector3(ctr.x, aabb.position.y + 0.03, aabb.position.z + aabb.size.z * 0.5)
	elif mode == "clock":
		world_base = mesh_node.position + ctr

	position = world_base
	_pivot = Node3D.new()
	add_child(_pivot)

	var par := mesh_node.get_parent()
	if par:
		par.remove_child(mesh_node)
	mesh_node.position = (mesh_node.position + ctr) - world_base - ctr
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_node = mesh_node
	_pivot.add_child(mesh_node)

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(aabb.size.x, 0.14), maxf(aabb.size.y, 0.12), maxf(aabb.size.z, 0.14))
	col.shape = box
	col.position = (mesh_node.position + ctr)
	add_child(col)

	_open_sfx = load("res://assets/audio/cabinet_open.ogg") as AudioStream
	_close_sfx = load("res://assets/audio/cabinet_close.ogg") as AudioStream
	var clk := load("res://assets/audio/ui_click.ogg") as AudioStream
	if not _open_sfx: _open_sfx = clk
	if not _close_sfx: _close_sfx = clk

	_sfx = AudioStreamPlayer3D.new()
	_sfx.max_distance = 7.0
	_sfx.volume_db = -8.0
	add_child(_sfx)

	if mode == "clock":
		_clock_label = Label3D.new()
		_clock_label.pixel_size = 0.0022
		_clock_label.font_size = 24
		_clock_label.modulate = Color(0.55, 0.94, 1.0)
		_clock_label.outline_size = 4
		_clock_label.outline_modulate = Color(0.05, 0.12, 0.20)
		_clock_label.position = Vector3(0.0, 0.004, aabb.size.z * 0.5 + 0.006)
		add_child(_clock_label)
		_refresh_clock()
	elif mode == "oven":
		var q := QuadMesh.new()
		q.size = Vector2(aabb.size.x * 0.72, aabb.size.y * 0.62)
		var gmat := StandardMaterial3D.new()
		gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gmat.albedo_color = Color(0.95, 0.45, 0.14)
		_oven_glow = MeshInstance3D.new()
		_oven_glow.mesh = q
		_oven_glow.material_override = gmat
		_oven_glow.position = Vector3(0.0, aabb.size.y * 0.45, -0.06)
		_oven_glow.visible = false
		_oven_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_oven_glow)


func set_electricity(mgr: ElectricityManager) -> void:
	_electricity = mgr
	if _electricity and not _electricity.power_changed.is_connected(_on_power_changed):
		_electricity.power_changed.connect(_on_power_changed)
	_sync_power_state()


func is_powered() -> bool:
	if gadget_mode == "bobble" or not _electricity:
		return true
	return _electricity.is_circuit_powered(circuit_name) and _electricity.is_circuit_powered("appliances")


func _on_power_changed(_c: String) -> void:
	_sync_power_state()


func _sync_power_state() -> void:
	var ok := is_powered()
	if not ok and gadget_mode == "fan":
		is_active = false
	if _clock_label:
		_clock_label.visible = ok
	if _oven_glow:
		_oven_glow.visible = is_active and ok


func _process(delta: float) -> void:
	_t += delta
	if gadget_mode == "fan" and _pivot:
		if is_active and is_powered():
			_pivot.rotation.y = sin(_t * 1.4) * 0.42
		else:
			_pivot.rotation.y = lerpf(_pivot.rotation.y, 0.0, clampf(delta * 5.0, 0.0, 1.0))
	elif gadget_mode == "clock":
		if is_powered():
			_refresh_clock()
	elif gadget_mode == "bobble" and _pivot:
		if _wobble > 0.002:
			_wobble = maxf(_wobble - delta * 1.4, 0.0)
			_pivot.rotation.z = sin(_t * 18.0) * 0.22 * _wobble
			_pivot.rotation.x = cos(_t * 14.0) * 0.15 * _wobble
			_pivot.position.y = absf(sin(_t * 12.0)) * 0.025 * _wobble
		else:
			_pivot.rotation = Vector3.ZERO
			_pivot.position = Vector3.ZERO


func _refresh_clock() -> void:
	if not _clock_label:
		return
	var d := Time.get_time_dict_from_system()
	var h := int(d.get("hour", 12))
	var m := int(d.get("minute", 0))
	if _use_12h:
		var ap := "PM" if h >= 12 else "AM"
		var h12 := h % 12
		if h12 == 0: h12 = 12
		_clock_label.text = "%02d:%02d %s" % [h12, m, ap]
	else:
		_clock_label.text = "%02d:%02d" % [h, m]


func get_prompt() -> String:
	match gadget_mode:
		"fan":
			if not is_powered():
				return "[Desk Fan — No Electricity]"
			return "[E] Turn %s Desk Fan" % ("Off" if is_active else "On")
		"clock":
			if not is_powered():
				return "[Desk Clock — No Power]"
			return "[E] Switch Clock (12h/24h)"
		"bobble":
			return "[E] Pat %s" % prop_label
		"oven":
			return "[E] %s Oven" % ("Close" if is_active else "Open")
	return "[E] Use %s" % prop_label


func interact() -> void:
	if (gadget_mode == "fan" or gadget_mode == "clock") and not is_powered():
		if is_inside_tree() and _sfx:
			_sfx.stream = _close_sfx
			_sfx.pitch_scale = 0.72
			_sfx.play()
		return
	is_active = not is_active
	if gadget_mode == "clock":
		_use_12h = is_active
		_refresh_clock()
	elif gadget_mode == "bobble":
		_wobble = 1.0
	elif gadget_mode == "oven" and _pivot:
		var tw := create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		tw.tween_property(_pivot, "rotation:x", 1.12 if is_active else 0.0, 0.28)
		if _oven_glow:
			_oven_glow.visible = is_active and is_powered()

	if is_inside_tree() and _sfx:
		_sfx.stream = _open_sfx if (is_active or gadget_mode != "oven") else _close_sfx
		_sfx.pitch_scale = 1.45 if gadget_mode == "bobble" else 1.0
		_sfx.play()


func interact_from(_actor: Node) -> void:
	interact()
