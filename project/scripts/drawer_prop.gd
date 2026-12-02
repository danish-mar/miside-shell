class_name DrawerProp
extends Node3D

## Sliding furniture drawer that can be opened/closed and physically stores
## portable props (books, floppy disks, remote, snacks, mugs, bath items) inside.

const OPEN_SFX := "res://assets/audio/cabinet_open.ogg"
const CLOSE_SFX := "res://assets/audio/cabinet_close.ogg"

var prop_label := "Drawer"
var room_name := "main"
var slide_dir := Vector3.BACK
var slide_dist := 0.28
var is_open := false
var slide_t := 0.0

var _base_pos := Vector3.ZERO
var _tray_center_local := Vector3.ZERO
var _tray_inner_half := Vector3(0.18, 0.08, 0.14)
var _tray_floor_local_y := 0.0
var _stored := [] # Array[{node: Node3D, local_xf: Transform3D}]
var _body: StaticBody3D
var _sfx: AudioStreamPlayer3D
var _open_stream: AudioStream
var _close_stream: AudioStream
var _tween: Tween


func setup(cfg: Dictionary) -> void:
	name = str(cfg.get("name", "Drawer"))
	prop_label = str(cfg.get("label", "Drawer"))
	room_name = str(cfg.get("room", "main"))
	slide_dir = (cfg.get("slide_dir", Vector3.BACK) as Vector3).normalized()
	slide_dist = float(cfg.get("slide_dist", 0.28))
	_base_pos = cfg.get("base_pos", Vector3.ZERO) as Vector3
	position = _base_pos

	var tray_w := float(cfg.get("tray_w", 0.42))
	var tray_d := float(cfg.get("tray_d", 0.28))
	var tray_h := float(cfg.get("tray_h", 0.10))
	var floor_y := float(cfg.get("floor_local_y", -0.05))
	var wood_col: Color = cfg.get("wood_color", Color(0.54, 0.38, 0.26))
	_tray_floor_local_y = floor_y
	_tray_inner_half = Vector3(tray_w * 0.48, maxf(tray_h * 0.85, 0.06), tray_d * 0.48)

	# Build hollow 3D sliding tray behind front panel along -slide_dir
	var basis_z := -slide_dir # inward depth axis
	var basis_x := Vector3.UP.cross(basis_z).normalized()
	if basis_x.length_squared() < 0.01:
		basis_x = Vector3.RIGHT
	var in_basis := Basis(basis_x, Vector3.UP, basis_z)
	var tray_ctr_in_local := Vector3(0.0, floor_y + tray_h * 0.5, tray_d * 0.5 + 0.015)
	_tray_center_local = in_basis * tray_ctr_in_local

	var tray_root := Node3D.new()
	tray_root.name = "DrawerTray"
	tray_root.basis = in_basis
	add_child(tray_root)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = wood_col
	mat.roughness = 0.72

	var bottom_t := 0.014
	var wall_t := 0.014
	_add_panel(tray_root, Vector3(tray_w, bottom_t, tray_d), Vector3(0.0, floor_y + bottom_t * 0.5, tray_d * 0.5 + 0.012), mat)
	_add_panel(tray_root, Vector3(wall_t, tray_h, tray_d), Vector3(-tray_w * 0.5 + wall_t * 0.5, floor_y + tray_h * 0.5, tray_d * 0.5 + 0.012), mat)
	_add_panel(tray_root, Vector3(wall_t, tray_h, tray_d), Vector3(tray_w * 0.5 - wall_t * 0.5, floor_y + tray_h * 0.5, tray_d * 0.5 + 0.012), mat)
	_add_panel(tray_root, Vector3(tray_w, tray_h, wall_t), Vector3(0.0, floor_y + tray_h * 0.5, tray_d + 0.005), mat)

	_body = StaticBody3D.new()
	_body.collision_layer = 9 # Layer 1 (interact) + Layer 8 (surface for dropping/storing items)
	_body.collision_mask = 0
	tray_root.add_child(_body)

	# Bottom floor surface collider (supports placing any item cleanly inside)
	_add_box_col(_body, Vector3(tray_w, 0.024, tray_d + 0.04), Vector3(0.0, floor_y + 0.008, tray_d * 0.5 + 0.005))
	# Front face / handle click collider
	var front_h := maxf(float(cfg.get("front_h", tray_h + 0.04)), 0.11)
	var front_w := maxf(float(cfg.get("front_w", tray_w + 0.04)), 0.24)
	_add_box_col(_body, Vector3(front_w, front_h, 0.065), Vector3(0.0, float(cfg.get("front_y", floor_y + front_h * 0.5)), -0.015))

	_open_stream = load(OPEN_SFX) as AudioStream
	_close_stream = load(CLOSE_SFX) as AudioStream
	if not _open_stream:
		_open_stream = load("res://assets/audio/ui_click.ogg") as AudioStream
	if not _close_stream:
		_close_stream = _open_stream
	_sfx = AudioStreamPlayer3D.new()
	_sfx.max_distance = 6.5
	_sfx.volume_db = -9.0
	add_child(_sfx)


func _add_panel(par: Node3D, sz: Vector3, pos: Vector3, mat: Material) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	par.add_child(mi)


func _add_box_col(sb: StaticBody3D, sz: Vector3, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	cs.position = pos
	sb.add_child(cs)


func get_prompt() -> String:
	if is_open:
		var n := _stored.size()
		if n > 0:
			return "[E] Close %s (%d stored)" % [prop_label, n]
		return "[E] Close %s" % prop_label
	return "[E] Open %s" % prop_label


func interact() -> void:
	if is_open:
		_capture_items_inside()
	is_open = not is_open
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	var target := 1.0 if is_open else 0.0
	_tween.tween_method(_apply_slide, slide_t, target, 0.24)
	if is_inside_tree() and _sfx:
		_sfx.stream = _open_stream if is_open else _close_stream
		_sfx.pitch_scale = randf_range(0.95, 1.06)
		_sfx.play()


func interact_from(_actor: Node) -> void:
	interact()


func _apply_slide(t: float) -> void:
	slide_t = t
	position = _base_pos + slide_dir * (slide_dist * slide_t)
	var show_items := slide_t >= 0.20
	var keep := []
	for entry in _stored:
		var item := entry["node"] as Node3D
		if not item or not is_instance_valid(item):
			continue
		if item.has_method("is_held") and bool(item.call("is_held")):
			item.remove_meta("in_drawer")
			item.remove_meta("drawer_hidden")
			continue
		if show_items:
			item.remove_meta("in_drawer")
			item.remove_meta("drawer_hidden")
		else:
			item.set_meta("in_drawer", true)
			item.set_meta("drawer_hidden", true)
		item.visible = show_items
		item.global_transform = global_transform * (entry["local_xf"] as Transform3D)
		if item is RigidBody3D:
			var rb := item as RigidBody3D
			rb.freeze = true
			rb.collision_layer = 2 if show_items else 0
		keep.append(entry)
	_stored = keep


func _capture_items_inside() -> void:
	# Find any small props, books, or remote currently resting in this open tray
	_stored.clear()
	var root: Node = get_tree().current_scene if (get_tree() and get_tree().current_scene) else (get_tree().root if get_tree() else get_parent())
	if not root:
		return
	var inv := global_transform.affine_inverse()
	var candidates := []
	_collect_storable(root, candidates)
	for node in candidates:
		var nd := node as Node3D
		if not nd:
			continue
		if nd.has_meta("in_drawer"):
			continue
		if nd.has_method("is_held") and bool(nd.call("is_held")):
			continue
		var lp := inv * nd.global_position
		var rel := lp - _tray_center_local
		var max_r := maxf(_tray_inner_half.x, _tray_inner_half.z) + 0.08
		if Vector2(rel.x, rel.z).length() <= max_r and lp.y >= _tray_floor_local_y - 0.04 and lp.y <= _tray_floor_local_y + 0.28:
			if nd is RigidBody3D:
				(nd as RigidBody3D).freeze = true
			nd.set_meta("in_drawer", true)
			_stored.append({
				"node": nd,
				"local_xf": inv * nd.global_transform,
			})


func _collect_storable(n: Node, out: Array) -> void:
	if n is SmallProp or n is BookProp or n is RemoteProp:
		out.append(n)
		return
	for ch in n.get_children():
		_collect_storable(ch, out)
