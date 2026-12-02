class_name KitchenCupboards
extends Node3D

## Splits Kitchen Headset's 18 static cupboard doors into hinged interactive doors,
## carves recessed hollow cabinet cavities behind them, and stocks shelves with
## coffee beans, cereals, utensils, pasta, spices, mugs, and pantry rations.

const HINGED_SCRIPT := preload("res://scripts/hinged_prop.gd")
const OPEN_SFX := "res://assets/audio/cabinet_open.ogg"
const CLOSE_SFX := "res://assets/audio/cabinet_close.ogg"

var _doors := []
var _spawned_props: Array[SmallProp] = []
var _room_node: Node3D


func setup(house: Node3D, kitchen_room: Node3D, out_small_props: Array) -> void:
	name = "KitchenCupboards"
	_room_node = kitchen_room
	var kh := house.find_child("Kitchen Headset", true, false) as MeshInstance3D
	if not kh or not kh.mesh:
		return

	var door_specs := _build_door_specs()
	_split_headset_mesh(kh, door_specs)
	_build_cavity_boxes(kitchen_room)
	_stock_rations(out_small_props)


func get_doors() -> Array:
	return _doors


static func _aabb_mm(mn: Vector3, mx: Vector3) -> AABB:
	return AABB(mn, mx - mn)


static func _build_door_specs() -> Array:
	return [
		# ── Upper North Glass Cupboards (already hollow) ──
		{
			"name": "UpperGlassL", "noun": "Coffee & Cereal Cupboard", "axis": "y", "angle": -1.45,
			"hinge": Vector3(-7.54, 2.30, -2.32),
			"col_size": Vector3(0.57, 0.78, 0.08), "col_off": Vector3(0.285, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-7.55, 1.90, -2.36), Vector3(-6.972, 2.69, -2.28)),
			"s1_box": _aabb_mm(Vector3(-7.52, 1.96, -2.37), Vector3(-7.00, 2.64, -2.33)),
			"s0_nz_min": -2.0, "s0_nx_min": -2.0,
		},
		{
			"name": "UpperGlassR", "noun": "Tea & Cereal Cupboard", "axis": "y", "angle": 1.45,
			"hinge": Vector3(-6.40, 2.30, -2.32),
			"col_size": Vector3(0.57, 0.78, 0.08), "col_off": Vector3(-0.285, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-6.968, 1.90, -2.36), Vector3(-6.39, 2.69, -2.28)),
			"s1_box": _aabb_mm(Vector3(-6.95, 1.96, -2.37), Vector3(-6.43, 2.64, -2.33)),
			"s0_nz_min": -2.0, "s0_nx_min": -2.0,
		},
		# ── Upper West Wall Cupboards (above Fridge & Sink Corner) ──
		{
			"name": "UpperWest1", "noun": "Coffee Beans Cupboard", "axis": "y", "angle": 1.45,
			"hinge": Vector3(-9.74, 2.48, -2.96),
			"col_size": Vector3(0.08, 0.78, 0.48), "col_off": Vector3(0.0, 0.0, 0.24),
			"s0_box": _aabb_mm(Vector3(-9.754, 2.09, -2.965), Vector3(-9.69, 2.87, -2.486)),
			"carve_box": _aabb_mm(Vector3(-9.766, 2.09, -2.965), Vector3(-9.755, 2.87, -2.486)),
			"carve_nx": 0.7,
		},
		{
			"name": "UpperWest2", "noun": "Cereal Cupboard", "axis": "y", "angle": -1.45,
			"hinge": Vector3(-9.74, 2.48, -2.01),
			"col_size": Vector3(0.08, 0.78, 0.48), "col_off": Vector3(0.0, 0.0, -0.24),
			"s0_box": _aabb_mm(Vector3(-9.754, 2.09, -2.484), Vector3(-9.69, 2.87, -2.005)),
			"carve_box": _aabb_mm(Vector3(-9.766, 2.09, -2.484), Vector3(-9.755, 2.87, -2.005)),
			"carve_nx": 0.7,
		},
		{
			"name": "UpperWest3", "noun": "Pantry Cupboard", "axis": "y", "angle": 1.45,
			"hinge": Vector3(-9.74, 2.48, -1.96),
			"col_size": Vector3(0.08, 0.78, 0.48), "col_off": Vector3(0.0, 0.0, 0.24),
			"s0_box": _aabb_mm(Vector3(-9.754, 2.09, -1.968), Vector3(-9.69, 2.87, -1.481)),
			"carve_box": _aabb_mm(Vector3(-9.766, 2.09, -1.968), Vector3(-9.755, 2.87, -1.481)),
			"carve_nx": 0.7,
		},
		{
			"name": "UpperWest4", "noun": "Mug & Ration Cupboard", "axis": "y", "angle": -1.45,
			"hinge": Vector3(-9.74, 2.48, -0.99),
			"col_size": Vector3(0.08, 0.78, 0.48), "col_off": Vector3(0.0, 0.0, -0.24),
			"s0_box": _aabb_mm(Vector3(-9.754, 2.09, -1.479), Vector3(-9.69, 2.87, -0.985)),
			"carve_box": _aabb_mm(Vector3(-9.766, 2.09, -1.479), Vector3(-9.755, 2.87, -0.985)),
			"carve_nx": 0.7,
		},
		# ── Sink Corner Flip-Up Glass Doors ──
		{
			"name": "SinkGlassTop", "noun": "Dish Glass Cupboard", "axis": "z", "angle": 1.15,
			"hinge": Vector3(-9.75, 1.98, -2.47),
			"col_size": Vector3(0.08, 0.42, 0.88), "col_off": Vector3(0.0, -0.22, 0.0),
			"s0_box": _aabb_mm(Vector3(-9.742, 1.535, -2.92), Vector3(-9.69, 1.62, -2.01)),
			"s1_box": _aabb_mm(Vector3(-9.77, 1.59, -2.90), Vector3(-9.74, 1.96, -2.03)),
		},
		{
			"name": "SinkGlassBot", "noun": "Cup & Bowl Cupboard", "axis": "z", "angle": 1.15,
			"hinge": Vector3(-9.75, 1.49, -2.47),
			"col_size": Vector3(0.08, 0.42, 0.88), "col_off": Vector3(0.0, -0.22, 0.0),
			"s0_box": _aabb_mm(Vector3(-9.742, 1.045, -2.92), Vector3(-9.69, 1.13, -2.01)),
			"s1_box": _aabb_mm(Vector3(-9.77, 1.10, -2.90), Vector3(-9.74, 1.47, -2.03)),
		},
		# ── Lower North Counter Cupboards (Under Sink + 4 Prep Bays) ──
		{
			"name": "LowerSinkL", "noun": "Under-Sink Cupboard", "axis": "y", "angle": -1.45,
			"hinge": Vector3(-9.32, 0.39, -1.95),
			"col_size": Vector3(0.49, 0.65, 0.08), "col_off": Vector3(0.245, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-9.325, 0.055, -1.964), Vector3(-8.832, 0.715, -1.90)),
			"carve_box": _aabb_mm(Vector3(-9.325, 0.055, -1.976), Vector3(-8.832, 0.715, -1.965)),
			"carve_nz": 0.7,
		},
		{
			"name": "LowerSinkR", "noun": "Cleaning & Dish Cupboard", "axis": "y", "angle": 1.45,
			"hinge": Vector3(-8.34, 0.39, -1.95),
			"col_size": Vector3(0.49, 0.65, 0.08), "col_off": Vector3(-0.245, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-8.828, 0.055, -1.964), Vector3(-8.338, 0.715, -1.90)),
			"carve_box": _aabb_mm(Vector3(-8.828, 0.055, -1.976), Vector3(-8.338, 0.715, -1.965)),
			"carve_nz": 0.7,
		},
		{
			"name": "LowerPrep1", "noun": "Utensils Cupboard", "axis": "y", "angle": -1.45,
			"hinge": Vector3(-8.32, 0.48, -1.95),
			"col_size": Vector3(0.49, 0.83, 0.08), "col_off": Vector3(0.245, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-8.325, 0.055, -1.964), Vector3(-7.832, 0.895, -1.90)),
			"carve_box": _aabb_mm(Vector3(-8.325, 0.055, -1.976), Vector3(-7.832, 0.895, -1.965)),
			"carve_nz": 0.7,
		},
		{
			"name": "LowerPrep2", "noun": "Cookware & Utensils Cupboard", "axis": "y", "angle": 1.45,
			"hinge": Vector3(-7.34, 0.48, -1.95),
			"col_size": Vector3(0.49, 0.83, 0.08), "col_off": Vector3(-0.245, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-7.828, 0.055, -1.964), Vector3(-7.338, 0.895, -1.90)),
			"carve_box": _aabb_mm(Vector3(-7.828, 0.055, -1.976), Vector3(-7.338, 0.895, -1.965)),
			"carve_nz": 0.7,
		},
		{
			"name": "LowerPrep3", "noun": "Pasta & Sauce Cupboard", "axis": "y", "angle": -1.45,
			"hinge": Vector3(-7.32, 0.48, -1.95),
			"col_size": Vector3(0.49, 0.83, 0.08), "col_off": Vector3(0.245, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-7.325, 0.055, -1.964), Vector3(-6.836, 0.895, -1.90)),
			"carve_box": _aabb_mm(Vector3(-7.325, 0.055, -1.976), Vector3(-6.836, 0.895, -1.965)),
			"carve_nz": 0.7,
		},
		{
			"name": "LowerPrep4", "noun": "Rations & Spice Cupboard", "axis": "y", "angle": 1.45,
			"hinge": Vector3(-6.345, 0.48, -1.95),
			"col_size": Vector3(0.49, 0.83, 0.08), "col_off": Vector3(-0.245, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-6.834, 0.055, -1.964), Vector3(-6.342, 0.895, -1.90)),
			"carve_box": _aabb_mm(Vector3(-6.834, 0.055, -1.976), Vector3(-6.342, 0.895, -1.965)),
			"carve_nz": 0.7,
		},
		# ── Dining Island / Peninsula Cupboards (4 doors facing Dining Table) ──
		{
			"name": "Island1", "noun": "Breakfast Cereal Cupboard", "axis": "y", "angle": -1.45,
			"hinge": Vector3(-9.405, 0.40, -0.05),
			"col_size": Vector3(0.49, 0.64, 0.08), "col_off": Vector3(0.245, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-9.408, 0.075, -0.065), Vector3(-8.919, 0.715, 0.01)),
			"carve_box": _aabb_mm(Vector3(-9.408, 0.075, -0.086), Vector3(-8.919, 0.715, -0.070)),
			"carve_nz": 0.7,
		},
		{
			"name": "Island2", "noun": "Coffee & Beans Cupboard", "axis": "y", "angle": 1.45,
			"hinge": Vector3(-8.43, 0.40, -0.05),
			"col_size": Vector3(0.49, 0.64, 0.08), "col_off": Vector3(-0.245, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-8.917, 0.075, -0.065), Vector3(-8.428, 0.715, 0.01)),
			"carve_box": _aabb_mm(Vector3(-8.917, 0.075, -0.086), Vector3(-8.428, 0.715, -0.070)),
			"carve_nz": 0.7,
		},
		{
			"name": "Island3", "noun": "Dining Utensils Cupboard", "axis": "y", "angle": -1.45,
			"hinge": Vector3(-8.41, 0.40, -0.05),
			"col_size": Vector3(0.49, 0.64, 0.08), "col_off": Vector3(0.245, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-8.414, 0.075, -0.065), Vector3(-7.924, 0.715, 0.01)),
			"carve_box": _aabb_mm(Vector3(-8.414, 0.075, -0.086), Vector3(-7.924, 0.715, -0.070)),
			"carve_nz": 0.7,
		},
		{
			"name": "Island4", "noun": "Snack & Plate Cupboard", "axis": "y", "angle": 1.45,
			"hinge": Vector3(-7.435, 0.40, -0.05),
			"col_size": Vector3(0.49, 0.64, 0.08), "col_off": Vector3(-0.245, 0.0, 0.0),
			"s0_box": _aabb_mm(Vector3(-7.922, 0.075, -0.065), Vector3(-7.432, 0.715, 0.01)),
			"carve_box": _aabb_mm(Vector3(-7.922, 0.075, -0.086), Vector3(-7.432, 0.715, -0.070)),
			"carve_nz": 0.7,
		},
	]


func _split_headset_mesh(kh: MeshInstance3D, specs: Array) -> void:
	var orig_mesh := kh.mesh
	var s_count := orig_mesh.get_surface_count()
	var mats := []
	for s in range(s_count):
		mats.append(orig_mesh.surface_get_material(s))

	# Per-door triangle buckets (surface -> Array of indices into orig arrays)
	var door_buckets := []
	for _i in range(specs.size()):
		door_buckets.append([PackedInt32Array(), PackedInt32Array()])

	var remain_mesh := ArrayMesh.new()
	for s in range(s_count):
		var arr := orig_mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var rem_idx := PackedInt32Array()

		for t in range(0, idx.size(), 3):
			var i0 := idx[t]; var i1 := idx[t + 1]; var i2 := idx[t + 2]
			var ctr := (v[i0] + v[i1] + v[i2]) / 3.0
			var nn := ((n[i0] + n[i1] + n[i2]) / 3.0).normalized()

			var claimed := false
			for di in range(specs.size()):
				var sp: Dictionary = specs[di]
				var box_key := "s0_box" if s == 0 else "s1_box"
				if sp.has(box_key) and (sp[box_key] as AABB).has_point(ctr):
					door_buckets[di][s].append(i0)
					door_buckets[di][s].append(i1)
					door_buckets[di][s].append(i2)
					claimed = true
					break
				if s == 0 and sp.has("carve_box") and (sp["carve_box"] as AABB).has_point(ctr):
					var carve_ok := true
					if sp.has("carve_nz") and nn.z < float(sp["carve_nz"]):
						carve_ok = false
					if sp.has("carve_nx") and nn.x < float(sp["carve_nx"]):
						carve_ok = false
					if carve_ok:
						claimed = true
						break
			if not claimed:
				rem_idx.append(i0); rem_idx.append(i1); rem_idx.append(i2)

		var out_arr := []
		out_arr.resize(Mesh.ARRAY_MAX)
		out_arr[Mesh.ARRAY_VERTEX] = v
		out_arr[Mesh.ARRAY_NORMAL] = n
		if not uv.is_empty():
			out_arr[Mesh.ARRAY_TEX_UV] = uv
		out_arr[Mesh.ARRAY_INDEX] = rem_idx
		if not rem_idx.is_empty():
			remain_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arr)
			if s < mats.size() and mats[s]:
				remain_mesh.surface_set_material(remain_mesh.get_surface_count() - 1, mats[s])

	var prev_ov := kh.get_surface_override_material(0)
	kh.mesh = remain_mesh
	if prev_ov and remain_mesh.get_surface_count() > 0:
		kh.set_surface_override_material(0, prev_ov)
	kh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Rebuild StaticBody3D trimesh from carved mesh so open cupboards can be reached into
	for c in kh.get_children():
		if c is StaticBody3D:
			kh.remove_child(c)
			c.queue_free()
	kh.create_trimesh_collision()
	for c in kh.get_children():
		if c is StaticBody3D:
			(c as StaticBody3D).collision_layer = 9
			(c as StaticBody3D).collision_mask = 0

	# Create hinged door nodes (double-sided materials so back of opened doors is solid wood)
	var door_mats := []
	for s in range(s_count):
		var sm := mats[s] as StandardMaterial3D
		if sm:
			var dsm := sm.duplicate() as StandardMaterial3D
			dsm.cull_mode = BaseMaterial3D.CULL_DISABLED
			door_mats.append(dsm)
		else:
			door_mats.append(null)
	var orig_s_arrays := []
	for s in range(s_count):
		orig_s_arrays.append(orig_mesh.surface_get_arrays(s))

	var par_target := kh.get_parent() if kh.get_parent() else self
	for di in range(specs.size()):
		var sp: Dictionary = specs[di]
		var hinge_pos: Vector3 = sp["hinge"]
		var dmesh := ArrayMesh.new()
		for s in range(s_count):
			var tri_i: PackedInt32Array = door_buckets[di][s]
			if tri_i.is_empty():
				continue
			var src: Array = orig_s_arrays[s]
			var sv: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
			var sn: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
			var suv: PackedVector2Array = src[Mesh.ARRAY_TEX_UV] if src[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()

			var dv := PackedVector3Array()
			var dn := PackedVector3Array()
			var duv := PackedVector2Array()
			for vi in tri_i:
				dv.append(sv[vi] - hinge_pos)
				dn.append(sn[vi])
				if not suv.is_empty():
					duv.append(suv[vi])
			var darr := []
			darr.resize(Mesh.ARRAY_MAX)
			darr[Mesh.ARRAY_VERTEX] = dv
			darr[Mesh.ARRAY_NORMAL] = dn
			if not duv.is_empty():
				darr[Mesh.ARRAY_TEX_UV] = duv
			dmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, darr)
			if s < door_mats.size() and door_mats[s]:
				dmesh.surface_set_material(dmesh.get_surface_count() - 1, door_mats[s])

		var pivot := Node3D.new()
		pivot.name = "Cupboard_" + str(sp["name"])
		pivot.position = hinge_pos
		pivot.set_script(HINGED_SCRIPT)
		pivot.call("setup", str(sp["noun"]), float(sp["angle"]), OPEN_SFX, CLOSE_SFX,
			sp["col_size"] as Vector3, sp["col_off"] as Vector3, str(sp.get("axis", "y")))

		var dmi := MeshInstance3D.new()
		dmi.mesh = dmesh
		dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(dmi)
		par_target.add_child(pivot)
		_doors.append(pivot)


func _build_cavity_boxes(parent_node: Node3D) -> void:
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.66, 0.48, 0.32)
	wood_mat.roughness = 0.72
	var back_mat := StandardMaterial3D.new()
	back_mat.albedo_color = Color(0.42, 0.29, 0.19)
	back_mat.roughness = 0.80

	var target := parent_node if parent_node else self
	var cav_root := Node3D.new()
	cav_root.name = "CupboardCavities"
	target.add_child(cav_root)

	# Upper West (Z in [-2.95..-2.01] and [-1.96..-0.99], X in [-10.24..-9.75], Y in [2.09..2.87])
	_add_box_cavity(cav_root, Vector3(-10.22, 2.09, -2.95), Vector3(-9.755, 2.86, -2.02), wood_mat, back_mat, 2.45, "west")
	_add_box_cavity(cav_root, Vector3(-10.22, 2.09, -1.96), Vector3(-9.755, 2.86, -1.00), wood_mat, back_mat, 2.45, "west")

	# Lower North Under-Sink & Prep Bays (Z in [-2.68..-1.965], Y in [0.06..0.88])
	_add_box_cavity(cav_root, Vector3(-9.31, 0.06, -2.65), Vector3(-8.35, 0.70, -1.97), wood_mat, back_mat, 0.0, "north")
	_add_box_cavity(cav_root, Vector3(-8.31, 0.06, -2.65), Vector3(-7.35, 0.87, -1.97), wood_mat, back_mat, 0.45, "north")
	_add_box_cavity(cav_root, Vector3(-7.31, 0.06, -2.65), Vector3(-6.35, 0.87, -1.97), wood_mat, back_mat, 0.45, "north")

	# Island Peninsula Cupboards (Z in [-0.52..-0.075], Y in [0.08..0.71])
	_add_box_cavity(cav_root, Vector3(-9.39, 0.08, -0.52), Vector3(-8.44, 0.70, -0.078), wood_mat, back_mat, 0.39, "north")
	_add_box_cavity(cav_root, Vector3(-8.40, 0.08, -0.52), Vector3(-7.45, 0.70, -0.078), wood_mat, back_mat, 0.39, "north")


func _add_box_cavity(root_node: Node3D, mn: Vector3, mx: Vector3, wmat: Material, bmat: Material, shelf_y: float, open_side: String) -> void:
	var sz := mx - mn
	var ctr := (mn + mx) * 0.5
	var t := 0.016
	# Floor & Ceiling
	_panel(root_node, Vector3(ctr.x, mn.y + t * 0.5, ctr.z), Vector3(sz.x, t, sz.z), wmat, true)
	_panel(root_node, Vector3(ctr.x, mx.y - t * 0.5, ctr.z), Vector3(sz.x, t, sz.z), wmat, false)
	if open_side == "north":
		_panel(root_node, Vector3(ctr.x, ctr.y, mn.z + t * 0.5), Vector3(sz.x, sz.y, t), bmat, false)
		_panel(root_node, Vector3(mn.x + t * 0.5, ctr.y, ctr.z), Vector3(t, sz.y, sz.z), wmat, false)
		_panel(root_node, Vector3(mx.x - t * 0.5, ctr.y, ctr.z), Vector3(t, sz.y, sz.z), wmat, false)
	else: # west (+X open)
		_panel(root_node, Vector3(mn.x + t * 0.5, ctr.y, ctr.z), Vector3(t, sz.y, sz.z), bmat, false)
		_panel(root_node, Vector3(ctr.x, ctr.y, mn.z + t * 0.5), Vector3(sz.x, sz.y, t), wmat, false)
		_panel(root_node, Vector3(ctr.x, ctr.y, mx.z - t * 0.5), Vector3(sz.x, sz.y, t), wmat, false)
	if shelf_y > mn.y + 0.08 and shelf_y < mx.y - 0.08:
		_panel(root_node, Vector3(ctr.x, shelf_y, ctr.z), Vector3(sz.x - 0.02, t, sz.z - 0.04), wmat, true)


func _panel(root_node: Node3D, pos: Vector3, size: Vector3, mat: Material, with_col: bool) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root_node.add_child(mi)
	if with_col:
		var sb := StaticBody3D.new()
		sb.collision_layer = 9
		sb.collision_mask = 0
		sb.position = pos
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		sb.add_child(cs)
		root_node.add_child(sb)


# ── Stocked Kitchen Rations (Coffee Beans, Cereals, Utensils, Pasta, Cans) ──

func _stock_rations(out_small_props: Array) -> void:
	# 1. Upper North Glass Cupboards (Y=1.95 lower & Y=2.31 upper shelf, Z=-2.65)
	_spawn_cereal_box(Vector3(-7.34, 2.02, -2.60), Color(0.95, 0.78, 0.24), "CRUNCH\nOATS", "Morning Crunch Cereal", 0.12, out_small_props)
	_spawn_cereal_box(Vector3(-7.14, 2.02, -2.64), Color(0.28, 0.62, 0.90), "CORN\nFLAKES", "Corn Flakes", -0.08, out_small_props)
	_spawn_coffee_jar(Vector3(-6.80, 2.40, -2.60), "COFFEE\nBEANS", "Coffee Beans Jar", out_small_props)
	_spawn_coffee_jar(Vector3(-6.54, 2.40, -2.64), "ESPRESSO\nROAST", "Espresso Roast Jar", out_small_props)
	_spawn_pasta_jar(Vector3(-6.64, 2.41, -2.76), "SPAGHETTI", "Spaghetti Jar", out_small_props)

	# 2. Upper West Wall Cupboards (X=-9.96, lower Y=2.19, upper Y=2.55)
	_spawn_coffee_jar(Vector3(-9.94, 2.18, -2.72), "ARABICA\nBEANS", "Arabica Coffee Beans", out_small_props)
	_spawn_cereal_box(Vector3(-9.96, 2.21, -2.28), Color(0.92, 0.56, 0.24), "HONEY\nGRANOLA", "Honey Granola", PI * 0.5, out_small_props)
	_spawn_ration_tin(Vector3(-9.94, 2.53, -2.68), Color(0.86, 0.24, 0.22), "TEA\nTIN", "Assam Tea Tin", out_small_props)
	_spawn_ration_tin(Vector3(-9.94, 2.53, -1.72), Color(0.92, 0.88, 0.80), "SUGAR", "Sugar Canister", out_small_props)
	_spawn_mug(Vector3(-9.92, 2.15, -1.72), Color(0.95, 0.66, 0.76), "Pink Mug", out_small_props)
	_spawn_mug(Vector3(-9.92, 2.15, -1.24), Color(0.54, 0.86, 0.78), "Mint Mug", out_small_props)
	_spawn_cereal_box(Vector3(-9.96, 2.56, -1.24), Color(0.55, 0.76, 0.38), "CRISP\nBRAN", "Crisp Bran Cereal", PI * 0.5, out_small_props)

	# 3. Lower North Prep Cupboards (Z=-2.26, bottom Y=0.14, shelf Y=0.54)
	_spawn_utensil_crock(Vector3(-8.08, 0.58, -2.26), "Utensil Crock", out_small_props)
	_spawn_ration_tin(Vector3(-7.60, 0.54, -2.28), Color(0.82, 0.30, 0.22), "TOMATO\nSOUP", "Tomato Soup Can", out_small_props)
	_spawn_ration_tin(Vector3(-7.44, 0.54, -2.26), Color(0.94, 0.66, 0.24), "PEACHES", "Canned Peaches", out_small_props)
	_spawn_cooking_pot(Vector3(-7.82, 0.16, -2.30), "Saucepan", out_small_props)
	_spawn_pasta_jar(Vector3(-7.08, 0.57, -2.25), "PENNE\nPASTA", "Pasta Jar", out_small_props)
	_spawn_olive_oil_bottle(Vector3(-6.60, 0.59, -2.26), "Olive Oil Bottle", out_small_props)
	_spawn_ration_tin(Vector3(-6.62, 0.14, -2.28), Color(0.88, 0.82, 0.68), "JASMINE\nRICE", "Jasmine Rice Tin", out_small_props)
	_spawn_ration_tin(Vector3(-7.08, 0.14, -2.28), Color(0.94, 0.90, 0.84), "FLOUR", "Baking Flour Can", out_small_props)

	# 4. Under-Sink Cleaning Supplies (Z=-2.26, Y=0.15)
	_spawn_olive_oil_bottle(Vector3(-8.96, 0.18, -2.26), "Dish Soap Bottle", out_small_props, Color(0.28, 0.76, 0.66))
	_spawn_ration_tin(Vector3(-8.62, 0.15, -2.28), Color(0.38, 0.68, 0.92), "SPONGES", "Kitchen Sponges", out_small_props)

	# 5. Dining Peninsula / Island Cupboards (Z=-0.26, bottom Y=0.16, shelf Y=0.47)
	_spawn_cereal_box(Vector3(-9.18, 0.50, -0.26), Color(0.95, 0.78, 0.24), "MORNING\nCRISP", "Morning Crisp Cereal", 0.08, out_small_props)
	_spawn_coffee_jar(Vector3(-8.68, 0.49, -0.26), "ROASTED\nBEANS", "Coffee Beans Jar", out_small_props)
	_spawn_utensil_crock(Vector3(-8.16, 0.52, -0.25), "Dining Utensils", out_small_props)
	_spawn_mug(Vector3(-7.68, 0.45, -0.24), Color(0.96, 0.86, 0.54), "Coffee Mug", out_small_props)
	_spawn_plate_stack(Vector3(-7.68, 0.15, -0.26), "Dinner Plates", out_small_props)
	_spawn_plate_stack(Vector3(-9.16, 0.15, -0.26), "Breakfast Bowls", out_small_props)
	_spawn_pasta_jar(Vector3(-8.66, 0.19, -0.26), "OATMEAL", "Rolled Oats Jar", out_small_props)
	_spawn_ration_tin(Vector3(-8.16, 0.15, -0.26), Color(0.90, 0.42, 0.34), "BISCUITS", "Butter Biscuits Tin", out_small_props)


func _register_prop(vis: Node3D, extents: Vector3, pos: Vector3, label: String, out_props: Array, mode := "") -> void:
	var sp := SmallProp.new()
	sp.setup_node(vis, extents, pos, label, "kitchen", mode)
	add_child(sp)
	out_props.append(sp)
	_spawned_props.append(sp)


func _add_label3d(parent: Node3D, text: String, pos: Vector3, rot_y: float, px_sz: float, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 20
	l.pixel_size = px_sz
	l.modulate = col
	l.outline_size = 3
	l.outline_modulate = Color(0.1, 0.06, 0.04)
	l.position = pos
	l.rotation.y = rot_y
	parent.add_child(l)


func _part(parent: Node3D, mesh: Mesh, col: Color, pos: Vector3, rot := Vector3.ZERO, alpha := 1.0) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.55 if alpha >= 1.0 else 0.18
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _spawn_coffee_jar(pos: Vector3, label_txt: String, item_name: String, out_props: Array) -> void:
	var root_n := JarFactory.canister(label_txt, Color(0.62, 0.38, 0.20), Color(1.0, 0.72, 0.50), Color(0.78, 0.40, 0.24))
	_register_prop(root_n, root_n.get_meta("half"), pos + Vector3(0.0, 0.035, 0.0), item_name, out_props, "salt")


func _spawn_cereal_box(pos: Vector3, col: Color, label_txt: String, item_name: String, rot_y: float, out_props: Array) -> void:
	# the game's own cereal carton, tinted per brand; falls back to a plain box if the model is unavailable
	var tint := Color(1, 1, 1).lerp(col, 0.45)
	var real := KitchenDecor.make_kind("carton", tint, item_name, pos, 0.7)
	if real:
		real.position.y = pos.y - 0.085 + real.half_size.y
		real.rotation.y = rot_y
		add_child(real)
		out_props.append(real)
		_spawned_props.append(real)
		return
	var root_n := Node3D.new()
	root_n.rotation.y = rot_y
	var box := BoxMesh.new(); box.size = Vector3(0.11, 0.17, 0.055)
	_part(root_n, box, col, Vector3.ZERO)
	_register_prop(root_n, Vector3(0.058, 0.085, 0.032), pos, item_name, out_props)


func _spawn_utensil_crock(pos: Vector3, item_name: String, out_props: Array) -> void:
	var root_n := Node3D.new()
	var pot := CylinderMesh.new(); pot.top_radius = 0.046; pot.bottom_radius = 0.042; pot.height = 0.12
	_part(root_n, pot, Color(0.94, 0.90, 0.84), Vector3(0.0, -0.02, 0.0))
	# Wooden spoon
	var h1 := CylinderMesh.new(); h1.top_radius = 0.006; h1.bottom_radius = 0.006; h1.height = 0.14
	_part(root_n, h1, Color(0.72, 0.50, 0.28), Vector3(-0.015, 0.05, 0.0), Vector3(0.0, 0.0, 0.20))
	var sp := SphereMesh.new(); sp.radius = 0.016; sp.height = 0.024
	_part(root_n, sp, Color(0.72, 0.50, 0.28), Vector3(-0.032, 0.118, 0.0))
	# Spatula
	var h2 := CylinderMesh.new(); h2.top_radius = 0.006; h2.bottom_radius = 0.006; h2.height = 0.14
	_part(root_n, h2, Color(0.76, 0.78, 0.82), Vector3(0.016, 0.055, 0.01), Vector3(0.12, 0.0, -0.18))
	var pad := BoxMesh.new(); pad.size = Vector3(0.034, 0.042, 0.006)
	_part(root_n, pad, Color(0.28, 0.28, 0.32), Vector3(0.03, 0.12, 0.018), Vector3(0.12, 0.0, -0.18))
	# Red whisk handle
	var h3 := CylinderMesh.new(); h3.top_radius = 0.006; h3.bottom_radius = 0.006; h3.height = 0.12
	_part(root_n, h3, Color(0.86, 0.28, 0.30), Vector3(0.0, 0.045, -0.015), Vector3(-0.22, 0.0, 0.06))
	_register_prop(root_n, Vector3(0.05, 0.10, 0.05), pos, item_name, out_props)


func _spawn_pasta_jar(pos: Vector3, label_txt: String, item_name: String, out_props: Array) -> void:
	var root_n := JarFactory.canister(label_txt, Color(1.0, 0.86, 0.45), Color(0.60, 0.90, 0.80), Color(0.30, 0.66, 0.58))
	_register_prop(root_n, root_n.get_meta("half"), pos + Vector3(0.0, 0.018, 0.0), item_name, out_props)


func _spawn_ration_tin(pos: Vector3, col: Color, label_txt: String, item_name: String, out_props: Array) -> void:
	var root_n := JarFactory.tin(label_txt, col, Color(1.0, 0.98, 0.94) if col.get_luminance() < 0.6 else Color(0.25, 0.14, 0.08))
	_register_prop(root_n, root_n.get_meta("half"), pos + Vector3(0.0, 0.029, 0.0), item_name, out_props)


func _spawn_olive_oil_bottle(pos: Vector3, item_name: String, out_props: Array, col := Color(0.24, 0.46, 0.20, 0.85)) -> void:
	var root_n := Node3D.new()
	var body := CylinderMesh.new(); body.top_radius = 0.032; body.bottom_radius = 0.036; body.height = 0.13
	_part(root_n, body, col, Vector3(0.0, -0.02, 0.0))
	var neck := CylinderMesh.new(); neck.top_radius = 0.014; neck.bottom_radius = 0.022; neck.height = 0.06
	_part(root_n, neck, col, Vector3(0.0, 0.065, 0.0))
	var cap := CylinderMesh.new(); cap.top_radius = 0.016; cap.bottom_radius = 0.016; cap.height = 0.02
	_part(root_n, cap, Color(0.82, 0.64, 0.24), Vector3(0.0, 0.098, 0.0))
	_register_prop(root_n, Vector3(0.038, 0.105, 0.038), pos, item_name, out_props)


func _spawn_cooking_pot(pos: Vector3, item_name: String, out_props: Array) -> void:
	var root_n := Node3D.new()
	var pot := CylinderMesh.new(); pot.top_radius = 0.095; pot.bottom_radius = 0.088; pot.height = 0.095
	_part(root_n, pot, Color(0.76, 0.78, 0.82), Vector3.ZERO)
	var lid := CylinderMesh.new(); lid.top_radius = 0.092; lid.bottom_radius = 0.098; lid.height = 0.016
	_part(root_n, lid, Color(0.84, 0.86, 0.90), Vector3(0.0, 0.052, 0.0))
	var knob := SphereMesh.new(); knob.radius = 0.014; knob.height = 0.022
	_part(root_n, knob, Color(0.22, 0.22, 0.24), Vector3(0.0, 0.066, 0.0))
	_register_prop(root_n, Vector3(0.10, 0.065, 0.10), pos, item_name, out_props)


func _spawn_mug(pos: Vector3, col: Color, item_name: String, out_props: Array) -> void:
	# same hollow cup as the coffee maker's, so every cup in the house is one size and can hold liquid
	var cup := CoffeeMakerProp.make_cup(item_name, col, pos)
	cup.position.y += cup.half_size.y - 0.041   # spawn spots were picked for a smaller cup: keep its base on the shelf
	add_child(cup)
	out_props.append(cup)
	_spawned_props.append(cup)


func _spawn_plate_stack(pos: Vector3, item_name: String, out_props: Array) -> void:
	var root_n := Node3D.new()
	for i in range(4):
		var p := CylinderMesh.new(); p.top_radius = 0.095; p.bottom_radius = 0.072; p.height = 0.014
		var c := Color(0.96, 0.95, 0.92) if i % 2 == 0 else Color(0.92, 0.88, 0.86)
		_part(root_n, p, c, Vector3(0.0, -0.02 + float(i) * 0.016, 0.0))
	_register_prop(root_n, Vector3(0.098, 0.042, 0.098), pos, item_name, out_props)
