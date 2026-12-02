class_name CupFactory
extends RefCounted

## One shared mug for the whole house: hollow ceramic body with a handle and a visible liquid surface,
## so a coffee machine, the cupboards and the sink all deal with the same size of cup.

const R_OUT := 0.040
const R_IN := 0.034
const HEIGHT := 0.090
const HALF := Vector3(0.050, 0.045, 0.046)   # collision half-extents (handle side included)
const LIQUID_Y0 := -0.036                     # liquid disc height when empty / full, relative to the cup centre
const LIQUID_Y1 := 0.030

static var _body_mesh: ArrayMesh


static func make(col: Color) -> Node3D:
	var root := Node3D.new()

	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.5
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # the inside wall is seen from above
	var body := MeshInstance3D.new()
	body.name = "CupBody"
	body.mesh = _get_body_mesh()
	body.material_override = mat
	root.add_child(body)

	var handle := TorusMesh.new()
	handle.inner_radius = 0.012
	handle.outer_radius = 0.023
	handle.rings = 12
	handle.ring_segments = 8
	var hmi := MeshInstance3D.new()
	hmi.name = "CupHandle"
	hmi.mesh = handle
	hmi.material_override = mat
	hmi.position = Vector3(R_OUT + 0.008, 0.004, 0.0)
	hmi.rotation_degrees.x = 90.0
	hmi.scale = Vector3(1.0, 0.55, 1.0)
	root.add_child(hmi)

	var liquid := CylinderMesh.new()
	liquid.top_radius = R_IN - 0.001
	liquid.bottom_radius = R_IN - 0.001
	liquid.height = 0.004
	liquid.radial_segments = 20
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color(0.16, 0.08, 0.04)
	lmat.roughness = 0.1
	lmat.metallic_specular = 0.9
	var lmi := MeshInstance3D.new()
	lmi.name = "Liquid"
	lmi.mesh = liquid
	lmi.material_override = lmat
	lmi.position = Vector3(0.0, LIQUID_Y0, 0.0)
	lmi.visible = false
	lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lmi.set_meta("y0", LIQUID_Y0)
	lmi.set_meta("y1", LIQUID_Y1)
	root.add_child(lmi)
	return root


# Lathe (revolved profile): outer wall, rim, inner wall, floor.
static func _get_body_mesh() -> ArrayMesh:
	if _body_mesh:
		return _body_mesh
	var y0 := -HEIGHT * 0.5
	var prof: Array[Vector2] = [
		Vector2(0.0, y0), Vector2(R_OUT - 0.008, y0), Vector2(R_OUT - 0.002, y0 + 0.008),
		Vector2(R_OUT + 0.002, y0 + 0.040), Vector2(R_OUT + 0.003, HEIGHT * 0.5),
		Vector2(R_IN + 0.001, HEIGHT * 0.5), Vector2(R_IN, y0 + 0.012), Vector2(0.0, y0 + 0.012),
	]
	var seg := 28
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for i in range(prof.size()):
		var a := prof[maxi(i - 1, 0)]
		var b := prof[mini(i + 1, prof.size() - 1)]
		var t := (b - a).normalized()
		var n2 := Vector2(t.y, -t.x)   # outward in (radius, y) for this winding
		for j in range(seg + 1):
			var ang := TAU * float(j) / float(seg)
			var c := cos(ang)
			var s := sin(ang)
			verts.append(Vector3(prof[i].x * c, prof[i].y, prof[i].x * s))
			norms.append(Vector3(n2.x * c, n2.y, n2.x * s).normalized())
	for i in range(prof.size() - 1):
		for j in range(seg):
			var a0 := i * (seg + 1) + j
			var a1 := a0 + 1
			var b0 := a0 + seg + 1
			var b1 := b0 + 1
			idx.append_array([a0, b0, a1, a1, b0, b1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	_body_mesh = ArrayMesh.new()
	_body_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _body_mesh
