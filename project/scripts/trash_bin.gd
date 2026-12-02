class_name TrashBin
extends StaticBody3D

## Kitchen bin with a hinged lid. Empty-handed [E] opens/closes it; with something in your hands [E] drops it
## in and it is gone for good. Replaces the single closed 'TrashBox' mesh so the lid can really open.

const OPEN_ANGLE := -108.0

var is_open := false
var contents: Array[String] = []

var _lid: Node3D
var _size := Vector3(0.43, 0.66, 0.38)
var _top := Vector3.ZERO     # centre of the opening, world space
var _audio: AudioStreamPlayer3D
var _close_timer: SceneTreeTimer
var _tween: Tween


func setup(house: Node3D) -> void:
	var src := house.find_child("TrashBox", true, false) as MeshInstance3D
	if not src or not src.mesh:
		queue_free()
		return
	var box := src.global_transform * src.get_aabb()
	_size = box.size
	var base := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	src.visible = false   # the old bin has a fixed, closed lid
	name = "TrashBin"
	collision_layer = 2
	collision_mask = 0
	global_position = base
	_build()
	_top = to_global(Vector3(0.0, _size.y, 0.0))
	_audio = AudioStreamPlayer3D.new()
	_audio.stream = load("res://assets/audio/book_drop_1.ogg") as AudioStream
	_audio.volume_db = -6.0
	_audio.max_distance = 8.0
	add_child(_audio)


func _build() -> void:
	var w := _size.x
	var h := _size.y
	var d := _size.z
	var green := _mat(Color(0.74, 0.86, 0.44), 0.85)
	var green_dk := _mat(Color(0.60, 0.72, 0.34), 0.85)
	var cream := _mat(Color(0.97, 0.93, 0.66), 0.7)
	var inside := _mat(Color(0.06, 0.05, 0.05), 1.0)

	_box(Vector3(w * 0.97, h - 0.045, d * 0.97), Vector3(0.0, (h - 0.045) * 0.5, 0.0), green)
	_box(Vector3(w, 0.04, d), Vector3(0.0, h - 0.04, 0.0), green_dk)                         # rim collar
	_box(Vector3(w * 0.84, 0.006, d * 0.80), Vector3(0.0, h - 0.018, 0.0), inside)           # dark opening
	_box(Vector3(w * 0.5, 0.045, 0.012), Vector3(0.0, h * 0.62, d * 0.49), green_dk)         # carry handle on the front
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.05, 0.08, 0.05), Vector3(sx * w * 0.38, 0.04, d * 0.35), _mat(Color(0.2, 0.2, 0.2), 0.8))   # feet

	_lid = Node3D.new()
	_lid.name = "LidHinge"
	_lid.position = Vector3(0.0, h - 0.012, -d * 0.5)   # hinged on the back edge
	add_child(_lid)
	var lid_mesh := _box(Vector3(w * 1.02, 0.04, d * 1.02), Vector3(0.0, 0.02, d * 0.51), cream, _lid)
	_box(Vector3(w * 0.3, 0.03, 0.05), Vector3(0.0, 0.05, d * 0.95), green_dk, _lid)         # lid grip
	lid_mesh.name = "Lid"

	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(w, h + 0.1, d)
	col.shape = bs
	col.position = Vector3(0.0, (h + 0.1) * 0.5, 0.0)
	add_child(col)


func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _box(sz: Vector3, pos: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	(parent if parent else self).add_child(mi)
	return mi


# ── interaction ─────────────────────────────────────────────────────────────

func accepts_item(item) -> bool:
	return item is SmallProp and not (item is CoffeeMakerProp)


func _held() -> SmallProp:
	var p := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	if p:
		var h = p.get("_held_small")
		if h and is_instance_valid(h):
			return h as SmallProp
	return null


func get_prompt() -> String:
	var held := _held()
	if held:
		if not accepts_item(held):
			return "(The coffee maker is staying out of the bin)"
		return "[E] Throw Away %s" % held.prop_label
	var n := " (%d inside)" % contents.size() if not contents.is_empty() else ""
	return ("[E] Close Bin Lid%s" if is_open else "[E] Open Bin Lid%s") % n


func interact() -> void:
	interact_from(null)


func interact_from(actor: Node) -> void:
	var held: SmallProp = null
	if actor:
		var h = actor.get("_held_small")
		if h and is_instance_valid(h):
			held = h as SmallProp
	if held:
		if accepts_item(held):
			_throw(actor, held)
		return
	_set_lid(not is_open)


func _set_lid(open: bool) -> void:
	is_open = open
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_BACK if open else Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_lid, "rotation_degrees:x", OPEN_ANGLE if open else 0.0, 0.28)
	if _audio and is_inside_tree():
		_audio.pitch_scale = 1.4 if open else 1.0
		_audio.play()


func _throw(actor: Node, item: SmallProp) -> void:
	if actor:
		actor.set("_held_small", null)
		if actor.has_method("trigger_hand_push"):
			actor.call("trigger_hand_push", 0.35)
	var label := item.prop_label
	item.set_held(true)   # no collisions while it falls in
	contents.append(label)
	if not is_open:
		_set_lid(true)
	var tw := create_tween()
	tw.tween_property(item, "global_position", _top + Vector3(0.0, 0.14, 0.0), 0.16)
	tw.tween_property(item, "global_position", _top - Vector3(0.0, 0.32, 0.0), 0.22).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(item, "scale", Vector3.ONE * 0.4, 0.22)
	tw.tween_callback(func():
		if is_instance_valid(item):
			item.queue_free()
		if _audio:
			_audio.pitch_scale = randf_range(0.8, 0.95)
			_audio.play())
	_close_timer = get_tree().create_timer(0.95)
	_close_timer.timeout.connect(func():
		if is_open:
			_set_lid(false))
	var p := get_tree().get_first_node_in_group("player")
	if p and p.has_method("show_toast"):
		p.call("show_toast", "Threw away %s" % label)
