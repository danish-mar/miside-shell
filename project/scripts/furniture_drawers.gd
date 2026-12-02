class_name FurnitureDrawers
extends Node3D

## Splits real drawer front faces & knobs from Bedroom, Living Room, and Bathroom
## cabinets into sliding DrawerProp trays that hold and store portable items inside.

const DRAWER_SCRIPT := preload("res://scripts/drawer_prop.gd")

var _drawers: Array[DrawerProp] = []


func setup(house: Node3D) -> Array[DrawerProp]:
	name = "FurnitureDrawers"
	if not house:
		return _drawers

	var specs := _get_specs()
	for sp in specs:
		var mname := str(sp["mesh"])
		var mi := house.find_child(mname, true, false) as MeshInstance3D
		if not mi or not mi.mesh or mi.mesh.get_surface_count() == 0:
			continue
		_build_mesh_drawers(mi, sp)
	return _drawers


func get_drawers() -> Array[DrawerProp]:
	return _drawers


static func _aabb_mm(mn: Vector3, mx: Vector3) -> AABB:
	return AABB(mn, mx - mn)


static func _get_specs() -> Array:
	return [
		{
			"mesh": "TumbBedroom", "room": "bedroom", "dir": Vector3.RIGHT,
			"wood": Color(0.56, 0.42, 0.30),
			"items": [
				{
					"name": "BedroomDresser_Top", "label": "Top Dresser Drawer",
					"box": _aabb_mm(Vector3(4.820, 0.785, -1.148), Vector3(4.910, 0.978, -0.612)),
					"slide": 0.28, "tray_w": 0.44, "tray_d": 0.30, "tray_h": 0.09,
					"ctr": Vector3(4.862, 0.880, -0.880), "floor_y": -0.07, "front_w": 0.50, "front_h": 0.16,
				},
				{
					"name": "BedroomDresser_MidHi", "label": "Upper-Mid Dresser Drawer",
					"box": _aabb_mm(Vector3(4.820, 0.580, -1.148), Vector3(4.910, 0.775, -0.612)),
					"slide": 0.28, "tray_w": 0.44, "tray_d": 0.30, "tray_h": 0.09,
					"ctr": Vector3(4.862, 0.676, -0.880), "floor_y": -0.07, "front_w": 0.50, "front_h": 0.16,
				},
				{
					"name": "BedroomDresser_MidLo", "label": "Lower-Mid Dresser Drawer",
					"box": _aabb_mm(Vector3(4.820, 0.375, -1.148), Vector3(4.910, 0.570, -0.612)),
					"slide": 0.28, "tray_w": 0.44, "tray_d": 0.30, "tray_h": 0.09,
					"ctr": Vector3(4.862, 0.472, -0.880), "floor_y": -0.07, "front_w": 0.50, "front_h": 0.16,
				},
				{
					"name": "BedroomDresser_Bot", "label": "Bottom Dresser Drawer",
					"box": _aabb_mm(Vector3(4.820, 0.145, -1.148), Vector3(4.910, 0.365, -0.612)),
					"slide": 0.28, "tray_w": 0.44, "tray_d": 0.30, "tray_h": 0.10,
					"ctr": Vector3(4.862, 0.260, -0.880), "floor_y": -0.08, "front_w": 0.50, "front_h": 0.18,
				},
			],
		},
		{
			"mesh": "Bedroom Bedtumb", "room": "bedroom", "dir": Vector3.BACK,
			"wood": Color(0.55, 0.41, 0.30),
			"items": [
				{
					"name": "Nightstand_Drawer", "label": "Nightstand Drawer",
					"box": _aabb_mm(Vector3(8.510, 0.498, -3.345), Vector3(8.995, 0.652, -3.268)),
					"slide": 0.24, "tray_w": 0.38, "tray_d": 0.26, "tray_h": 0.08,
					"ctr": Vector3(8.752, 0.575, -3.312), "floor_y": -0.055, "front_w": 0.44, "front_h": 0.13,
				},
			],
		},
		{
			"mesh": "BedroomCornerTumb", "room": "bedroom", "dir": Vector3.LEFT,
			"wood": Color(0.56, 0.42, 0.30),
			"items": [
				{
					"name": "CornerChest_Drawer", "label": "Corner Chest Drawer",
					"box": _aabb_mm(Vector3(10.400, 0.600, 1.420), Vector3(10.470, 0.785, 2.500)),
					"slide": 0.24, "tray_w": 0.90, "tray_d": 0.28, "tray_h": 0.08,
					"ctr": Vector3(10.435, 0.690, 1.960), "floor_y": -0.06, "front_w": 0.98, "front_h": 0.15,
				},
			],
		},
		{
			"mesh": "Bedroom MUTable", "room": "bedroom", "dir": Vector3.LEFT,
			"wood": Color(0.62, 0.50, 0.42),
			"items": [
				{
					"name": "VanityDesk_Drawer", "label": "Vanity Drawer",
					"box": _aabb_mm(Vector3(10.165, 0.825, -1.480), Vector3(10.240, 0.975, -0.470)),
					"slide": 0.25, "tray_w": 0.82, "tray_d": 0.28, "tray_h": 0.08,
					"ctr": Vector3(10.205, 0.900, -0.975), "floor_y": -0.06, "front_w": 0.88, "front_h": 0.13,
				},
			],
		},
		{
			"mesh": "TVTumb", "room": "main", "dir": Vector3.BACK,
			"wood": Color(0.46, 0.31, 0.22),
			"items": [
				{
					"name": "TvStand_DrawerL", "label": "TV Stand Left Drawer",
					"box": _aabb_mm(Vector3(-1.700, 0.130, -3.210), Vector3(-0.840, 0.405, -3.145)),
					"slide": 0.30, "tray_w": 0.66, "tray_d": 0.34, "tray_h": 0.11,
					"ctr": Vector3(-1.270, 0.265, -3.175), "floor_y": -0.095, "front_w": 0.76, "front_h": 0.24,
				},
				{
					"name": "TvStand_DrawerR", "label": "TV Stand Right Drawer",
					"box": _aabb_mm(Vector3(-0.160, 0.130, -3.210), Vector3(0.700, 0.405, -3.145)),
					"slide": 0.30, "tray_w": 0.66, "tray_d": 0.34, "tray_h": 0.11,
					"ctr": Vector3(0.270, 0.265, -3.175), "floor_y": -0.095, "front_w": 0.76, "front_h": 0.24,
				},
			],
		},
		{
			"mesh": "LivingRoomTumb", "room": "main", "dir": Vector3.RIGHT,
			"wood": Color(0.48, 0.33, 0.23),
			"items": [
				{
					"name": "Sideboard_DrawerN", "label": "Sideboard Left Drawer",
					"box": _aabb_mm(Vector3(-4.425, 0.305, 1.335), Vector3(-4.355, 0.675, 2.025)),
					"slide": 0.28, "tray_w": 0.56, "tray_d": 0.30, "tray_h": 0.12,
					"ctr": Vector3(-4.395, 0.490, 1.680), "floor_y": -0.10, "front_w": 0.62, "front_h": 0.30,
				},
				{
					"name": "Sideboard_DrawerS", "label": "Sideboard Right Drawer",
					"box": _aabb_mm(Vector3(-4.425, 0.305, 2.035), Vector3(-4.355, 0.675, 2.725)),
					"slide": 0.28, "tray_w": 0.56, "tray_d": 0.30, "tray_h": 0.12,
					"ctr": Vector3(-4.395, 0.490, 2.380), "floor_y": -0.10, "front_w": 0.62, "front_h": 0.30,
				},
			],
		},
		{
			"mesh": "Bathroom Sink", "room": "bathroom", "dir": Vector3.BACK,
			"wood": Color(0.84, 0.85, 0.88),
			"items": [
				{
					"name": "BathVanity_TopDrawer", "label": "Vanity Top Drawer",
					"box": _aabb_mm(Vector3(12.305, 0.760, -0.960), Vector3(13.195, 0.995, -0.895)),
					"slide": 0.24, "tray_w": 0.72, "tray_d": 0.26, "tray_h": 0.09,
					"ctr": Vector3(12.750, 0.875, -0.932), "floor_y": -0.075, "front_w": 0.82, "front_h": 0.20,
				},
				{
					"name": "BathVanity_BotDrawer", "label": "Vanity Bottom Drawer",
					"box": _aabb_mm(Vector3(12.305, 0.520, -0.960), Vector3(13.195, 0.755, -0.895)),
					"slide": 0.24, "tray_w": 0.72, "tray_d": 0.26, "tray_h": 0.09,
					"ctr": Vector3(12.750, 0.635, -0.932), "floor_y": -0.075, "front_w": 0.82, "front_h": 0.20,
				},
			],
		},
	]


func _build_mesh_drawers(mi: MeshInstance3D, sp: Dictionary) -> void:
	var orig_mesh := mi.mesh
	var s_count := orig_mesh.get_surface_count()
	var mats := []
	for s in range(s_count):
		mats.append(orig_mesh.surface_get_material(s))

	var items: Array = sp["items"]
	var dir: Vector3 = (sp["dir"] as Vector3).normalized()
	var room: String = str(sp["room"])
	var wood_col: Color = sp["wood"] as Color
	var par := mi.get_parent() as Node3D
	if not par:
		par = self

	var buckets := []
	for _i in range(items.size()):
		var sb := []
		for _s in range(s_count):
			sb.append(PackedInt32Array())
		buckets.append(sb)

	var remain_mesh := ArrayMesh.new()
	var orig_arrays := []
	for s in range(s_count):
		var arr := orig_mesh.surface_get_arrays(s)
		orig_arrays.append(arr)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var rem_idx := PackedInt32Array()

		for t in range(0, idx.size(), 3):
			var i0 := idx[t]
			var i1 := idx[t + 1]
			var i2 := idx[t + 2]
			var c := (v[i0] + v[i1] + v[i2]) / 3.0
			var hit := -1
			for d_i in range(items.size()):
				var box: AABB = items[d_i]["box"]
				if box.has_point(c):
					hit = d_i
					break
			if hit >= 0:
				buckets[hit][s].append(i0)
				buckets[hit][s].append(i1)
				buckets[hit][s].append(i2)
			else:
				rem_idx.append(i0)
				rem_idx.append(i1)
				rem_idx.append(i2)

		if rem_idx.size() >= 3:
			var out_arr := arr.duplicate()
			out_arr[Mesh.ARRAY_INDEX] = rem_idx
			remain_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arr)
			if mats[s]:
				remain_mesh.surface_set_material(remain_mesh.get_surface_count() - 1, mats[s])

	if remain_mesh.get_surface_count() > 0:
		var prev_ov := mi.get_surface_override_material(0)
		mi.mesh = remain_mesh
		if prev_ov:
			mi.set_surface_override_material(0, prev_ov)

	# Rebuild trimesh collider if shaped furniture already attached one
	for ch in mi.get_children():
		if ch is StaticBody3D:
			ch.queue_free()
	if mi.mesh and mi.mesh.get_surface_count() > 0:
		var before := {}
		for ch in mi.get_children():
			before[ch] = true
		mi.create_trimesh_collision()
		for ch in mi.get_children():
			if not before.has(ch) and ch is StaticBody3D:
				(ch as StaticBody3D).collision_layer = 8
				(ch as StaticBody3D).collision_mask = 0

	# Recessed shadow plate behind drawer openings + DrawerProp instances
	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.albedo_color = wood_col.darkened(0.68)
	shadow_mat.roughness = 0.92

	for d_i in range(items.size()):
		var cfg: Dictionary = items[d_i]
		var ctr: Vector3 = cfg["ctr"] as Vector3
		var box: AABB = cfg["box"] as AABB

		var back_mi := MeshInstance3D.new()
		var bmesh := BoxMesh.new()
		var fw := float(cfg["tray_w"]) + 0.01
		var fh := float(cfg["tray_h"]) + 0.02
		bmesh.size = Vector3(0.015, fh, fw) if absf(dir.x) > 0.5 else Vector3(fw, fh, 0.015)
		back_mi.mesh = bmesh
		back_mi.material_override = shadow_mat
		back_mi.position = ctr - dir * 0.045
		back_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		par.add_child(back_mi)

		var d_mesh := _extract_submesh(orig_arrays, buckets[d_i], mats, ctr)
		var dp := DrawerProp.new()
		dp.setup({
			"name": cfg["name"],
			"label": cfg["label"],
			"room": room,
			"slide_dir": dir,
			"slide_dist": cfg["slide"],
			"base_pos": ctr,
			"tray_w": cfg["tray_w"],
			"tray_d": cfg["tray_d"],
			"tray_h": cfg["tray_h"],
			"floor_local_y": cfg["floor_y"],
			"front_w": cfg["front_w"],
			"front_h": cfg["front_h"],
			"wood_color": wood_col,
		})
		if d_mesh.get_surface_count() > 0:
			var f_mi := MeshInstance3D.new()
			f_mi.name = "DrawerFront"
			f_mi.mesh = d_mesh
			f_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			dp.add_child(f_mi)
		else:
			var fallback := MeshInstance3D.new()
			var fbox := BoxMesh.new()
			fbox.size = Vector3(maxf(box.size.x, 0.02), maxf(box.size.y, 0.04), maxf(box.size.z, 0.04))
			fallback.mesh = fbox
			fallback.material_override = shadow_mat
			dp.add_child(fallback)
		par.add_child(dp)
		_drawers.append(dp)


func _extract_submesh(orig_arrays: Array, surf_buckets: Array, mats: Array, pivot: Vector3) -> ArrayMesh:
	var am := ArrayMesh.new()
	for s in range(orig_arrays.size()):
		var sel: PackedInt32Array = surf_buckets[s]
		if sel.size() < 3:
			continue
		var arr: Array = orig_arrays[s]
		var sv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var sn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var suv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()

		var nv := PackedVector3Array()
		var nn := PackedVector3Array()
		var nuv := PackedVector2Array()
		var nidx := PackedInt32Array()
		var remap := {}
		for vi in sel:
			if not remap.has(vi):
				var ni := nv.size()
				remap[vi] = ni
				nv.append(sv[vi] - pivot)
				if vi < sn.size(): nn.append(sn[vi])
				if vi < suv.size(): nuv.append(suv[vi])
			nidx.append(int(remap[vi]))

		var out_arr := []
		out_arr.resize(Mesh.ARRAY_MAX)
		out_arr[Mesh.ARRAY_VERTEX] = nv
		if nn.size() == nv.size(): out_arr[Mesh.ARRAY_NORMAL] = nn
		if nuv.size() == nv.size(): out_arr[Mesh.ARRAY_TEX_UV] = nuv
		out_arr[Mesh.ARRAY_INDEX] = nidx
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arr)
		if s < mats.size() and mats[s]:
			var ds := (mats[s] as StandardMaterial3D).duplicate() as StandardMaterial3D
			ds.cull_mode = BaseMaterial3D.CULL_DISABLED
			am.surface_set_material(am.get_surface_count() - 1, ds)
	return am
