class_name OvenProp
extends StaticBody3D

## The toaster oven on the kitchen counter. Empty hands: [E] switches it on/off (glow in the window).
## Holding something bakeable: [E] puts it inside; a few seconds later it comes out baked (new name, golden colour).

const BAKE_SECONDS := 12.0

var is_on := false
var _inside: SmallProp
var _t := 0.0
var _glow: MeshInstance3D
var _light: OmniLight3D
var _audio: AudioStreamPlayer3D
var _ding: AudioStreamPlayer3D
var _front_z := 0.0
var _counter_y := 0.0
var _ctr := Vector3.ZERO
var _electricity: ElectricityManager


func setup(house: Node3D, electricity: ElectricityManager = null) -> void:
	var box := KitchenDecor.find_oven(house)
	if box.size == Vector3.ZERO:
		queue_free()
		return
	_electricity = electricity
	name = "OvenProp"
	collision_layer = 2
	collision_mask = 0
	_ctr = box.get_center()
	_front_z = box.end.z                     # the window faces the room (+Z)
	_counter_y = box.position.y
	global_position = _ctr
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = box.size
	cs.shape = bs
	add_child(cs)

	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(1.0, 0.45, 0.12)
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(1.0, 0.45, 0.10)
	glow_mat.emission_energy_multiplier = 1.4
	glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_mat.albedo_color.a = 0.55
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var quad := QuadMesh.new()
	quad.size = Vector2(box.size.x * 0.62, box.size.y * 0.34)
	_glow = MeshInstance3D.new()
	_glow.mesh = quad
	_glow.material_override = glow_mat
	_glow.position = Vector3(0.0, -box.size.y * 0.13, box.size.z * 0.5 + 0.004)
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.visible = false
	add_child(_glow)

	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.55, 0.2)
	_light.light_energy = 0.7
	_light.omni_range = 0.9
	_light.position = Vector3(0.0, -box.size.y * 0.1, box.size.z * 0.5 + 0.12)
	_light.visible = false
	add_child(_light)

	_audio = AudioStreamPlayer3D.new()
	_audio.stream = load("res://assets/audio/ui_click.ogg") as AudioStream
	_audio.volume_db = -4.0
	_audio.max_distance = 6.0
	add_child(_audio)
	_ding = AudioStreamPlayer3D.new()
	_ding.stream = load("res://assets/audio/ui_click.ogg") as AudioStream
	_ding.pitch_scale = 2.0
	_ding.volume_db = -2.0
	_ding.max_distance = 9.0
	add_child(_ding)


func is_powered() -> bool:
	return not _electricity or (_electricity.is_circuit_powered("kitchen") and _electricity.is_circuit_powered("appliances"))


func _held() -> SmallProp:
	var p := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	if p:
		var h = p.get("_held_small")
		if h and is_instance_valid(h):
			return h as SmallProp
	return null


func accepts_item(item) -> bool:
	return item is SmallProp and str((item as SmallProp).get_meta("bake", "")) != "" and not _inside


func get_prompt() -> String:
	if not is_powered():
		return "[Oven — No Electricity]"
	var held := _held()
	if held:
		if _inside:
			return "The oven is busy"
		return "[E] Bake %s" % held.prop_label if accepts_item(held) else "(Nothing to bake)"
	if _inside:
		return "Baking %s... (%d%%)" % [str(_inside.get_meta("base_label", "food")), int(_t / BAKE_SECONDS * 100.0)]
	return "[E] Turn Oven %s" % ("Off" if is_on else "On")


func interact() -> void:
	interact_from(null)


func interact_from(actor: Node) -> void:
	if not is_powered():
		_notify("No Electricity — Kitchen Breaker is off")
		return
	var held: SmallProp = null
	if actor:
		var h = actor.get("_held_small")
		if h and is_instance_valid(h):
			held = h as SmallProp
	if held:
		if accepts_item(held):
			actor.set("_held_small", null)
			put_in(held)
		return
	if _inside:
		return
	_set_on(not is_on)


func put_in(item: SmallProp) -> void:
	_inside = item
	_t = 0.0
	item.set_held(true)
	item.visible = false
	_set_on(true)
	_notify("%s is baking..." % str(item.get_meta("base_label", "Food")))


func _set_on(on: bool) -> void:
	is_on = on
	_glow.visible = on
	_light.visible = on
	if _audio and is_inside_tree():
		_audio.pitch_scale = 1.4 if on else 0.9
		_audio.play()


func _process(delta: float) -> void:
	if not is_on:
		return
	if not is_powered():
		_set_on(false)
		return
	_glow.material_override.emission_energy_multiplier = 1.3 + 0.25 * sin(Time.get_ticks_msec() * 0.006)
	if _inside:
		_t += delta
		if _t >= BAKE_SECONDS:
			_finish()


func _finish() -> void:
	var item := _inside
	_inside = null
	_set_on(false)
	if _ding:
		_ding.play()
	if not is_instance_valid(item):
		return
	var baked := str(item.get_meta("bake", ""))
	var kind := str(item.get_meta("food_kind", ""))
	item.visible = true
	item.set_meta("bake", "")                                 # no second baking
	item.prop_label = baked
	item.set_meta("base_label", baked)
	FoodFactory.tint(item, Color(1.0, 0.78, 0.5))
	if kind == "cookie" or kind == "carrot":
		item.action_mode = "eat"
	var spot := Vector3(_ctr.x + randf_range(-0.06, 0.06), _counter_y + item.half_size.y + 0.01, _front_z + 0.16 + item.half_size.z)
	item.drop_at(Transform3D(Basis(Vector3.UP, 0.0), spot), Vector3.ZERO, "kitchen")
	item.freeze = true
	_notify("%s is ready!" % baked)


func _notify(msg: String) -> void:
	var p := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	if p and p.has_method("show_toast"):
		p.call("show_toast", msg)
