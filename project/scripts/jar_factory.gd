class_name JarFactory
extends RefCounted

## Pantry containers sized for this house (the game's mugs are ~20 cm tall): a glass canister with shoulders,
## visible contents, a lid and a paper label, and a labelled metal tin. Lathe-turned, so they read as real objects.

const SEG := 28


static func lathe(profile: Array[Vector2], segments: int = SEG) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for i in range(profile.size()):
		var a := profile[maxi(i - 1, 0)]
		var b := profile[mini(i + 1, profile.size() - 1)]
		var t := (b - a).normalized()
		var n2 := Vector2(t.y, -t.x)
		for j in range(segments + 1):
			var ang := TAU * float(j) / float(segments)
			verts.append(Vector3(profile[i].x * cos(ang), profile[i].y, profile[i].x * sin(ang)))
			norms.append(Vector3(n2.x * cos(ang), n2.y, n2.x * sin(ang)).normalized())
	for i in range(profile.size() - 1):
		for j in range(segments):
			var a0 := i * (segments + 1) + j
			var b0 := a0 + segments + 1
			idx.append_array([a0, b0, a0 + 1, a0 + 1, b0, b0 + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


static func _mi(parent: Node3D, mesh: Mesh, col: Color, alpha := 1.0, rough := 0.55, metal := 0.0, cull_off := false) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(col.r, col.g, col.b, alpha)
	mat.roughness = rough
	mat.metallic = metal
	if alpha >= 1.0:
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 0.18
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if cull_off:
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _label(parent: Node3D, text: String, y: float, r: float, size: float, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 48
	l.pixel_size = size
	l.modulate = col
	l.outline_size = 0
	l.position = Vector3(0.0, y, r + 0.0015)
	parent.add_child(l)


# Glass canister: contents colour, lid colour, label text. Returns root + half extents via meta "half".
static func canister(text: String, contents: Color, lid_col: Color, label_col: Color) -> Node3D:
	var root := Node3D.new()
	var glass := lathe([
		Vector2(0.0, -0.100), Vector2(0.058, -0.100), Vector2(0.068, -0.090), Vector2(0.071, -0.060),
		Vector2(0.071, 0.030), Vector2(0.064, 0.060), Vector2(0.046, 0.078), Vector2(0.044, 0.092),
		Vector2(0.040, 0.092), Vector2(0.040, 0.076), Vector2(0.060, 0.058), Vector2(0.067, 0.030),
		Vector2(0.067, -0.058), Vector2(0.056, -0.094), Vector2(0.0, -0.094),
	])
	_mi(root, glass, Color(1.0, 0.98, 0.94), 0.30, 0.1, 0.0, true)
	# contents fill ~80%: heaped to a shoulder, opaque so the colour reads through the glass
	var fill := lathe([
		Vector2(0.0, -0.090), Vector2(0.052, -0.090), Vector2(0.064, -0.070), Vector2(0.065, 0.020),
		Vector2(0.060, 0.050), Vector2(0.030, 0.056), Vector2(0.0, 0.052),
	])
	_mi(root, fill, contents, 1.0, 0.8, 0.0, true)
	_mi(root, _cyl(0.0545, 0.026), lid_col, 1.0, 0.4, 0.3).position = Vector3(0.0, 0.106, 0.0)
	_mi(root, _cyl(0.0575, 0.008), lid_col.darkened(0.25), 1.0, 0.4, 0.3).position = Vector3(0.0, 0.094, 0.0)
	_mi(root, _cyl(0.0735, 0.074), Color(0.97, 0.93, 0.82), 1.0, 0.8).position = Vector3(0.0, -0.016, 0.0)   # paper label band
	_mi(root, _cyl(0.0742, 0.006), label_col, 1.0, 0.8).position = Vector3(0.0, 0.018, 0.0)
	_mi(root, _cyl(0.0742, 0.006), label_col, 1.0, 0.8).position = Vector3(0.0, -0.050, 0.0)
	_label(root, text, -0.016, 0.0735, 0.00045, label_col.darkened(0.45))
	root.position.y = -0.01   # centre the model on its bounding box
	root.set_meta("half", Vector3(0.074, 0.110, 0.074))
	return root


# Metal tin with bead rings, a silver lid and a printed label.
static func tin(text: String, body: Color, label_col: Color) -> Node3D:
	var root := Node3D.new()
	var shell := lathe([
		Vector2(0.0, -0.075), Vector2(0.056, -0.075), Vector2(0.061, -0.070), Vector2(0.059, -0.062),
		Vector2(0.059, 0.052), Vector2(0.062, 0.058), Vector2(0.060, 0.066), Vector2(0.0, 0.066),
	])
	_mi(root, shell, body, 1.0, 0.35, 0.35, true)
	_mi(root, _cyl(0.0625, 0.020), Color(0.84, 0.86, 0.88), 1.0, 0.25, 0.8).position = Vector3(0.0, 0.074, 0.0)
	_mi(root, _cyl(0.0345, 0.010), Color(0.74, 0.76, 0.78), 1.0, 0.25, 0.8).position = Vector3(0.0, 0.089, 0.0)   # lid knob
	_mi(root, _cyl(0.0602, 0.060), body.lightened(0.35), 1.0, 0.7).position = Vector3(0.0, -0.005, 0.0)           # label panel
	_label(root, text, -0.005, 0.0602, 0.00045, label_col)
	root.position.y = -0.0095
	root.set_meta("half", Vector3(0.063, 0.085, 0.063))
	return root


static func _cyl(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 28
	return c
