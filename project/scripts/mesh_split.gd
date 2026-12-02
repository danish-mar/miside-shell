class_name MeshSplit
extends RefCounted

## Cut loose pieces (cloth, cushions) out of a baked furniture mesh. Triangles are grouped into connected pieces
## (vertices welded by position); `pick` gets each piece's AABB and says whether it leaves the furniture.
## Returns {"piece": Mesh or null, "rest": Mesh}; both keep the source materials.


static func cut(src: Mesh, surf: int, pick: Callable) -> Dictionary:
	var arr := src.surface_get_arrays(surf)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var weld := {}
	var id := PackedInt32Array()
	id.resize(v.size())
	for i in v.size():
		var k := Vector3i((v[i] * 500.0).round())
		if not weld.has(k):
			weld[k] = weld.size()
		id[i] = weld[k]
	var par := PackedInt32Array()
	par.resize(weld.size())
	for i in par.size():
		par[i] = i
	for t in idx.size() / 3:
		var r0 := _find(par, id[idx[t * 3]])
		for j in [1, 2]:
			par[_find(par, id[idx[t * 3 + j]])] = r0
	var box := {}
	for t in idx.size() / 3:
		var r := _find(par, id[idx[t * 3]])
		var b: AABB = box.get(r, AABB(v[idx[t * 3]], Vector3.ZERO))
		for j in 3:
			b = b.expand(v[idx[t * 3 + j]])
		box[r] = b
	var take := {}
	for r in box:
		take[r] = bool(pick.call(box[r]))
	var in_idx := PackedInt32Array()
	var out_idx := PackedInt32Array()
	for t in idx.size() / 3:
		var dst := in_idx if take[_find(par, id[idx[t * 3]])] else out_idx
		dst.append_array([idx[t * 3], idx[t * 3 + 1], idx[t * 3 + 2]])
	var rest := ArrayMesh.new()
	for s in src.get_surface_count():
		if s == surf:
			if out_idx.size() > 0:
				_add(rest, arr, out_idx, src.surface_get_material(s))
		else:
			rest.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(s))
			rest.surface_set_material(rest.get_surface_count() - 1, src.surface_get_material(s))
	var piece: ArrayMesh = null
	if in_idx.size() > 0:
		piece = ArrayMesh.new()
		_add(piece, arr, in_idx, src.surface_get_material(surf))
	return {"piece": piece, "rest": rest}


static func _find(par: PackedInt32Array, x: int) -> int:
	while par[x] != x:
		par[x] = par[par[x]]
		x = par[x]
	return x


# Same vertex arrays, a subset of triangles (unused vertices stay; they are never drawn).
static func _add(m: ArrayMesh, arr: Array, idx: PackedInt32Array, mat: Material) -> void:
	var a := arr.duplicate()
	a[Mesh.ARRAY_INDEX] = idx
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	m.surface_set_material(m.get_surface_count() - 1, mat)
