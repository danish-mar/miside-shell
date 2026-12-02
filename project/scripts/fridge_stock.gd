class_name FridgeStock
extends RefCounted

## Stocks the kitchen fridge with the game's own food models, resting on its real shelves.
## Shelf tops measured from the Fridge mesh; the door swings out on the +X side.

const SHELF_Y := [1.088, 0.848, 0.588]
const X_CENTER := -10.0
const Z_MIN := -1.70
const Z_MAX := -1.12

# shelf index -> [kind, z, x-offset, yaw]
const LAYOUT := [
	[["milk", -1.64, 0.03, 0.0], ["milk", -1.53, 0.04, 0.1], ["juice", -1.41, 0.02, 0.0], ["juice", -1.31, 0.02, 0.25], ["milk", -1.20, 0.05, -0.1], ["cookie", -1.13, -0.06, 0.0]],
	[["packet", -1.58, 0.0, 0.0], ["carrot", -1.38, 0.06, 1.2], ["carrot", -1.33, -0.03, 1.7], ["carrot", -1.28, 0.05, 1.4], ["packet", -1.17, 0.02, 0.4]],
	[["meat", -1.64, 0.03, 0.3], ["meat", -1.53, 0.00, -0.2], ["juice", -1.40, 0.04, 0.0], ["carrot", -1.28, 0.0, 1.5], ["cookie", -1.17, 0.02, 0.0], ["cookie", -1.15, -0.05, 0.6]],
]


static func fill(host: Node3D, out_props: Array) -> void:
	_register_shelves(host)
	for s in range(LAYOUT.size()):
		for it in LAYOUT[s]:
			var kind: String = it[0]
			var p := FoodFactory.make(kind)
			var y: float = SHELF_Y[s] + p.half_size.y + 0.004
			p.position = Vector3(X_CENTER + float(it[2]), y, float(it[1]))
			p.rotation.y = float(it[3])
			p.set_meta("home", "fridge")
			host.add_child(p)
			out_props.append(p)


# Placeable shelf tops. The fridge's physics shape is one solid box, so shelves are explicit surfaces
# (group "place_surfaces"); the player's placement ray intersects them while their door is open.
static func _register_shelves(host: Node3D) -> void:
	for y in SHELF_Y:
		var n := Node3D.new()
		n.name = "FridgeShelf"
		n.add_to_group("place_surfaces")
		n.set_meta("y", y)
		n.set_meta("x0", -10.22)
		n.set_meta("x1", -9.74)
		n.set_meta("z0", Z_MIN - 0.02)
		n.set_meta("z1", Z_MAX + 0.04)
		n.set_meta("gate", "FridgeHinge")   # surface only counts while this hinged door is open
		host.add_child(n)
		var body := StaticBody3D.new()   # physical top so dropped items rest on the shelf instead of falling through
		body.collision_layer = 9
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.48, 0.03, 0.60)
		cs.shape = bs
		body.add_child(cs)
		body.position = Vector3(-9.98, y - 0.015, (Z_MIN + Z_MAX) * 0.5)
		host.add_child(body)
