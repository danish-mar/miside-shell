class_name KitchenDecor
extends RefCounted

## The game's own small kitchen items (mugs, cups, goblets, bowls, jars...) live welded together inside one
## 'Kitchen Decorate' mesh. This splits it into its separate physical pieces so they can become real, carryable props
## that keep the original model and texture, and removes them from the static mesh so nothing is doubled.

# Every connected piece, in a stable order: {surf, tris: PackedInt32Array (triangle numbers), mn, mx (local AABB), count}
static func components(mi: MeshInstance3D) -> Array:
	var out: Array = []
	for s in range(mi.mesh.get_surface_count()):
		var arr := mi.mesh.surface_get_arrays(s)
		var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		if I.is_empty():
			continue
		var weld := {}
		var rep := PackedInt32Array()
		rep.resize(V.size())
		for i in range(V.size()):
			var k := Vector3i((V[i] * 1000.0).round())
			if not weld.has(k):
				weld[k] = i
			rep[i] = weld[k]
		var par := PackedInt32Array()
		par.resize(V.size())
		for i in range(V.size()):
			par[i] = i
		for t in range(0, I.size(), 3):
			var a := _find(par, rep[I[t]])
			par[_find(par, rep[I[t + 1]])] = a
			par[_find(par, rep[I[t + 2]])] = a
		var groups := {}
		for t in range(0, I.size(), 3):
			var r := _find(par, rep[I[t]])
			if not groups.has(r):
				groups[r] = {"surf": s, "tris": [], "mn": Vector3(1e9, 1e9, 1e9), "mx": Vector3(-1e9, -1e9, -1e9)}
			var g: Dictionary = groups[r]
			(g["tris"] as Array).append(t / 3)
			for k in range(3):
				var v := V[I[t + k]]
				g["mn"] = (g["mn"] as Vector3).min(v)
				g["mx"] = (g["mx"] as Vector3).max(v)
		for r in groups:
			var g: Dictionary = groups[r]
			g["tris"] = PackedInt32Array(g["tris"])
			g["count"] = (g["tris"] as PackedInt32Array).size()
			out.append(g)
	out.sort_custom(func(a, b):
		var ca: Vector3 = (a["mn"] + a["mx"]) * 0.5
		var cb: Vector3 = (b["mn"] + b["mx"]) * 0.5
		if absf(ca.x - cb.x) > 0.002: return ca.x < cb.x
		if absf(ca.y - cb.y) > 0.002: return ca.y < cb.y
		return ca.z < cb.z)
	return out


static func _find(p: PackedInt32Array, x: int) -> int:
	while p[x] != x:
		p[x] = p[p[x]]
		x = p[x]
	return x


# A standalone mesh of one or more pieces (same surface), re-centred on `origin` (local space of the source mesh).
static func build_mesh(mi: MeshInstance3D, comp: Dictionary, origin: Vector3) -> ArrayMesh:
	var s: int = comp["surf"]
	var arr := mi.mesh.surface_get_arrays(s)
	var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	for t in (comp["tris"] as PackedInt32Array):
		keep.append(I[t * 3])
		keep.append(I[t * 3 + 1])
		keep.append(I[t * 3 + 2])
	var sub := _subset(arr, keep, origin)
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sub)
	m.surface_set_material(0, mi.mesh.surface_get_material(s))
	return m


# Rebuild the static mesh without the given pieces.
static func strip(mi: MeshInstance3D, comps: Array) -> void:
	var drop := {}
	for c in comps:
		var d: Dictionary = drop.get(c["surf"], {})
		for t in (c["tris"] as PackedInt32Array):
			d[t] = true
		drop[c["surf"]] = d
	var m := ArrayMesh.new()
	for s in range(mi.mesh.get_surface_count()):
		var arr := mi.mesh.surface_get_arrays(s)
		var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var d: Dictionary = drop.get(s, {})
		var keep := PackedInt32Array()
		for t in range(I.size() / 3):
			if not d.has(t):
				keep.append(I[t * 3])
				keep.append(I[t * 3 + 1])
				keep.append(I[t * 3 + 2])
		if keep.is_empty():
			continue
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _subset(arr, keep, Vector3.ZERO))
		m.surface_set_material(m.get_surface_count() - 1, mi.mesh.surface_get_material(s))
	mi.mesh = m


static func _subset(arr: Array, keep: PackedInt32Array, origin: Vector3) -> Array:
	var remap := {}
	var order := PackedInt32Array()
	var idx := PackedInt32Array()
	for v in keep:
		if not remap.has(v):
			remap[v] = order.size()
			order.append(v)
		idx.append(remap[v])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for a in range(Mesh.ARRAY_MAX):
		if a == Mesh.ARRAY_INDEX or arr[a] == null:
			continue
		var src = arr[a]
		if src is PackedVector3Array:
			var d := PackedVector3Array()
			for v in order:
				d.append(src[v] - (origin if a == Mesh.ARRAY_VERTEX else Vector3.ZERO))
			out[a] = d
		elif src is PackedVector2Array:
			var d2 := PackedVector2Array()
			for v in order:
				d2.append(src[v])
			out[a] = d2
		elif src is PackedColorArray:
			var d3 := PackedColorArray()
			for v in order:
				d3.append(src[v])
			out[a] = d3
		elif src is PackedFloat32Array and src.size() % maxi(arr[Mesh.ARRAY_VERTEX].size(), 1) == 0 and not src.is_empty():
			var per: int = src.size() / (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var d4 := PackedFloat32Array()
			for v in order:
				for k in range(per):
					d4.append(src[v * per + k])
			out[a] = d4
	out[Mesh.ARRAY_INDEX] = idx
	return out


# ── real props from the game's own models ───────────────────────────────────

static var protos := {}   # kind -> {mesh, info}; first piece of each kind, reused by the coffee maker and the cupboards


static func build_props(house: Node3D, host: Node3D, out_props: Array) -> void:
	protos.clear()
	var mi := house.find_child("Kitchen Decorate", true, false) as MeshInstance3D
	if not mi or not mi.mesh:
		return
	var picked: Array = []
	for c in components(mi):
		var kind := _kind_of(c)
		if kind == "":
			continue
		picked.append(c)
		var ctr: Vector3 = ((c["mn"] as Vector3) + (c["mx"] as Vector3)) * 0.5
		var mesh := build_mesh(mi, c, ctr)
		var info := _describe(mesh)
		if not protos.has(kind):
			protos[kind] = {"mesh": mesh, "info": info}
		var prop := _make_prop(kind, mesh, info, Color.WHITE, _label_of(kind), mi.global_transform * ctr)
		host.add_child(prop)
		out_props.append(prop)
	strip(mi, picked)


# Piece signatures from the game's own mesh: triangle counts and sizes pick out each kind.
static func _kind_of(c: Dictionary) -> String:
	var size: Vector3 = (c["mx"] as Vector3) - (c["mn"] as Vector3)
	var n: int = c["count"]
	if c["surf"] == 1 and size.y > 0.3:
		return "goblet"
	if c["surf"] == 0 and n == 320:
		return "mug"
	if c["surf"] == 0 and n == 426:
		return "cup"
	if c["surf"] == 0 and size.x > 0.35 and size.z > 0.35 and (n == 192 or n == 142):
		return "bowl"
	if c["surf"] == 0 and n == 48 and size.y > 0.3:
		return "carton"
	if c["surf"] == 0 and n == 136:
		return "box"
	if c["surf"] == 0 and n == 264 and size.y > 0.25:
		return "soap"
	if c["surf"] == 0 and n == 44:
		return "sponge"
	return ""


static func _label_of(kind: String) -> String:
	return {"mug": "Mug", "cup": "Espresso Cup", "goblet": "Wine Glass", "bowl": "Bowl", "carton": "Cereal Box", "box": "Pantry Box", "soap": "Dish Soap", "sponge": "Sponge"}.get(kind, "Dish")


# Where the cup's axis really is and how deep the liquid can go, measured from the real vertices.
static func _describe(mesh: ArrayMesh) -> Dictionary:
	var V: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var mn := Vector3(1e9, 1e9, 1e9)
	var mx := Vector3(-1e9, -1e9, -1e9)
	for v in V:
		mn = mn.min(v)
		mx = mx.max(v)
	var h := mx.y - mn.y
	var axis := Vector2.ZERO
	var cnt := 0
	for v in V:
		if v.y < mn.y + h * 0.1:
			axis += Vector2(v.x, v.z)
			cnt += 1
	axis /= maxf(float(cnt), 1.0)
	var radii: Array[float] = []
	for v in V:
		if v.y > mx.y - h * 0.06:
			radii.append((Vector2(v.x, v.z) - axis).length())
	radii.sort()
	var r_out: float = radii[int(radii.size() * 0.8)] if not radii.is_empty() else (mx.x - mn.x) * 0.4
	return {"size": mx - mn, "axis": Vector3(axis.x, 0.0, axis.y), "r_in": r_out * 0.84,
			"y0": mn.y + h * 0.12, "y1": mx.y - h * 0.12}


static func _make_visual(kind: String, mesh: ArrayMesh, info: Dictionary, tint: Color) -> Node3D:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.name = "Model"
	mi.mesh = mesh
	var src := mesh.surface_get_material(0)
	if tint != Color.WHITE and src is StandardMaterial3D:
		var m := (src as StandardMaterial3D).duplicate() as StandardMaterial3D
		m.albedo_color = (m.albedo_color * tint)
		mi.material_override = m
	root.add_child(mi)
	if kind == "mug" or kind == "cup":
		var liquid := CylinderMesh.new()
		liquid.top_radius = info["r_in"]
		liquid.bottom_radius = info["r_in"]
		liquid.height = 0.004
		liquid.radial_segments = 20
		var lmat := StandardMaterial3D.new()
		lmat.albedo_color = Color(0.16, 0.08, 0.04)
		lmat.roughness = 0.1
		var lmi := MeshInstance3D.new()
		lmi.name = "Liquid"
		lmi.mesh = liquid
		lmi.material_override = lmat
		var ax: Vector3 = info["axis"]
		lmi.position = Vector3(ax.x, info["y0"], ax.z)
		lmi.visible = false
		lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lmi.set_meta("y0", info["y0"])
		lmi.set_meta("y1", info["y1"])
		root.add_child(lmi)
	return root


static func _make_prop(kind: String, mesh: ArrayMesh, info: Dictionary, tint: Color, label: String, pos: Vector3) -> SmallProp:
	var prop := SmallProp.new()
	var half: Vector3 = (info["size"] as Vector3) * 0.5
	var mode := "coffee" if (kind == "mug" or kind == "cup") else ("soap" if kind == "soap" else ("bowl" if kind == "bowl" else ""))
	prop.setup_node(_make_visual(kind, mesh, info, tint), half, pos, label, "kitchen", mode)
	prop.set_meta("info", info)
	if kind == "carton":
		prop.set_meta("cereal", true)
	prop.set_meta("axis_off", info["axis"])
	return prop


# A cup built from the game's mug / espresso-cup model (tinted for variety). Null if the models are unavailable.
static func make_cup(kind: String, tint: Color, label: String, pos: Vector3) -> SmallProp:
	if not protos.has(kind):
		return null
	var p: Dictionary = protos[kind]
	return _make_prop(kind, p["mesh"], p["info"], tint, label, pos)


# Any game piece as a prop, optionally smaller (the real cereal cartons are bigger than a cupboard bay likes).
static func make_kind(kind: String, tint: Color, label: String, pos: Vector3, sc := 1.0) -> SmallProp:
	if not protos.has(kind):
		return null
	var p: Dictionary = protos[kind]
	var prop := SmallProp.new()
	var vis := _make_visual(kind, p["mesh"], p["info"], tint)
	vis.scale = Vector3.ONE * sc
	var half: Vector3 = (p["info"]["size"] as Vector3) * 0.5 * sc
	prop.setup_node(vis, half, pos, label, "kitchen", "")
	if kind == "carton":
		prop.set_meta("cereal", true)
	return prop


# World-space bounds of the toaster oven that sits on the kitchen counter (null AABB if it is not found).
static func find_oven(house: Node3D) -> AABB:
	var mi := house.find_child("Kitchen Decorate", true, false) as MeshInstance3D
	if not mi or not mi.mesh:
		return AABB()
	for c in components(mi):
		var size: Vector3 = (c["mx"] as Vector3) - (c["mn"] as Vector3)
		if c["surf"] == 0 and c["count"] == 244 and size.y > 0.35:
			return mi.global_transform * AABB(c["mn"], size)
	return AABB()
