class_name RemoteProp
extends RigidBody3D

## Interactive Living Room TV Remote (RemoteTV from house_static.glb).
## Automatically picked up into hand while controlling Living Room YouTube TV.

var prop_label := "TV Remote"
var target_tv: TvProp
var rest_transform: Transform3D

var _is_held := false
var _col: CollisionShape3D
var _ir_mat: StandardMaterial3D
var _ir_timer := 0.0


func setup(mesh_node: MeshInstance3D, tv: TvProp) -> void:
	name = "TvRemote"
	target_tv = tv
	collision_layer = 2
	collision_mask = 1 | 8
	freeze = true
	mass = 0.25

	var aabb := mesh_node.mesh.get_aabb()
	var ctr := aabb.get_center()
	rest_transform = Transform3D(Basis.IDENTITY, ctr)
	transform = rest_transform

	var par := mesh_node.get_parent()
	if par:
		par.remove_child(mesh_node)
	mesh_node.position = -ctr
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh_node)

	var shape := BoxShape3D.new()
	shape.size = aabb.size + Vector3(0.015, 0.015, 0.015)
	_col = CollisionShape3D.new()
	_col.shape = shape
	add_child(_col)

	var led := SphereMesh.new()
	led.radius = 0.0055
	led.height = 0.011
	_ir_mat = StandardMaterial3D.new()
	_ir_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ir_mat.albedo_color = Color(0.28, 0.04, 0.05)
	var led_mi := MeshInstance3D.new()
	led_mi.name = "IrEmitterLed"
	led_mi.mesh = led
	led_mi.material_override = _ir_mat
	led_mi.position = Vector3(0.0, 0.004, -aabb.size.z * 0.5 + 0.004)
	led_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(led_mi)


func _process(delta: float) -> void:
	if _ir_timer > 0.0:
		_ir_timer = maxf(_ir_timer - delta, 0.0)
		if _ir_mat:
			var t := _ir_timer / 0.16
			_ir_mat.albedo_color = Color(0.28 + 0.72 * t, 0.04 + 0.14 * t, 0.05 + 0.10 * t)


func pulse_ir() -> void:
	_ir_timer = 0.16


func is_held() -> bool:
	return _is_held


func get_prompt() -> String:
	if target_tv and target_tv.is_open():
		return "[E] Pick Up TV Remote   [LMB / F] Control YouTube TV"
	return "[E] Pick Up TV Remote   [LMB / F] Turn On YouTube TV"


func interact() -> void:
	pass


func interact_from(actor: Node) -> void:
	if actor and actor.has_method("pickup_remote"):
		actor.pickup_remote(self)


func set_held(held: bool) -> void:
	_is_held = held
	freeze = true
	if _col:
		_col.disabled = held
	collision_layer = 0 if held else 2
	if held:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO


func return_to_rest() -> void:
	set_held(false)
	transform = rest_transform


func drop_at(xf: Transform3D, vel := Vector3.ZERO) -> void:
	set_held(false)
	global_transform = xf
	freeze = false
	sleeping = false
	linear_velocity = vel
	angular_velocity = Vector3.ZERO
	get_tree().create_timer(1.4).timeout.connect(func():
		if is_instance_valid(self) and not _is_held:
			freeze = true
	)
