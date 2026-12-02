class_name SeatProp
extends StaticBody3D

## Interactive seating zone for fixed multi-cushion furniture (Sofa, CornerSofa, SofaChair, BedSeat).

var prop_label := "Sofa"
var current_room := "main"
var _box_size := Vector3.ONE
var _slots := [] # Array of { "pos": Vector3, "fwd": Vector3, "stand": Vector3 }


func setup(label: String, room: String, box_pos: Vector3, box_size: Vector3, slots: Array) -> void:
	name = "SeatZone_" + label.replace(" ", "")
	prop_label = label
	current_room = room
	_slots = slots
	position = box_pos
	collision_layer = 2
	collision_mask = 0
	_box_size = box_size
	add_to_group("seats")

	var shape := BoxShape3D.new()
	shape.size = box_size
	var col := CollisionShape3D.new()
	col.shape = shape
	add_child(col)


func get_seat_pose(hit_pos := Vector3.ZERO) -> Dictionary:
	if _slots.is_empty():
		return {"seat_pos": global_position, "forward": Vector3.FORWARD, "stand_pos": global_position + Vector3(0.0, 0.4, -0.8)}
	var best: Dictionary = _slots[0]
	var best_d := INF
	for s in _slots:
		var sd := Vector2((s["pos"] as Vector3).x - hit_pos.x, (s["pos"] as Vector3).z - hit_pos.z).length()
		if sd < best_d:
			best_d = sd
			best = s
	return {
		"seat_pos": best["pos"],
		"forward": (best["fwd"] as Vector3).normalized(),
		"stand_pos": best["stand"],
		"lie": bool(best.get("lie", false)),
	}


func get_prompt() -> String:
	if not _slots.is_empty() and bool((_slots[0] as Dictionary).get("lie", false)):
		return "[E] Lie on %s" % prop_label
	return "[E] Sit on %s" % prop_label


func interact() -> void:
	pass


func interact_from(actor: Node) -> void:
	if actor and actor.has_method("sit_on_target"):
		var hit_pt: Vector3 = actor.call("_get_last_prop_hit_point") if actor.has_method("_get_last_prop_hit_point") else global_position
		actor.sit_on_target(self, hit_pt)


func covers(p: Vector3, margin := 0.25) -> bool:
	var l := to_local(p)
	return absf(l.x) <= _box_size.x * 0.5 + margin and absf(l.y) <= _box_size.y * 0.5 + 0.6 and absf(l.z) <= _box_size.z * 0.5 + margin


# All sitting slots: [{pos, fwd, stand}] in world space.
func slots() -> Array:
	return _slots
