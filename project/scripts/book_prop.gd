class_name BookProp
extends RigidBody3D

signal picked_up(book: BookProp)

const TAKE_SFXS := [
	"res://assets/audio/book_take_1.ogg",
	"res://assets/audio/book_take_2.ogg",
	"res://assets/audio/book_take_3.ogg",
	"res://assets/audio/book_take_4.ogg",
]
const DROP_SFXS := [
	"res://assets/audio/book_drop_1.ogg",
	"res://assets/audio/book_drop_2.ogg",
	"res://assets/audio/book_drop_3.ogg",
]
const PILLOW_TAKE_SFXS := [
	"res://assets/audio/pillow_take_1.ogg",
	"res://assets/audio/pillow_take_2.ogg",
	"res://assets/audio/pillow_take_3.ogg",
]
const PILLOW_DROP_SFXS := [
	"res://assets/audio/pillow_drop_1.ogg",
	"res://assets/audio/pillow_drop_2.ogg",
	"res://assets/audio/pillow_drop_3.ogg",
]

var prop_label := "Book"
var book_size := Vector3(0.06, 0.30, 0.22)
var _saved_box_size := Vector3(0.06, 0.30, 0.22)
var current_room := "main"
var box_shape: BoxShape3D
var app_data := {}
var _held := false
var _is_open := false
var _app_session: AppSession
var _open_root: Node3D
var _screen_mesh: MeshInstance3D
var _screen_mat: StandardMaterial3D
var _ghost_open_mesh: BoxMesh
var _armed_drop_sfx := false
var _sfx_player: AudioStreamPlayer3D
var _mesh_node: MeshInstance3D
var _squish := 0.0
var _squish_vel := 0.0
var _take_streams := []
var _drop_streams := []
var _min_axis := 0 # 0:X thin (standing), 1:Y thin (flat), 2:Z thin


func setup(mesh_res: Mesh, sz: Vector3, room_name: String, world_pos: Vector3, init_quat: Quaternion, label_txt: String = "Book") -> void:
	prop_label = label_txt
	book_size = sz
	current_room = room_name
	position = world_pos
	quaternion = init_quat

	if sz.y <= sz.x and sz.y <= sz.z:
		_min_axis = 1
	elif sz.z <= sz.x and sz.z <= sz.y:
		_min_axis = 2
	else:
		_min_axis = 0

	if prop_label == "Folder Box":
		mass = 1.2
	elif prop_label == "Pillow":
		mass = 0.24
	else:
		mass = 0.65
	gravity_scale = 1.0
	linear_damp = 1.4 if is_pillow() else 1.6
	angular_damp = 2.4 if is_pillow() else 4.8
	continuous_cd = true
	can_sleep = true

	var pm := PhysicsMaterial.new()
	pm.friction = 0.85 if is_pillow() else 0.88
	pm.bounce = 0.14 if is_pillow() else 0.04
	physics_material_override = pm

	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	collision_layer = 2
	collision_mask = 10
	contact_monitor = true
	max_contacts_reported = 3
	body_entered.connect(_on_body_entered)

	_mesh_node = MeshInstance3D.new()
	_mesh_node.name = "BookMesh"
	_mesh_node.mesh = mesh_res
	_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_node)

	var col := CollisionShape3D.new()
	box_shape = BoxShape3D.new()
	_saved_box_size = Vector3(maxf(sz.x, 0.025), maxf(sz.y, 0.025), maxf(sz.z, 0.035))
	box_shape.size = _saved_box_size
	box_shape.margin = 0.004
	col.shape = box_shape
	add_child(col)

	_sfx_player = AudioStreamPlayer3D.new()
	_sfx_player.max_distance = 7.5
	_sfx_player.volume_db = -5.5
	add_child(_sfx_player)


func set_app_data(data: Dictionary) -> void:
	app_data = data
	if not data.is_empty():
		prop_label = str(data.get("name", "App"))
		_decorate_app_book()


func _decorate_app_book() -> void:
	if not _mesh_node or is_pillow() or is_folder_box() or app_data.is_empty():
		return
	for old in _mesh_node.get_children():
		old.queue_free()

	var dims := [book_size.x, book_size.y, book_size.z]
	var t_ax := 0
	if dims[1] <= dims[0] and dims[1] <= dims[2]:
		t_ax = 1
	elif dims[2] <= dims[0] and dims[2] <= dims[1]:
		t_ax = 2
	var h_ax := 0
	var max_d := -1.0
	for k in range(3):
		if k != t_ax and dims[k] > max_d:
			max_d = dims[k]
			h_ax = k
	var d_ax := 3 - t_ax - h_ax

	var axes := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	var v_thin: Vector3 = axes[t_ax]
	var v_height: Vector3 = axes[h_ax]
	var v_depth: Vector3 = axes[d_ax]
	var l_thin: float = dims[t_ax]
	var l_height: float = dims[h_ax]
	var l_depth: float = dims[d_ax]

	var b := Transform3D(quaternion, Vector3.ZERO).basis
	var up_h := v_height if (b * v_height).y >= -0.25 else -v_height

	# Pick the outward-facing spine end facing toward the room center
	var room_ctr := Vector3(0.0, position.y, 0.0)
	if current_room == "bedroom":
		room_ctr = Vector3(7.5, position.y, -0.5)
	elif current_room == "kitchen":
		room_ctr = Vector3(-7.5, position.y, 1.0)
	var to_room := (room_ctr - position).normalized()
	var spine_sign := 1.0 if (b * v_depth).dot(to_room) >= 0.0 else -1.0

	var icon_tex := get_app_icon()
	var short_name := prop_label if prop_label.length() <= 18 else prop_label.substr(0, 17) + "…"
	var accent: Color = app_data.get("color", Color(0.95, 0.45, 0.65))

	# 1. Spine icon + vertical name facing outward on the shelf
	var z_sp := v_depth * spine_sign
	var x_sp_icon := up_h.cross(z_sp).normalized()
	var sp_base := z_sp * (l_depth * 0.5 + 0.0025)

	if icon_tex:
		var sp_icon := Sprite3D.new()
		sp_icon.texture = icon_tex
		sp_icon.shaded = true
		var tw := maxf(float(icon_tex.get_width()), 1.0)
		var th := maxf(float(icon_tex.get_height()), 1.0)
		var fit_s := minf(l_thin * 0.80, 0.030)
		sp_icon.pixel_size = fit_s / maxf(tw, th)
		sp_icon.transform = Transform3D(Basis(x_sp_icon, up_h, z_sp).orthonormalized(), sp_base + up_h * (l_height * 0.34))
		sp_icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mesh_node.add_child(sp_icon)

	var sp_lbl := Label3D.new()
	sp_lbl.text = short_name
	sp_lbl.shaded = true
	sp_lbl.font_size = 24
	sp_lbl.pixel_size = clampf((l_thin * 0.62) / 30.0, 0.00055, 0.0010)
	sp_lbl.modulate = Color(1.0, 0.98, 0.99)
	sp_lbl.outline_size = 7
	sp_lbl.outline_modulate = Color(0.12, 0.05, 0.14, 0.95)
	sp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sp_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sp_lbl.no_depth_test = false
	sp_lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var x_lbl := -up_h
	var y_lbl := z_sp.cross(x_lbl).normalized()
	var lbl_off := -up_h * (0.018 if icon_tex else 0.0)
	sp_lbl.transform = Transform3D(Basis(x_lbl, y_lbl, z_sp).orthonormalized(), sp_base + lbl_off)
	_mesh_node.add_child(sp_lbl)

	# 2. Cover icon + title on both +/- thin cover faces
	for cs: float in [1.0, -1.0]:
		var z_c := v_thin * cs
		var x_c := up_h.cross(z_c).normalized()
		var c_base := z_c * (l_thin * 0.5 + 0.0022)
		var c_basis := Basis(x_c, up_h, z_c).orthonormalized()

		if icon_tex:
			var cov_icon := Sprite3D.new()
			cov_icon.texture = icon_tex
			cov_icon.shaded = true
			var cw := maxf(float(icon_tex.get_width()), 1.0)
			var ch := maxf(float(icon_tex.get_height()), 1.0)
			var fit_c := minf(l_depth * 0.50, l_height * 0.28)
			cov_icon.pixel_size = fit_c / maxf(cw, ch)
			cov_icon.transform = Transform3D(c_basis, c_base + up_h * (l_height * 0.13))
			cov_icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_mesh_node.add_child(cov_icon)

		var cov_lbl := Label3D.new()
		cov_lbl.text = prop_label
		cov_lbl.shaded = true
		cov_lbl.font_size = 22
		cov_lbl.pixel_size = 0.00095
		cov_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cov_lbl.width = (l_depth * 0.84) / cov_lbl.pixel_size
		cov_lbl.modulate = Color(1.0, 0.98, 0.99)
		cov_lbl.outline_size = 6
		cov_lbl.outline_modulate = accent.darkened(0.75)
		cov_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cov_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cov_lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cov_lbl.transform = Transform3D(c_basis, c_base - up_h * (l_height * 0.17 if icon_tex else 0.0))
		_mesh_node.add_child(cov_lbl)


func is_app_book() -> bool:
	return not app_data.is_empty() and not is_pillow() and not is_folder_box()


func is_open() -> bool:
	return _is_open


func get_app_session() -> AppSession:
	return _app_session


func get_app_icon() -> Texture2D:
	if app_data.is_empty():
		return null
	return AppCatalog.get_icon_texture(str(app_data.get("icon", "")))


func _exit_tree() -> void:
	close_app(true)
	if _sfx_player:
		_sfx_player.stop()
		_sfx_player.stream = null
	_take_streams.clear()
	_drop_streams.clear()


func _process(delta: float) -> void:
	if _is_open and _app_session:
		_app_session.poll(delta)
		if _screen_mat and _app_session.texture:
			_screen_mat.albedo_texture = _app_session.texture
		if not _app_session.is_running():
			close_app()


func is_held() -> bool:
	return _held


func is_folder_box() -> bool:
	return prop_label == "Folder Box"


func is_pillow() -> bool:
	return prop_label == "Pillow"


# Basis that lays this prop flat on a horizontal surface (or upright if Folder Box)
func get_flat_basis(yaw: float) -> Basis:
	if _is_open or is_folder_box() or _min_axis == 1:
		return Basis(Vector3.UP, yaw)
	if _min_axis == 0:
		return Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, PI * 0.5)
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, PI * 0.5)


func get_flat_half_height() -> float:
	if _is_open:
		return 0.018
	if is_folder_box():
		return book_size.y * 0.5
	return minf(book_size.x, minf(book_size.y, book_size.z)) * 0.5


# Basis that stands this book upright spine-out on a shelf (thin side along local X, depth along Z)
func get_standing_basis(yaw: float) -> Basis:
	if _is_open:
		return Basis(Vector3.UP, yaw)
	if is_pillow():
		return get_flat_basis(yaw)
	if is_folder_box() or _min_axis == 0:
		return Basis(Vector3.UP, yaw)
	if _min_axis == 1:
		if book_size.z > book_size.x:
			return Basis(Vector3.UP, yaw) * Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))
		return Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, -PI * 0.5)
	return Basis(Vector3.UP, yaw + PI * 0.5)


func get_standing_half_height() -> float:
	if _is_open:
		return 0.018
	if is_pillow():
		return get_flat_half_height()
	if is_folder_box() or _min_axis == 0 or _min_axis == 2:
		return book_size.y * 0.5
	return maxf(book_size.x, book_size.z) * 0.5


func get_prompt() -> String:
	if _is_open:
		return "[LMB / F] Focus %s   [E] Take   [C] Close" % prop_label
	if is_app_book():
		return "[E] Take %s   [LMB / F] Open" % prop_label
	return "[E] Take %s" % prop_label


func interact() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_method("pickup_book"):
		player.call("pickup_book", self)


func interact_from(actor: Node) -> void:
	if actor and actor.has_method("pickup_book"):
		actor.call("pickup_book", self)
	else:
		interact()


func set_held(held: bool) -> void:
	_held = held
	if held:
		freeze = true
		collision_layer = 0
		collision_mask = 0
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		_armed_drop_sfx = false
		visible = true
		if is_pillow():
			_squish = 0.14
			_squish_vel = -0.8
		_play_random(true)
		picked_up.emit(self)


func wake_gravity() -> void:
	if _held or not freeze:
		return
	collision_layer = 2
	collision_mask = 10
	freeze = false
	sleeping = false
	_armed_drop_sfx = true


func get_mesh() -> Mesh:
	if _is_open:
		if not _ghost_open_mesh:
			_ghost_open_mesh = BoxMesh.new()
			_ghost_open_mesh.size = Vector3(0.44, 0.036, 0.32)
		return _ghost_open_mesh
	return _mesh_node.mesh if _mesh_node else null


func open_app() -> bool:
	if not is_app_book():
		return false
	if _is_open and _app_session and _app_session.is_running():
		return true
	_ensure_open_visuals()
	_app_session = AppSession.new()
	if not _app_session.start(app_data["cmd"]):
		_app_session = null
		return false
	if _screen_mat and _app_session.texture:
		_screen_mat.albedo_texture = _app_session.texture
	_is_open = true
	if _mesh_node:
		_mesh_node.visible = false
	if _open_root:
		_open_root.visible = true
	if box_shape:
		box_shape.size = Vector3(0.44, 0.036, 0.32)
	_play_random(true)
	return true


func close_app(quiet: bool = false) -> void:
	if _app_session:
		_app_session.shutdown()
		_app_session = null
	if not _is_open:
		return
	_is_open = false
	if _open_root:
		_open_root.visible = false
	if _mesh_node:
		_mesh_node.visible = true
	if box_shape:
		box_shape.size = _saved_box_size
	if not quiet:
		_play_random(false)


func screen_ray_to_pixel(ray_org: Vector3, ray_dir: Vector3) -> Dictionary:
	if not _is_open or not _screen_mesh or not _screen_mesh.is_inside_tree():
		return {"hit": false}
	var s_xf := _screen_mesh.global_transform
	var s_n := s_xf.basis.z.normalized()
	var s_ctr := s_xf.origin
	var denom := ray_dir.dot(s_n)
	if absf(denom) < 1e-4:
		return {"hit": false}
	var t := (s_ctr - ray_org).dot(s_n) / denom
	if t <= 0.02 or t > 4.5:
		return {"hit": false}
	var hit_pt := ray_org + ray_dir * t
	var delta := hit_pt - s_ctr
	var u := 0.5 + delta.dot(s_xf.basis.x.normalized()) / 0.40
	var v := 0.5 - delta.dot(s_xf.basis.y.normalized()) / 0.30
	if u < 0.0 or u > 1.0 or v < 0.0 or v > 1.0:
		return {"hit": false}
	return {
		"hit": true,
		"x": clampi(int(u * float(AppSession.WIDTH)), 0, AppSession.WIDTH - 1),
		"y": clampi(int(v * float(AppSession.HEIGHT)), 0, AppSession.HEIGHT - 1),
	}


func _ensure_open_visuals() -> void:
	if _open_root:
		return
	_open_root = Node3D.new()
	_open_root.name = "OpenBookSpread"
	add_child(_open_root)

	var cover_col: Color = app_data.get("color", Color(0.85, 0.48, 0.62))
	var cover_mat := StandardMaterial3D.new()
	cover_mat.albedo_color = cover_col
	cover_mat.roughness = 0.72

	var spine_mat := StandardMaterial3D.new()
	spine_mat.albedo_color = cover_col.darkened(0.28)
	spine_mat.roughness = 0.65

	var page_mat := StandardMaterial3D.new()
	page_mat.albedo_color = Color(0.965, 0.945, 0.905)
	page_mat.roughness = 0.9

	# Hardcover base + center spine groove
	var cover := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.44, 0.010, 0.32)
	cover.mesh = cm
	cover.material_override = cover_mat
	cover.position = Vector3(0.0, -0.012, 0.0)
	cover.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_open_root.add_child(cover)

	var spine := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.018, 0.014, 0.324)
	spine.mesh = sm
	spine.material_override = spine_mat
	spine.position = Vector3(0.0, -0.012, 0.0)
	spine.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_open_root.add_child(spine)

	# Left & Right page blocks under unified screen quad
	for sx in [-0.104, 0.104]:
		var pg := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.204, 0.012, 0.302)
		pg.mesh = pm
		pg.material_override = page_mat
		pg.position = Vector3(sx, -0.001, 0.0)
		pg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_open_root.add_child(pg)

	# Unified live application surface across open pages (4:3, 960x720)
	_screen_mesh = MeshInstance3D.new()
	_screen_mesh.name = "AppScreenQuad"
	var qm := QuadMesh.new()
	qm.size = Vector2(0.40, 0.30)
	_screen_mesh.mesh = qm
	_screen_mesh.rotation.x = -PI * 0.5
	_screen_mesh.position = Vector3(0.0, 0.006, 0.0)
	_screen_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_screen_mat = StandardMaterial3D.new()
	_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_screen_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_screen_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_screen_mesh.material_override = _screen_mat
	_open_root.add_child(_screen_mesh)


func drop_at(target_xform: Transform3D, vel: Vector3, room_name: String) -> void:
	_held = false
	current_room = room_name
	visible = true
	global_transform = target_xform
	collision_layer = 2
	collision_mask = 10
	freeze = false
	sleeping = false
	linear_velocity = vel
	if vel.length() > 0.65:
		angular_velocity = Vector3(randf_range(-0.5, 0.5), randf_range(-0.7, 0.7), randf_range(-0.5, 0.5))
	else:
		angular_velocity = Vector3.ZERO
	_armed_drop_sfx = true


func _physics_process(delta: float) -> void:
	if is_pillow() and _mesh_node and (absf(_squish) > 0.002 or absf(_squish_vel) > 0.004):
		var dt := minf(delta, 0.033)
		_squish_vel += (-_squish * 190.0 - _squish_vel * 16.0) * dt
		_squish = clampf(_squish + _squish_vel * dt, -0.32, 0.25)
		var sxz := 1.0 - _squish * 0.45
		_mesh_node.scale = Vector3(sxz, 1.0 + _squish, sxz)
		if absf(_squish) <= 0.002 and absf(_squish_vel) <= 0.004:
			_squish = 0.0
			_squish_vel = 0.0
			_mesh_node.scale = Vector3.ONE

	if freeze or _held or sleeping:
		return
	if global_position.y < -0.02:
		global_position.y = get_flat_half_height() + 0.01
		linear_velocity.y = maxf(linear_velocity.y, 0.0)


func _on_body_entered(_body: Node) -> void:
	if is_pillow() and absf(linear_velocity.y) > 0.15:
		_squish = minf(_squish, -0.18)
		_squish_vel = minf(_squish_vel, -2.6)
	if _armed_drop_sfx:
		_armed_drop_sfx = false
		_play_random(false)


func _play_random(is_take: bool) -> void:
	if not _sfx_player or not is_inside_tree():
		return
	var take_paths := PILLOW_TAKE_SFXS if is_pillow() else TAKE_SFXS
	var drop_paths := PILLOW_DROP_SFXS if is_pillow() else DROP_SFXS
	if is_take and _take_streams.is_empty():
		for p in take_paths:
			var s := load(p) as AudioStream
			if s: _take_streams.append(s)
	elif not is_take and _drop_streams.is_empty():
		for p in drop_paths:
			var s := load(p) as AudioStream
			if s: _drop_streams.append(s)
	var pool := _take_streams if is_take else _drop_streams
	if pool.is_empty():
		return
	var st := pool[randi() % pool.size()] as AudioStream
	if st:
		_sfx_player.stream = st
		_sfx_player.volume_db = -5.0 if is_pillow() else -5.5
		_sfx_player.pitch_scale = randf_range(0.94, 1.06)
		_sfx_player.play()
