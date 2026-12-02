@tool
extends Node3D

## Configures real-time shadow casting on the apartment walls, window mullions,
## curtains, and furniture while keeping transparent glass panes and exterior
## backdrop cards non-blocking so sunlight enters naturally through windows.

var _room_groups := {} # Kept for room-visibility API compatibility


func setup(house: Node3D) -> void:
	for r in ["main", "kitchen", "bedroom", "bathroom"]:
		var g := Node3D.new()
		g.name = "Rays_" + r
		add_child(g)
		_room_groups[r] = g

	if house:
		_configure_real_shadows(house)


func _configure_real_shadows(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var nm := mi.name
		if "QuadStreet" in nm or "Plant" in nm and false:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif "QuadStreet" in nm or "Glass" in nm or "Rain" in nm:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif (nm.begins_with("Windows") or "Curtains" in nm) and mi.mesh and mi.mesh.get_surface_count() > 1:
			# Separate translucent glass / sheer lace surface (surface >= 1) so panes let sunlight pass
			_split_translucent_surfaces(mi)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		elif nm.begins_with("Wall") or nm.begins_with("Floor") or nm.begins_with("Room") or nm.begins_with("Door") or nm.begins_with("Windows") or "Curtains" in nm:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		else:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for c in node.get_children():
		_configure_real_shadows(c)


func _split_translucent_surfaces(mi: MeshInstance3D) -> void:
	var orig := mi.mesh
	if not orig or orig.get_surface_count() <= 1:
		return
	var opaque_mesh := ArrayMesh.new()
	var trans_mesh := ArrayMesh.new()
	for s in range(orig.get_surface_count()):
		var arr := orig.surface_get_arrays(s)
		var mat := orig.surface_get_material(s)
		var ov := mi.get_surface_override_material(s)
		var target := opaque_mesh if s == 0 else trans_mesh
		target.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var idx := target.get_surface_count() - 1
		if ov:
			target.surface_set_material(idx, ov)
		elif mat:
			target.surface_set_material(idx, mat)

	mi.mesh = opaque_mesh
	mi.set_surface_override_material(0, null) # opaque_mesh has one surface

	if trans_mesh.get_surface_count() > 0:
		var pane := MeshInstance3D.new()
		pane.name = mi.name + "_Glass"
		pane.mesh = trans_mesh
		pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_child(pane)


func set_visible_rooms(visible_set: Dictionary) -> void:
	for r in _room_groups:
		(_room_groups[r] as Node3D).visible = visible_set.get(r, false)


func set_weather_scale(_proj_scale: float, _beam_scale: float, _mote_bright: float, _tint: Color) -> void:
	pass
