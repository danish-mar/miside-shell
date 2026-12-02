class_name CurtainController
extends Node3D

## Opens / closes every window curtain. The two drapes are stretched across the glass by a vertex shader
## (so shadows and sun follow the cloth), tweened smoothly, with a little pleat ripple while it moves.

const SHADER_CODE := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 base_col : source_color = vec4(1.0);
uniform float closed = 0.0;
uniform float cen = 0.0;
uniform float h = 1.0;
uniform float gs[24];
uniform float y0 = 0.0;
uniform float y1 = 2.0;
uniform float g_min = 0.1;
uniform bool tieback = false;
uniform bool along_x = true;

void vertex() {
	float u = (along_x ? VERTEX.x : VERTEX.z) - cen;
	float au = abs(u);
	float yf = clamp((VERTEX.y - y0) / max(y1 - y0, 0.01), 0.0, 1.0) * 23.0;
	int yi = int(floor(yf));
	float g = mix(gs[yi], gs[min(yi + 1, 23)], fract(yf));   // inner edge of the drape at this height
	if (au >= h * 0.05) {
		float nu;
		float wave;
		if (tieback) {
			// untying: every row slides inward so the inner edge hangs straight, no stretching
			nu = au - (g - g_min) * closed;
			wave = sin(nu * 18.0 + VERTEX.y * 2.0) * 0.03 * sin(3.14159 * closed);
		} else {
			float k = min((h + 0.03) / max(h - g, 0.05), 2.6);
			nu = h - (h - au) * mix(1.0, k, closed);
			wave = sin(nu * 24.0 + au * 6.0) * (0.012 * closed + 0.035 * sin(3.14159 * closed));
		}
		if (along_x) { VERTEX.x = cen + sign(u) * nu; VERTEX.z += wave; }
		else { VERTEX.z = cen + sign(u) * nu; VERTEX.x += wave; }
	}
}

void fragment() {
	ALBEDO = (texture(tex, UV) * base_col).rgb;
	ROUGHNESS = 0.92;
}
"""

class CurtainProp:
	extends StaticBody3D
	var mat: ShaderMaterial
	var closed := 0.0
	var target := 0.0
	var label := "Curtains"
	var tieback := false
	var center := Vector3.ZERO
	var _tw: Tween

	func get_prompt() -> String:
		if tieback:
			return "[E] %s" % ("Tie Back Curtains" if target > 0.5 else "Untie Curtains")
		return "[E] %s %s" % ["Open" if target > 0.5 else "Close", label]

	func interact() -> void:
		target = 0.0 if target > 0.5 else 1.0
		if _tw:
			_tw.kill()
		_tw = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_tw.tween_method(_set_closed, closed, target, 1.5)

	func interact_from(_actor: Node) -> void:
		interact()

	func _set_closed(v: float) -> void:
		closed = v
		mat.set_shader_parameter("closed", v)


var _curtains: Array[CurtainProp] = []


func setup(house: Node3D) -> void:
	name = "CurtainController"
	add_to_group("curtains")
	var shader := Shader.new()
	shader.code = SHADER_CODE
	for n in house.find_children("*Curtains*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.name.ends_with("_Glass") or not mi.mesh or mi.mesh.get_surface_count() == 0:
			continue
		_add_curtain(mi, shader)


func _add_curtain(mi: MeshInstance3D, shader: Shader) -> void:
	var aabb := mi.get_aabb()
	var along_x := aabb.size.x > aabb.size.z
	var ax := 0 if along_x else 2
	var cen: float = aabb.get_center()[ax]
	var h: float = aabb.size[ax] * 0.5
	var verts: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var y0: float = aabb.position.y
	var y1: float = aabb.end.y
	var rows: Array = []
	for _r in range(24):
		rows.append(PackedFloat32Array())
	for v in verts:
		var au := absf(v[ax] - cen)
		if au < h * 0.05:
			continue   # rod rings
		var row := clampi(int((v.y - y0) / maxf(y1 - y0, 0.01) * 23.0 + 0.5), 0, 23)
		(rows[row] as PackedFloat32Array).append(au)
	var gs := PackedFloat32Array()
	gs.resize(24)
	for r in range(24):
		var a: PackedFloat32Array = rows[r]
		if a.size() < 6:
			gs[r] = -1.0
		else:
			a.sort()
			gs[r] = a[int(a.size() * 0.08)]   # ignores stray fold verts
	for r in range(24):   # empty rows copy the nearest row that has cloth
		var d := 1
		while gs[r] < 0.0 and d < 24:
			if r - d >= 0 and gs[r - d] >= 0.0:
				gs[r] = gs[r - d]
			elif r + d < 24 and gs[r + d] >= 0.0:
				gs[r] = gs[r + d]
			d += 1
		if gs[r] < 0.0:
			gs[r] = h * 0.95
	for _pass in range(3):
		var sm := gs.duplicate()
		for r in range(24):
			sm[r] = (gs[maxi(r - 1, 0)] + gs[r] * 2.0 + gs[mini(r + 1, 23)]) * 0.25
		gs = sm
	var g_min := 999.0
	var g_max := 0.0
	for r in range(24):
		g_min = minf(g_min, gs[r])
		g_max = maxf(g_max, gs[r])
	# a gap that changes with height (V shape) means a tie-back curtain
	var tieback := (g_max - g_min) > h * 0.2
	var src := mi.mesh.surface_get_material(0) as StandardMaterial3D
	var mat := ShaderMaterial.new()
	mat.shader = shader
	if src:
		mat.set_shader_parameter("tex", src.albedo_texture)
		mat.set_shader_parameter("base_col", src.albedo_color)
	mat.set_shader_parameter("cen", cen)
	mat.set_shader_parameter("h", h)
	mat.set_shader_parameter("gs", gs)
	mat.set_shader_parameter("g_min", g_min)
	mat.set_shader_parameter("tieback", tieback)
	mat.set_shader_parameter("y0", y0)
	mat.set_shader_parameter("y1", y1)
	mat.set_shader_parameter("along_x", along_x)
	mi.set_surface_override_material(0, mat)

	var prop := CurtainProp.new()
	prop.mat = mat
	prop.label = "Curtains"
	prop.tieback = tieback
	prop.collision_layer = 2
	prop.collision_mask = 0
	prop.center = mi.global_transform * aabb.get_center()
	prop.position = prop.center
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(aabb.size.x + 0.1, aabb.size.y, aabb.size.z + 0.1)
	col.shape = box
	prop.add_child(col)
	add_child(prop)
	_curtains.append(prop)


# 0 = fully open, 1 = fully closed, for the curtain nearest a window position (0 if none close by).
func closed_near(pos: Vector3) -> float:
	var best := 0.0
	var best_d := 1.8
	for c in _curtains:
		var d := Vector2(c.center.x - pos.x, c.center.z - pos.z).length()
		if d < best_d:
			best_d = d
			best = c.closed
	return best


# Agent API: close or open every curtain in a region ("living_room", "kitchen" or "all"). Returns how many moved.
func set_closed(region: String, closed: bool) -> int:
	var moved := 0
	for c in _curtains:
		var in_kitchen: bool = c.center.x < -5.4
		if region == "kitchen" and not in_kitchen:
			continue
		if region == "living_room" and (in_kitchen or c.center.x > 4.0):
			continue
		if (c.target > 0.5) != closed:
			c.interact()
			moved += 1
	return moved


func describe() -> Dictionary:
	var out := {}
	for c in _curtains:
		var where := "kitchen" if c.center.x < -5.4 else ("living_room" if c.center.x < 4.0 else "bedroom")
		out[where] = out.get(where, 0) + 1
	return out
