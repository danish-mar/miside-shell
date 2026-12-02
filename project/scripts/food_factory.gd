class_name FoodFactory
extends RefCounted

## Edible props. Everything but the milk carton uses the game's own models (assets/food/*.glb).
## kind -> {label, glb, flat (mesh is Z-up and must be stood on its side), mode, bake (name of the baked version, "" = not bakeable)}

const KINDS := {
	"carrot": {"label": "Carrot", "glb": "carrot", "flat": false, "mode": "eat", "bake": "Roasted Carrot"},
	"cookie": {"label": "Cookie", "glb": "cookie", "flat": true, "mode": "eat", "bake": "Warm Cookie"},
	"meat": {"label": "Raw Meat", "glb": "meat", "flat": true, "mode": "", "bake": "Cooked Meat"},
	"juice": {"label": "Juice Box", "glb": "juice", "flat": true, "mode": "drinkbox", "bake": ""},
	"packet": {"label": "Veggie Pack", "glb": "packet", "flat": true, "mode": "", "bake": "Veggie Bake"},
	"plate": {"label": "Plate", "glb": "plate", "flat": true, "mode": "", "bake": ""},
	"milk": {"label": "Milk Carton", "glb": "", "flat": false, "mode": "drinkbox", "bake": ""},
}


static func make(kind: String, pos: Vector3 = Vector3.ZERO, yaw := 0.0) -> SmallProp:
	var k: Dictionary = KINDS[kind]
	var vis := Node3D.new()
	var inner := _milk() if kind == "milk" else _from_glb(str(k["glb"]), bool(k["flat"]))
	vis.add_child(inner)
	var half := _half_extents(vis)
	var prop := SmallProp.new()
	prop.setup_node(vis, half, pos, str(k["label"]), "kitchen", str(k["mode"]))
	prop.rotation.y = yaw
	prop.set_meta("food_kind", kind)
	prop.set_meta("bake", str(k["bake"]))
	prop.set_meta("base_label", str(k["label"]))
	if str(k["mode"]) == "drinkbox":
		prop.liquid_level = 1.0
	return prop


static func _from_glb(name: String, flat: bool) -> Node3D:
	var n := (load("res://assets/food/%s.glb" % name) as PackedScene).instantiate() as Node3D
	var holder := Node3D.new()
	holder.add_child(n)
	if flat:
		holder.rotation_degrees.x = -90.0   # the Unity meshes are Z-up
	return holder


static func _half_extents(root: Node3D) -> Vector3:
	var mn := Vector3(1e9, 1e9, 1e9)
	var mx := Vector3(-1e9, -1e9, -1e9)
	for m in root.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var xf := _rel_xf(mi, root)
		var a := mi.get_aabb()
		for i in range(8):
			var p := xf * a.get_endpoint(i)
			mn = mn.min(p)
			mx = mx.max(p)
	return ((mx - mn) * 0.5).max(Vector3(0.02, 0.01, 0.02))


static func _rel_xf(n: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


# A gable-top milk carton in the game's soft cream-and-blue palette.
static func _milk() -> Node3D:
	var root := Node3D.new()
	var white := _mat(Color(0.98, 0.97, 0.93))
	var blue := _mat(Color(0.42, 0.66, 0.92))
	var pink := _mat(Color(1.0, 0.62, 0.72))
	var body := _box(Vector3(0.07, 0.15, 0.07), Vector3(0, -0.015, 0), white)
	root.add_child(body)
	root.add_child(_box(Vector3(0.0712, 0.05, 0.0712), Vector3(0, -0.04, 0), blue))
	# gable roof: two slanted slabs + the fin
	for sgn in [-1.0, 1.0]:
		var roof := _box(Vector3(0.0405, 0.0125, 0.07), Vector3(sgn * 0.0155, 0.0725, 0), white)
		roof.rotation.z = -sgn * deg_to_rad(38.0)
		root.add_child(roof)
	root.add_child(_box(Vector3(0.012, 0.012, 0.07), Vector3(0, 0.092, 0), blue))
	var lab := Label3D.new()
	lab.text = "MILK"
	lab.font_size = 40
	lab.pixel_size = 0.0007
	lab.modulate = Color(1, 1, 1)
	lab.position = Vector3(0, -0.04, 0.0357)
	root.add_child(lab)
	var lab2 := lab.duplicate() as Label3D
	lab2.rotation_degrees.y = 180.0
	lab2.position.z = -0.0357
	root.add_child(lab2)
	var heart := _box(Vector3(0.016, 0.016, 0.001), Vector3(0, 0.02, 0.0357), pink)
	heart.rotation.z = deg_to_rad(45.0)
	root.add_child(heart)
	return root


static func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.75
	return m


static func _box(sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	return mi


# Tint every material of a prop (used for the baked versions).
static func tint(prop: Node, c: Color) -> void:
	for m in prop.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		for s in range(mi.mesh.get_surface_count()):
			var src := (mi.get_surface_override_material(s) if mi.get_surface_override_material(s) else mi.mesh.surface_get_material(s)) as StandardMaterial3D
			if src:
				var d := src.duplicate() as StandardMaterial3D
				d.albedo_color = d.albedo_color * c
				mi.set_surface_override_material(s, d)
