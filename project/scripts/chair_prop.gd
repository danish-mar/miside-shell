class_name ChairProp
extends RigidBody3D

## Movable & sittable chair/stool wrapped cleanly from house_static.glb.

var prop_label := "Chair"
var current_room := "main"
var half_size := Vector3(0.26, 0.45, 0.26)
var local_seat_pos := Vector3(0.0, 0.50, 0.0)
var local_forward := Vector3.FORWARD

var _is_held := false
var _col: CollisionShape3D
var _mesh_node: MeshInstance3D
var _sfx_audio: AudioStreamPlayer3D
var _move_stream: AudioStream


func setup(mesh_node: MeshInstance3D, label: String, room: String, fallback_fwd: Vector3, seat_h_override := 0.0) -> void:
	name = mesh_node.name + "_Chair"
	prop_label = label
	current_room = room
	collision_layer = 1 | 2 | 8
	collision_mask = 1 | 8
	freeze = true
	mass = 4.5
	physics_material_override = _make_phys_mat()

	# Strip baked child StaticBody3D from house_static (e.g. Kitchen Chair 1..4)
	for c in mesh_node.get_children():
		if c is StaticBody3D:
			mesh_node.remove_child(c)
			c.queue_free()

	var aabb := mesh_node.mesh.get_aabb()
	var base := Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z)
	half_size = Vector3(maxf(aabb.size.x * 0.44, 0.18), aabb.size.y * 0.5, maxf(aabb.size.z * 0.44, 0.18))
	position = base

	var detected := _detect_seat_and_forward(mesh_node.mesh, base, aabb.size)
	var sh := seat_h_override if seat_h_override > 0.05 else float(detected["seat_y"])
	if sh <= 0.1:
		sh = minf(aabb.size.y * 0.52, 0.52)
	local_seat_pos = Vector3(0.0, sh, 0.0)
	local_forward = detected["fwd"] if (detected["fwd"] as Vector3).length() > 0.1 else fallback_fwd.normalized()

	var par := mesh_node.get_parent()
	if par:
		par.remove_child(mesh_node)
	mesh_node.position = -base
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_node = mesh_node
	add_child(mesh_node)

	var shape := BoxShape3D.new()
	shape.size = Vector3(half_size.x * 2.0, aabb.size.y, half_size.z * 2.0)
	_col = CollisionShape3D.new()
	_col.position = Vector3(0.0, aabb.size.y * 0.5, 0.0)
	_col.shape = shape
	add_child(_col)

	_move_stream = load("res://assets/audio/book_drop_2.ogg") as AudioStream
	_sfx_audio = AudioStreamPlayer3D.new()
	_sfx_audio.max_distance = 7.0
	_sfx_audio.volume_db = -9.0
	add_child(_sfx_audio)


static func _make_phys_mat() -> PhysicsMaterial:
	var pm := PhysicsMaterial.new()
	pm.friction = 0.85
	pm.bounce = 0.0
	return pm


static func _detect_seat_and_forward(mesh: Mesh, base: Vector3, sz: Vector3) -> Dictionary:
	var v: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	var top_sum := Vector3.ZERO
	var top_n := 0
	var sy := 0.0
	for i in range(v.size()):
		var lv := v[i] - base
		if sz.y > 0.78 and lv.y > sz.y * 0.72:
			top_sum += lv
			top_n += 1
		if n[i].y > 0.8 and lv.y > 0.25 and lv.y < 0.74 and Vector2(lv.x, lv.z).length() < 0.22:
			sy = maxf(sy, lv.y)
	var fwd := Vector3.ZERO
	if top_n > 0:
		var bx := -top_sum.x / float(top_n)
		var bz := -top_sum.z / float(top_n)
		var hdir := Vector3(bx, 0.0, bz)
		if hdir.length() > 0.05:
			fwd = hdir.normalized()
	return {"seat_y": sy, "fwd": fwd}


func get_seat_pose(_hit_pos := Vector3.ZERO) -> Dictionary:
	var fwd := (global_transform.basis * local_forward)
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var spos := global_transform * local_seat_pos
	return {
		"seat_pos": spos,
		"forward": fwd,
		"stand_pos": spos + fwd * 0.56 + Vector3(0.0, 0.875 - spos.y, 0.0),
	}


func get_prompt() -> String:
	return "[E] Sit on %s   [G] Move" % prop_label


func interact() -> void:
	pass


func interact_from(actor: Node) -> void:
	if actor and actor.has_method("sit_on_target"):
		actor.sit_on_target(self, global_transform * local_seat_pos)


func is_held() -> bool:
	return _is_held


func set_held(held: bool) -> void:
	_is_held = held
	freeze = true
	if _col:
		_col.disabled = held
	collision_layer = 0 if held else (1 | 2 | 8)
	if held:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO


func get_flat_basis(yaw: float) -> Basis:
	return Basis(Vector3.UP, yaw)


func get_flat_half_height() -> float:
	return 0.0


func get_bounding_extents() -> Vector3:
	return half_size


func drop_at(xf: Transform3D, room: String) -> void:
	current_room = room
	set_held(false)
	var upright_fwd := xf.basis.z
	upright_fwd.y = 0.0
	var clean_b := Basis(Vector3.UP, atan2(upright_fwd.x, upright_fwd.z)) if upright_fwd.length() > 0.01 else Basis.IDENTITY
	global_transform = Transform3D(clean_b, Vector3(xf.origin.x, maxf(xf.origin.y, 0.002), xf.origin.z))
	freeze = false
	axis_lock_angular_x = true
	axis_lock_angular_z = true
	sleeping = false
	linear_velocity = Vector3(0.0, -0.05, 0.0)
	if is_inside_tree() and _sfx_audio and _move_stream:
		_sfx_audio.stream = _move_stream
		_sfx_audio.pitch_scale = randf_range(0.75, 0.88)
		_sfx_audio.play()
	get_tree().create_timer(1.2).timeout.connect(func():
		if is_instance_valid(self) and not _is_held:
			freeze = true
	)
