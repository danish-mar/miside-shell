class_name BlanketProp
extends Node3D

const TAKE_CLOTHS := [
	"res://assets/audio/pillow_take_1.ogg",
	"res://assets/audio/pillow_take_2.ogg",
	"res://assets/audio/pillow_take_3.ogg",
]
const DROP_CLOTHS := [
	"res://assets/audio/pillow_drop_1.ogg",
	"res://assets/audio/pillow_drop_2.ogg",
	"res://assets/audio/pillow_drop_3.ogg",
]
const MOVE_CLOTH := "res://assets/audio/cloth_move.ogg"

const NX := 13
const NZ := 15
const SHEET_MIN := Vector2(6.72, -3.40)     # the blanket is a plain sheet over the mattress, generated here (not the baked duvet)
const SHEET_MAX := Vector2(8.57, -1.20)
const REST_Y := 0.565                       # mattress top + the thickness of a quilt


# A flat, finely subdivided sheet (2 render verts per cloth node) that takes over the material/atlas of the baked duvet.
static func make_sheet(src: Mesh) -> ArrayMesh:
	var sx := 2 * (NX - 1) + 1
	var sz := 2 * (NZ - 1) + 1
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in sz:
		for i in sx:
			var x := lerpf(SHEET_MIN.x, SHEET_MAX.x, float(i) / float(sx - 1))
			var z := lerpf(SHEET_MIN.y, SHEET_MAX.y, float(j) / float(sz - 1))
			verts.append(Vector3(x, 0.60, z))
			norms.append(Vector3.UP)
			uvs.append(Vector2(clampf(0.173 + (x - 7.03) * 0.3, 0.14, 0.60), clampf(0.4546 + (z + 3.04) * 0.31, 0.3, 0.97)))
	for j in sz - 1:
		for i in sx - 1:
			var a := j * sx + i
			idx.append_array([a, a + 1, a + sx, a + 1, a + sx + 1, a + sx])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, src.surface_get_material(0))
	return m

var current_room := "bedroom"
var _mesh_inst: MeshInstance3D
var _dyn_mesh: ArrayMesh
var _mat: Material
var _grab_body: StaticBody3D
var _grab_col: CollisionShape3D
var _grab_shape: ConcavePolygonShape3D
var _bed_pad_body: StaticBody3D

# Cloth nodes
var _pos := PackedVector3Array()
var _prev := PackedVector3Array()
var _ca := PackedInt32Array()      # distance constraints: node a, node b, rest length, stiffness
var _cb := PackedInt32Array()
var _cl := PackedFloat32Array()
var _cs := PackedFloat32Array()
var _last_hit_pt := Vector3.ZERO

# High-res mesh binding to bilinear grid
var _base_verts := PackedVector3Array()
var _uvs := PackedVector2Array()
var _indices := PackedInt32Array()
var _bind_cell := PackedInt32Array()
var _bind_fu := PackedFloat32Array()
var _bind_fv := PackedFloat32Array()
var _bind_rest := PackedVector3Array()
var _deformed_verts := PackedVector3Array()
var _deformed_norms := PackedVector3Array()
var _out_verts := PackedVector3Array()
var _out_norms := PackedVector3Array()
var _out_uvs := PackedVector2Array()
var _out_indices := PackedInt32Array()
var _norm_sign := 1.0

var _held := false
var _grab_idx := -1
var _grab_target := Vector3.ZERO
var _active := false
var _settle_timer := 0.0
var _bounds_min := Vector3.ZERO
var _bounds_max := Vector3.ZERO
var _player: CharacterBody3D
var _probe_shape: SphereShape3D
var _probe_prm: PhysicsShapeQueryParameters3D
var _ray_prm: PhysicsRayQueryParameters3D
var _sfx: AudioStreamPlayer3D
var _move_sfx: AudioStreamPlayer3D
var _move_cooldown := 0.0
var _take_streams := []
var _drop_streams := []
var body_caps: Array = []      # [a, b, radius] world capsules of whoever lies on the bed: the cloth drapes over them
var _pins := PackedInt32Array()          # nodes Mita is dragging (a whole edge row), kept at _pin_c + offset
var _pin_off := PackedVector3Array()
var _pin_c := Vector3.ZERO
var _pin_idle := 0.0                     # seconds since the pinned edge last moved
var _caps_n := 0


func setup(mesh_res: Mesh, room_name: String) -> void:
	current_room = room_name
	var arr := mesh_res.surface_get_arrays(0)
	_base_verts = arr[Mesh.ARRAY_VERTEX]
	_uvs = arr[Mesh.ARRAY_TEX_UV]
	_indices = arr[Mesh.ARRAY_INDEX]
	var orig_n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var sign_sum := 0.0
	for t in range(_indices.size() / 3):
		var a := _indices[t * 3]
		var b := _indices[t * 3 + 1]
		var c := _indices[t * 3 + 2]
		var cr := (_base_verts[b] - _base_verts[a]).cross(_base_verts[c] - _base_verts[a])
		sign_sum += cr.dot(orig_n[a])
	_norm_sign = 1.0 if sign_sum >= 0.0 else -1.0

	var base_mat := mesh_res.surface_get_material(0)
	if base_mat:
		_mat = base_mat.duplicate()
		if _mat is BaseMaterial3D:
			(_mat as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED

	var nv := _base_verts.size()
	var nidx := _indices.size()
	_out_verts.resize(nv * 2)
	_out_norms.resize(nv * 2)
	_out_uvs.resize(nv * 2)
	_out_indices.resize(nidx * 2)
	for i in range(nv):
		_out_uvs[i] = _uvs[i]
		_out_uvs[nv + i] = _uvs[i]
	for t in range(nidx / 3):
		var i0 := _indices[t * 3]
		var i1 := _indices[t * 3 + 1]
		var i2 := _indices[t * 3 + 2]
		_out_indices[t * 3] = i0
		_out_indices[t * 3 + 1] = i1
		_out_indices[t * 3 + 2] = i2
		_out_indices[nidx + t * 3] = nv + i0
		_out_indices[nidx + t * 3 + 1] = nv + i2
		_out_indices[nidx + t * 3 + 2] = nv + i1

	_build_cloth_grid()
	_rebuild_mesh()

	_mesh_inst = MeshInstance3D.new()
	_mesh_inst.name = "BlanketMesh"
	_mesh_inst.mesh = _dyn_mesh
	_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_inst)

	_grab_body = StaticBody3D.new()
	_grab_body.name = "BlanketGrabBody"
	_grab_body.collision_layer = 2
	_grab_body.collision_mask = 0
	add_child(_grab_body)

	_grab_col = CollisionShape3D.new()
	_grab_shape = ConcavePolygonShape3D.new()
	_grab_shape.backface_collision = true
	_grab_col.shape = _grab_shape
	_grab_body.add_child(_grab_col)
	_update_grab_collider()

	# Proxy surface collider on Layer 8 when blanket lies over the bed
	_bed_pad_body = StaticBody3D.new()
	_bed_pad_body.name = "BlanketSurfacePad"
	_bed_pad_body.collision_layer = 8
	_bed_pad_body.collision_mask = 0
	var pad_col := CollisionShape3D.new()
	var pad_box := BoxShape3D.new()
	pad_box.size = Vector3(1.66, 0.058, 2.12)
	pad_col.shape = pad_box
	pad_col.position = Vector3(7.648, 0.556, -2.315)
	_bed_pad_body.add_child(pad_col)
	add_child(_bed_pad_body)

	_sfx = AudioStreamPlayer3D.new()
	_sfx.max_distance = 7.5
	_sfx.volume_db = -5.5
	add_child(_sfx)

	_move_sfx = AudioStreamPlayer3D.new()
	_move_sfx.max_distance = 7.5
	_move_sfx.volume_db = -10.5
	if ResourceLoader.exists(MOVE_CLOTH):
		_move_sfx.stream = load(MOVE_CLOTH) as AudioStream
	add_child(_move_sfx)

	_probe_shape = SphereShape3D.new()
	_probe_shape.radius = 0.030
	_probe_prm = PhysicsShapeQueryParameters3D.new()
	_probe_prm.shape = _probe_shape
	_probe_prm.collision_mask = 11
	_ray_prm = PhysicsRayQueryParameters3D.new()
	_ray_prm.collision_mask = 11
	_refresh_bounds()
	_refresh_physics_refs()
	_active = true


func _ready() -> void:
	add_to_group("blanket")
	_refresh_physics_refs()


func _refresh_physics_refs() -> void:
	if not _player and is_inside_tree():
		_player = get_tree().get_first_node_in_group("player") as CharacterBody3D
	var ex: Array[RID] = []
	if _grab_body:
		ex.append(_grab_body.get_rid())
	if _bed_pad_body:
		ex.append(_bed_pad_body.get_rid())
	if _player:
		ex.append(_player.get_rid())
	var mita := get_tree().get_first_node_in_group("mita") as CollisionObject3D if is_inside_tree() else null
	if mita:
		ex.append(mita.get_rid())
	if _probe_prm:
		_probe_prm.exclude = ex
	if _ray_prm:
		_ray_prm.exclude = ex


func _exit_tree() -> void:
	if _sfx:
		_sfx.stop()
		_sfx.stream = null
	if _move_sfx:
		_move_sfx.stop()
		_move_sfx.stream = null
	_take_streams.clear()
	_drop_streams.clear()
	_player = null
	_probe_prm = null
	_probe_shape = null
	_ray_prm = null


func _build_cloth_grid() -> void:
	var min_p := Vector3(1e9, 1e9, 1e9)
	var max_p := Vector3(-1e9, -1e9, -1e9)
	for v in _base_verts:
		min_p = min_p.min(v)
		max_p = max_p.max(v)
	var span := max_p - min_p
	_pos.resize(NX * NZ)
	_prev.resize(NX * NZ)

	for j in range(NZ):
		var fv := float(j) / float(NZ - 1)
		var gz := lerpf(min_p.z, max_p.z, fv)
		for i in range(NX):
			var fu := float(i) / float(NX - 1)
			var gx := lerpf(min_p.x, max_p.x, fu)
			# Average nearby blanket surface Y so overhanging skirt starts draped cleanly
			var sum_y := 0.0
			var wsum := 0.0
			for v in _base_verts:
				var d2 := Vector2(v.x - gx, v.z - gz).length_squared()
				var w := 1.0 / (d2 + 0.02)
				sum_y += v.y * w
				wsum += w
			var p := Vector3(gx, sum_y / maxf(wsum, 1e-5), gz)
			var id := j * NX + i
			_pos[id] = p
			_prev[id] = p

	# Distance & diagonal/bend springs
	for j in range(NZ):
		for i in range(NX):
			var id := j * NX + i
			if i + 1 < NX: _add_constraint(id, id + 1, 0.92)
			if j + 1 < NZ: _add_constraint(id, id + NX, 0.92)
			if i + 1 < NX and j + 1 < NZ:
				_add_constraint(id, (j + 1) * NX + (i + 1), 0.70)
				_add_constraint(id + 1, (j + 1) * NX + i, 0.70)
			if i + 2 < NX: _add_constraint(id, id + 2, 0.45)
			if j + 2 < NZ: _add_constraint(id, id + 2 * NX, 0.45)

	# Bind every vertex of the duvet mesh to its grid cell + local rest delta
	var nverts := _base_verts.size()
	_bind_cell.resize(nverts)
	_bind_fu.resize(nverts)
	_bind_fv.resize(nverts)
	_bind_rest.resize(nverts)
	_deformed_verts.resize(nverts)
	_deformed_norms.resize(nverts)
	var step_x := maxf(span.x / float(NX - 1), 1e-4)
	var step_z := maxf(span.z / float(NZ - 1), 1e-4)

	for vi in range(nverts):
		var v := _base_verts[vi]
		var fx := clampf((v.x - min_p.x) / step_x, 0.0, float(NX - 1) - 0.001)
		var fz := clampf((v.z - min_p.z) / step_z, 0.0, float(NZ - 1) - 0.001)
		var ci := int(floor(fx))
		var cj := int(floor(fz))
		var fu := fx - float(ci)
		var fvz := fz - float(cj)
		_bind_cell[vi] = cj * NX + ci
		_bind_fu[vi] = fu
		_bind_fv[vi] = fvz
		var gp := _interp_grid(cj * NX + ci, fu, fvz)
		_bind_rest[vi] = v - gp


func _add_constraint(a: int, b: int, stiff: float) -> void:
	_ca.append(a)
	_cb.append(b)
	_cl.append(_pos[a].distance_to(_pos[b]))
	_cs.append(stiff)


func _interp_grid(c00: int, fu: float, fv: float) -> Vector3:
	var p00 := _pos[c00]
	var p10 := _pos[c00 + 1]
	var p01 := _pos[c00 + NX]
	var p11 := _pos[c00 + NX + 1]
	return p00.lerp(p10, fu).lerp(p01.lerp(p11, fu), fv)


func _rebuild_mesh() -> void:
	var nv := _base_verts.size()
	for vi in range(nv):
		var p := _interp_grid(_bind_cell[vi], _bind_fu[vi], _bind_fv[vi]) + _bind_rest[vi] * 0.45
		p.y = maxf(p.y, 0.020)
		_deformed_verts[vi] = p
		_deformed_norms[vi] = Vector3.ZERO

	# Recompute smooth vertex normals matching original winding sign
	var ntri := _indices.size() / 3
	for t in range(ntri):
		var i0 := _indices[t * 3]
		var i1 := _indices[t * 3 + 1]
		var i2 := _indices[t * 3 + 2]
		var fn := (_deformed_verts[i1] - _deformed_verts[i0]).cross(_deformed_verts[i2] - _deformed_verts[i0]) * _norm_sign
		_deformed_norms[i0] += fn
		_deformed_norms[i1] += fn
		_deformed_norms[i2] += fn
	for vi in range(nv):
		var n := _deformed_norms[vi]
		n = n.normalized() if n.length_squared() > 1e-8 else Vector3.UP
		_deformed_norms[vi] = n
		_out_verts[vi] = _deformed_verts[vi]
		_out_norms[vi] = n
		var bp := _deformed_verts[vi] - n * 0.005
		bp.y = maxf(bp.y, 0.015)
		_out_verts[nv + vi] = bp
		_out_norms[nv + vi] = Vector3.UP        # the underside is lit like the top: no black folds

	if not _dyn_mesh:
		_dyn_mesh = ArrayMesh.new()
	_dyn_mesh.clear_surfaces()
	var surf := []
	surf.resize(Mesh.ARRAY_MAX)
	surf[Mesh.ARRAY_VERTEX] = _out_verts
	surf[Mesh.ARRAY_NORMAL] = _out_norms
	surf[Mesh.ARRAY_TEX_UV] = _out_uvs
	surf[Mesh.ARRAY_INDEX] = _out_indices
	_dyn_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surf)
	if _mat:
		_dyn_mesh.surface_set_material(0, _mat)


func is_held() -> bool:
	return _held


func is_held_by_player() -> bool:
	return _held


# Mita takes the whole edge row j (0 = the head end) and drags it with pin_move(): she pulls the blanket like a sheet.
func pin_row(j: int) -> Vector3:
	_pins.clear()
	_pin_off.clear()
	var c := Vector3.ZERO
	for i in NX:
		c += _pos[j * NX + i]
	c /= float(NX)
	for i in NX:
		_pins.append(j * NX + i)
		_pin_off.append(_pos[j * NX + i] - c)
	_pin_c = c
	_active = true
	_settle_timer = 0.0
	_wake_resting_props()
	_play_cloth(true)
	return c


func pin_move(c: Vector3) -> void:
	if c.distance_squared_to(_pin_c) > 1e-8:
		_pin_idle = 0.0
		_active = true
	_pin_c = c


func unpin() -> void:
	_pins.clear()
	_pin_off.clear()
	_active = true
	_settle_timer = 0.0
	_play_cloth(false)


func is_pinned() -> bool:
	return not _pins.is_empty()


func node_near(pt: Vector3) -> Vector3:
	var best := _pos[0]
	for p in _pos:
		if p.distance_squared_to(pt) < best.distance_squared_to(pt):
			best = p
	return best


func _on_mattress(p: Vector3) -> bool:
	return p.x >= 6.6 and p.x <= 8.7 and p.z >= -4.0 and p.z <= -1.1 and p.y >= 0.3


func on_bed() -> bool:
	var n := 0
	for p in _pos:
		if _on_mattress(p):
			n += 1
	return n >= _pos.size() / 3


# Is the cloth lying over the body described by caps? (enough nodes above it)
func is_covering(caps: Array) -> bool:
	var n := 0
	for p in _pos:
		for c in caps:
			var a: Vector3 = c[0]
			var ab: Vector3 = (c[1] as Vector3) - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			var q := a + ab * t
			if Vector2(p.x - q.x, p.z - q.z).length() < float(c[2]) + 0.2 and p.y > q.y + float(c[2]) * 0.5:
				n += 1
				break
	return n >= 3


func _update_body_caps() -> void:
	var caps: Array = []
	var mita := get_tree().get_first_node_in_group("mita")
	if mita and mita.has_method("lie_capsules"):
		caps.append_array(mita.call("lie_capsules"))
	if _player and bool(_player.get("_lying")):
		var t = _player.get("_seated_target")
		if t is SeatProp and (t as SeatProp).prop_label == "Bed":
			var h: Vector3 = (t as SeatProp).get_seat_pose(_player.global_position)["seat_pos"] + Vector3(0.0, 0.13, 0.0)
			caps.append([h + Vector3(0.0, 0.0, -0.45), h, 0.17])
			caps.append([h, h + Vector3(0.0, 0.0, 0.85), 0.13])
	body_caps = caps
	if caps.size() != _caps_n:      # someone lay down or got up: let the cloth settle over / off them
		_caps_n = caps.size()
		_active = true
		_settle_timer = 0.0


func set_hit_hint(pt: Vector3) -> void:
	_last_hit_pt = pt


func get_prompt() -> String:
	return "[E] Release Blanket" if _held else "[E] Grab Blanket"


func interact() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_method("toggle_blanket"):
		player.call("toggle_blanket", self, _last_hit_pt)


func interact_from(actor: Node) -> void:
	if actor and actor.has_method("toggle_blanket"):
		actor.call("toggle_blanket", self, _last_hit_pt)
	else:
		interact()


func grab(hit_pt: Vector3) -> void:
	_refresh_physics_refs()
	_held = true
	_active = true
	_settle_timer = 0.0
	var best_i := 0
	var best_d := 1e9
	for i in range(_pos.size()):
		var d := _pos[i].distance_squared_to(hit_pt)
		if d < best_d:
			best_d = d
			best_i = i
	_grab_idx = best_i
	_grab_target = _pos[best_i]
	if _bed_pad_body:
		_bed_pad_body.collision_layer = 0
	if _grab_body:
		_grab_body.collision_layer = 0
	_wake_resting_props()
	_play_cloth(true)


func release() -> void:
	_held = false
	_grab_idx = -1
	_active = true
	_settle_timer = 0.0
	if _grab_body:
		_grab_body.collision_layer = 2
	_update_grab_collider()
	_play_cloth(false)


func _update_grab_collider() -> void:
	if not _grab_shape or _indices.is_empty():
		return
	var faces := PackedVector3Array()
	faces.resize(_indices.size())
	for k in range(_indices.size()):
		faces[k] = _deformed_verts[_indices[k]]
	_grab_shape.set_faces(faces)


func update_grab_target(target_pos: Vector3) -> void:
	_grab_target = target_pos


func _physics_process(delta: float) -> void:
	if not _player:
		_refresh_physics_refs()
	_update_body_caps()
	if not _active:
		if _should_wake_from_player():
			_active = true
			_settle_timer = 0.0
		else:
			return

	_move_cooldown = maxf(0.0, _move_cooldown - delta)
	var dt := minf(delta, 0.025)
	var dt2 := dt * dt
	var space := get_world_3d().direct_space_state if is_inside_tree() else null

	# Verlet integration
	var ncount := _pos.size()
	for i in range(ncount):
		var cur := _pos[i]
		var vel := (cur - _prev[i]) * 0.92
		if vel.length() > 0.045:
			vel = vel.normalized() * 0.045
		_prev[i] = cur
		_pos[i] = cur + vel + Vector3(0.0, -9.8, 0.0) * dt2

	if _held and _grab_idx >= 0:
		var prev_g := _pos[_grab_idx]
		var safe_t := Vector3(
			clampf(_grab_target.x, -9.4, 15.8),
			maxf(_grab_target.y, 0.05),
			clampf(_grab_target.z, -4.5, 4.5)
		)
		safe_t = _push_out_player(safe_t, 0.40)
		if space and _player and _ray_prm:
			var eye := _player.global_position + Vector3(0.0, 0.48, 0.0)
			if eye.distance_squared_to(safe_t) > 1e-4:
				_ray_prm.from = eye
				_ray_prm.to = safe_t
				var rhit := space.intersect_ray(_ray_prm)
				if not rhit.is_empty():
					safe_t = (rhit["position"] as Vector3) + (rhit["normal"] as Vector3) * 0.045
		safe_t = _collide_fast(safe_t)
		if space:
			safe_t = _collide_world(space, safe_t)
		var next_g := prev_g.move_toward(safe_t, 0.07)
		if space and _ray_prm and prev_g.distance_squared_to(next_g) > 0.0002:
			_ray_prm.from = prev_g
			_ray_prm.to = next_g
			var mhit := space.intersect_ray(_ray_prm)
			if not mhit.is_empty():
				next_g = (mhit["position"] as Vector3) + (mhit["normal"] as Vector3) * 0.025
		next_g = _collide_fast(next_g)
		if space:
			next_g = _collide_world(space, next_g)
		_pos[_grab_idx] = next_g
		_prev[_grab_idx] = next_g
		if _move_cooldown <= 0.0 and prev_g.distance_to(next_g) / maxf(dt, 0.001) > 0.35:
			_move_cooldown = 0.45
			if _move_sfx and _move_sfx.stream and not _move_sfx.playing:
				_move_sfx.global_position = next_g
				_move_sfx.pitch_scale = randf_range(0.92, 1.08)
				_move_sfx.play()

	_pin_idle += dt
	for k in _pins.size():
		var pi := _pins[k]
		_pos[pi] = _pos[pi].move_toward(_pin_c + _pin_off[k], 0.07)
		_prev[pi] = _pos[pi]

	# Distance constraints + fast player/bed/floor + world Jolt collisions
	for _it in range(5):
		for ci in _ca.size():
			var ia := _ca[ci]
			var ib := _cb[ci]
			var dvec := _pos[ib] - _pos[ia]
			var d := dvec.length()
			if d > 1e-5:
				var corr := dvec * (((d - _cl[ci]) / d) * 0.5 * _cs[ci])
				if _held and ia == _grab_idx:
					_pos[ib] -= corr * 1.4
				elif _held and ib == _grab_idx:
					_pos[ia] += corr * 1.4
				else:
					_pos[ia] += corr
					_pos[ib] -= corr
		if _held and _grab_idx >= 0:
			_pos[_grab_idx] = _prev[_grab_idx]
		for pi2 in _pins:
			_pos[pi2] = _prev[pi2]

		var do_world := space != null and _it == 3
		for i in range(ncount):
			if (_held and i == _grab_idx) or _pins.has(i):
				continue
			var orig_p := _pos[i]
			var np := _collide_fast(orig_p)
			if do_world:
				np = _collide_world(space, np)
			var pcorr := np - orig_p
			if pcorr.length_squared() > 1e-8:
				_pos[i] = np
				var cn := pcorr.normalized()
				var vel_post := np - _prev[i]
				var vn := vel_post.dot(cn)
				if vn > 0.0:
					_prev[i] += cn * (vn * 0.92)
				var vt := vel_post - cn * vn
				_prev[i] += vt * 0.5

	_refresh_bounds()
	_rebuild_mesh()

	var max_motion := 0.0
	for i in range(ncount):
		max_motion = maxf(max_motion, _pos[i].distance_squared_to(_prev[i]))

	if not _held and (_pins.is_empty() or _pin_idle > 0.6):
		if max_motion < 0.0008:
			_settle_timer += dt
			if _settle_timer >= 0.35:
				_active = false
				_update_grab_collider()
				_update_bed_pad()
		else:
			_settle_timer = 0.0


func _refresh_bounds() -> void:
	if _pos.is_empty():
		return
	var bmin := _pos[0]
	var bmax := _pos[0]
	var sum_x := 0.0
	for p in _pos:
		bmin = bmin.min(p)
		bmax = bmax.max(p)
		sum_x += p.x
	_bounds_min = bmin
	_bounds_max = bmax
	var avg_x := sum_x / float(_pos.size())
	if avg_x < -5.15:
		current_room = "kitchen"
	elif avg_x < 4.15:
		current_room = "main"
	elif avg_x < 11.15:
		current_room = "bedroom"
	else:
		current_room = "bathroom"


func _should_wake_from_player() -> bool:
	if not _player:
		return false
	var pp := _player.global_position
	var r := 0.345
	if pp.x + r < _bounds_min.x or pp.x - r > _bounds_max.x:
		return false
	if pp.z + r < _bounds_min.z or pp.z - r > _bounds_max.z:
		return false
	if pp.y + 0.90 < _bounds_min.y or pp.y - 0.90 > _bounds_max.y:
		return false
	var r2 := r * r
	for p in _pos:
		if p.y >= pp.y - 0.90 and p.y <= pp.y + 0.90:
			var dx := p.x - pp.x
			var dz := p.z - pp.z
			if dx * dx + dz * dz < r2:
				return true
	return false


func _wake_resting_props() -> void:
	if not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	if not space:
		return
	var size := (_bounds_max - _bounds_min).max(Vector3(0.4, 0.25, 0.4)) + Vector3(0.16, 0.24, 0.16)
	var center := (_bounds_min + _bounds_max) * 0.5 + Vector3(0.0, 0.06, 0.0)
	var box := BoxShape3D.new()
	box.size = size
	var prm := PhysicsShapeQueryParameters3D.new()
	prm.shape = box
	prm.collision_mask = 2
	prm.transform = Transform3D(Basis.IDENTITY, center)
	for hit in space.intersect_shape(prm, 24):
		var col: Object = hit.get("collider")
		if col is BookProp and not (col as RigidBody3D).freeze:
			(col as RigidBody3D).sleeping = false


func _push_out_player(p: Vector3, min_r: float) -> Vector3:
	if not _player:
		return p
	if bool(_player.get("_lying")):
		return p                  # on the bed the player's body is in body_caps instead
	var pp := _player.global_position
	if p.y < pp.y - 0.90 or p.y > pp.y + 0.92:
		return p
	var dx := p.x - pp.x
	var dz := p.z - pp.z
	var d2 := dx * dx + dz * dz
	if d2 < min_r * min_r:
		if d2 > 1e-6:
			var inv := min_r / sqrt(d2)
			p.x = pp.x + dx * inv
			p.z = pp.z + dz * inv
		else:
			var fwd := -_player.global_basis.z
			var h := Vector2(fwd.x, fwd.z).normalized()
			if h.length_squared() < 0.01:
				h = Vector2(0.0, -1.0)
			p.x = pp.x + h.x * min_r
			p.z = pp.z + h.y * min_r
	return p


func _collide_fast(p: Vector3) -> Vector3:
	p.x = clampf(p.x, -9.4, 15.8)
	p.z = clampf(p.z, -4.5, 4.5)
	p.y = maxf(p.y, 0.024)
	p = _push_out_player(p, 0.36)

	# Mattress fast box [6.80..8.49, 0..0.542, -3.88..-1.23] keeps drape taut across 4 iterations
	if p.x > 6.80 and p.x < 8.49 and p.z > -3.88 and p.z < -1.23 and p.y < REST_Y:
		var dl := p.x - 6.80
		var dr := 8.49 - p.x
		var du := REST_Y - p.y
		var df := -1.23 - p.z
		var m := minf(minf(dl, dr), minf(du, df))
		if m == du:
			p.y = REST_Y
		elif m == dl:
			p.x = 6.80
		elif m == dr:
			p.x = 8.49
		else:
			p.z = -1.23
	for c in body_caps:
		p = _out_of_capsule(p, c[0], c[1], float(c[2]) + 0.03)
	return p


func _out_of_capsule(p: Vector3, a: Vector3, b: Vector3, r: float) -> Vector3:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	var q := a + ab * t
	var d := p - q
	var l := d.length()
	if l >= r:
		return p
	var dir := d / l if l > 1e-4 else Vector3.UP
	if dir.y < 0.25:
		dir = Vector3(dir.x, 0.25, dir.z).normalized()   # cloth beside the body rides up over it, never through the mattress
	return q + dir * r


func _collide_world(space: PhysicsDirectSpaceState3D, p: Vector3) -> Vector3:
	if not _probe_prm:
		return p
	var cur := p
	var margin := 0.022
	for _pass in range(2):
		_probe_prm.transform = Transform3D(Basis.IDENTITY, cur)
		var info := space.get_rest_info(_probe_prm)
		if info.is_empty():
			break
		var n: Vector3 = info["normal"]
		var pt: Vector3 = info["point"]
		if cur.y < 0.08 and n.y < -0.5:
			cur.y = maxf(cur.y, 0.024)
			break
		var dist := (cur - pt).dot(n)
		if dist < margin:
			cur += n * (margin - dist)
		else:
			break
	return cur


func _update_bed_pad() -> void:
	if not _bed_pad_body:
		return
	var on_bed := 0
	for p in _pos:
		if p.x >= 6.80 and p.x <= 8.50 and p.z >= -3.60 and p.z <= -1.22 and p.y >= 0.48:
			on_bed += 1
	_bed_pad_body.collision_layer = 8 if on_bed >= 18 else 0


func _play_cloth(is_take: bool) -> void:
	if not _sfx:
		return
	if is_take and _take_streams.is_empty():
		for p in TAKE_CLOTHS:
			var s := load(p) as AudioStream
			if s: _take_streams.append(s)
	elif not is_take and _drop_streams.is_empty():
		for p in DROP_CLOTHS:
			var s := load(p) as AudioStream
			if s: _drop_streams.append(s)
	var pool := _take_streams if is_take else _drop_streams
	if pool.is_empty():
		return
	var st := pool[randi() % pool.size()] as AudioStream
	if st:
		_sfx.stream = st
		_sfx.pitch_scale = randf_range(0.95, 1.05)
		_sfx.global_position = _pos[_grab_idx] if _grab_idx >= 0 else _pos[3 * NX + 3]
		_sfx.play()
