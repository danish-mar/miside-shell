class_name CoffeeMakerProp
extends SmallProp

## Retro drip coffee maker for the kitchen. A real carryable prop with an ecosystem around it:
## water tank + bean hopper you refill, a cup you place under the spout, coffee that actually fills that
## cup, and a brew Mita can run herself. [E] takes / fills / swaps cups, [F] brews.

const S := 1.5                                  # model scale: sized so the game's (oversized) mugs fit under the spout
const HALF := Vector3(0.19, 0.30, 0.21)
const TRAY_Y := 0.044                           # drip grate top (model units)
const TRAY_Z := 0.062                           # spout / cup centre (model units)
const WATER_PER_CUP := 0.25                     # tank fraction used by one cup (and a full cup of water refills this much)
const BEANS_PER_CUP := 0.12
const BREW_SECONDS := 35.0                      # one full cycle of the espresso machine recording

signal brew_finished(cup: SmallProp)

var is_brewing := false
var brew_progress := 0.0
var water := 0.75        # tank, 0..1
var beans := 0.5         # hopper, 0..1

var _electricity: ElectricityManager
var _root: Node3D
var _led_mat: StandardMaterial3D
var _pour_stream: MeshInstance3D
var _water_box: MeshInstance3D
var _beans_cyl: MeshInstance3D
var _brew_audio: AudioStreamPlayer3D
var _chime_audio: AudioStreamPlayer3D
var _active_cup: SmallProp
var _extra_cols: Array[CollisionShape3D] = []
var _cup_start := 0.0


func setup_machine(parent_room: Node3D, world_pos: Vector3, electricity: ElectricityManager, out_small_props: Array, prop_root: Node3D = null) -> void:
	_electricity = electricity
	_build_model()
	setup_node(_root, HALF, world_pos + Vector3(0.0, HALF.y, 0.0), "Coffee Maker", "kitchen", "coffeemaker")
	mass = 2.5
	_open_tray_collider()
	axis_lock_angular_x = true
	axis_lock_angular_z = true
	var host: Node3D = prop_root if prop_root else parent_room
	host.add_child(self)
	out_small_props.append(self)
	_build_audio()
	_spawn_cups(out_small_props, host)
	if _electricity and not _electricity.power_changed.is_connected(_on_power_changed):
		_electricity.power_changed.connect(_on_power_changed)
	_refresh_levels()
	_sync_power()



# One big box would swallow the cup under the spout (aiming at the cup hit the machine instead), so the
# collider is three pieces that leave the tray and cup free: back column, head overhang, base slab.
func _open_tray_collider() -> void:
	if _col:
		_col.queue_free()
		_col = null
	var parts := [
		[Vector3(0.21, 0.33, 0.085), Vector3(0.0, 0.165, -0.097)],   # back column (+ hopper above)
		[Vector3(0.22, 0.30, 0.19), Vector3(0.0, 0.30, -0.04)],      # head overhang and hopper, clear of the cup below
		[Vector3(0.25, 0.03, 0.27), Vector3(0.0, 0.015, 0.0)],       # base slab / drip tray
	]
	for pt in parts:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = (pt[0] as Vector3) * S
		cs.shape = bs
		cs.position = Vector3(0.0, -HALF.y, 0.0) + (pt[1] as Vector3) * S
		add_child(cs)
		if not _col:
			_col = cs   # SmallProp toggles this one while the machine is carried
		else:
			_extra_cols.append(cs)

# ── model ───────────────────────────────────────────────────────────────────

func _build_model() -> void:
	_root = Node3D.new()
	_root.name = "Model"
	_root.scale = Vector3.ONE * S
	_root.position = Vector3(0.0, -HALF.y, 0.0)   # base of the machine sits on the counter

	var teal := _mat(Color(0.62, 0.95, 0.86), 0.7)
	var teal_dk := _mat(Color(0.42, 0.78, 0.72), 0.7)
	var cream := _mat(Color(1.0, 0.98, 0.93), 0.7)
	var pink := _mat(Color(1.0, 0.58, 0.68), 0.6)
	var dark := _mat(Color(0.13, 0.12, 0.14), 0.6)
	var steel := _mat(Color(0.80, 0.82, 0.84), 0.25, 0.8)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.62, 0.84, 0.92, 0.42)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.1
	var water_m := StandardMaterial3D.new()
	water_m.albedo_color = Color(0.30, 0.62, 0.86)
	water_m.roughness = 0.2
	var bean_m := _mat(Color(0.24, 0.12, 0.06), 0.55)
	var coffee_m := StandardMaterial3D.new()
	coffee_m.albedo_color = Color(0.18, 0.09, 0.04)
	coffee_m.roughness = 0.18

	# base + drip tray
	_box(Vector3(0.25, 0.030, 0.27), Vector3(0.0, 0.015, 0.0), teal_dk)
	_box(Vector3(0.19, 0.010, 0.13), Vector3(0.0, 0.034, 0.062), dark)
	_box(Vector3(0.17, 0.006, 0.11), Vector3(0.0, 0.040, 0.062), steel)
	for k in range(-2, 3):
		_box(Vector3(0.004, 0.008, 0.11), Vector3(k * 0.032, 0.044, 0.062), dark)

	# back column with rounded top and a water window
	_box(Vector3(0.21, 0.26, 0.085), Vector3(0.0, 0.16, -0.097), teal)
	_caps(0.0425, 0.21, Vector3(0.0, 0.29, -0.097), teal, Vector3(0.0, 0.0, PI * 0.5))
	_box(Vector3(0.12, 0.15, 0.012), Vector3(0.0, 0.17, -0.052), cream)
	_box(Vector3(0.10, 0.13, 0.016), Vector3(0.0, 0.17, -0.051), glass)
	_water_box = _box(Vector3(0.094, 0.12, 0.012), Vector3(0.0, 0.168, -0.0505), water_m)
	_cyl(0.017, 0.012, Vector3(0.075, 0.095, -0.0535), pink, Vector3(PI * 0.5, 0.0, 0.0))
	_box(Vector3(0.004, 0.016, 0.004), Vector3(0.075, 0.103, -0.0475), cream)

	# brew head
	_box(Vector3(0.22, 0.075, 0.18), Vector3(0.0, 0.2475, -0.035), cream)
	_caps(0.0375, 0.22, Vector3(0.0, 0.2475, 0.055), cream, Vector3(0.0, 0.0, PI * 0.5))
	_box(Vector3(0.20, 0.012, 0.172), Vector3(0.0, 0.2905, -0.035), teal)
	_cyl(0.024, 0.012, Vector3(0.0, 0.2105, TRAY_Z), steel)
	_cyl(0.013, 0.026, Vector3(0.0, 0.203, TRAY_Z), dark)

	# bean hopper on top, you can see how full it is
	var hopper := StandardMaterial3D.new()
	hopper.albedo_color = Color(0.85, 0.92, 0.95, 0.35)
	hopper.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hopper.roughness = 0.1
	_cyl(0.043, 0.078, Vector3(0.0, 0.341, -0.07), hopper)
	_beans_cyl = _cyl(0.038, 0.070, Vector3(0.0, 0.340, -0.07), bean_m)
	_cyl(0.046, 0.012, Vector3(0.0, 0.386, -0.07), pink)

	# status LED
	_led_mat = StandardMaterial3D.new()
	_led_mat.albedo_color = Color(0.2, 0.85, 0.45)
	_led_mat.emission_enabled = true
	_led_mat.emission = Color(0.2, 0.85, 0.45)
	_led_mat.emission_energy_multiplier = 1.2
	var led := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.007
	sph.height = 0.014
	led.mesh = sph
	led.material_override = _led_mat
	led.position = Vector3(-0.075, 0.247, 0.093)
	led.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(led)
	_box(Vector3(0.026, 0.026, 0.006), Vector3(-0.075, 0.247, 0.0905), dark)

	_pour_stream = _cyl(0.0045, 0.075, Vector3(0.0, 0.155, TRAY_Z), coffee_m)
	_pour_stream.visible = false


func _mat(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _box(sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	_root.add_child(mi)
	return mi


func _cyl(r: float, h: float, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 16
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	_root.add_child(mi)
	return mi


func _caps(r: float, h: float, pos: Vector3, mat: Material, rot: Vector3) -> MeshInstance3D:
	var cm := CapsuleMesh.new()
	cm.radius = r
	cm.height = h
	cm.radial_segments = 16
	cm.rings = 4
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	_root.add_child(mi)
	return mi


# Water window and hopper show the real levels.
func _refresh_levels() -> void:
	if _water_box:
		var h := 0.12 * clampf(water, 0.0, 1.0)
		_water_box.visible = h > 0.004
		(_water_box.mesh as BoxMesh).size.y = maxf(h, 0.004)
		_water_box.position.y = 0.108 + h * 0.5
	if _beans_cyl:
		var bh := 0.070 * clampf(beans, 0.0, 1.0)
		_beans_cyl.visible = bh > 0.004
		(_beans_cyl.mesh as CylinderMesh).height = maxf(bh, 0.004)
		_beans_cyl.position.y = 0.305 + bh * 0.5


# ── cups ────────────────────────────────────────────────────────────────────

func _spawn_cups(out_small_props: Array, host: Node3D) -> void:
	var specs := [
		["Ceramic Coffee Mug", Color(1.0, 0.95, 0.96), true],
		["Blue Espresso Cup", Color(0.70, 0.84, 1.0), false],
	]
	for sp in specs:
		var cup := make_cup(str(sp[0]), sp[1] as Color, Vector3.ZERO)
		host.add_child(cup)
		if sp[2]:
			_snap_to_tray(cup)
		else:
			cup.global_position = to_global(Vector3(0.30, -HALF.y + cup.half_size.y + 0.002, 0.04))
		cup.freeze = true
		out_small_props.append(cup)


# The game's mug / espresso-cup model (tinted). Falls back to the plain procedural cup if the models are missing.
static func make_cup(label: String, col: Color, pos: Vector3) -> SmallProp:
	var kind := "cup" if ("Espresso" in label or "Cup" in label) else "mug"
	var real := KitchenDecor.make_cup(kind, col, label, pos)
	if real:
		return real
	var prop := SmallProp.new()
	prop.setup_node(CupFactory.make(col), CupFactory.HALF, pos, label, "kitchen", "coffee")
	return prop


func _spout_pos() -> Vector3:
	return to_global(Vector3(0.0, -HALF.y + TRAY_Y * S, TRAY_Z * S))


func _axis_of(c: SmallProp) -> Vector3:
	return c.global_position + c.global_basis * (c.get_meta("axis_off", Vector3.ZERO) as Vector3)


func _on_tray(c: SmallProp, slack: float = 1.0) -> bool:
	var sp := _spout_pos()
	var ax := _axis_of(c)
	if Vector2(ax.x - sp.x, ax.z - sp.z).length() > 0.09 * slack:
		return false
	var rest_y := sp.y + c.half_size.y
	return absf(c.global_position.y - rest_y) < 0.10 * slack


func cup_on_tray() -> SmallProp:
	var best: SmallProp = null
	var best_d := 1e9
	for n in get_tree().get_nodes_in_group("cups"):
		var c := n as SmallProp
		if not c or not is_instance_valid(c) or c.is_held() or c == self or not _on_tray(c):
			continue
		var ax := _axis_of(c)
		var d := Vector2(ax.x - _spout_pos().x, ax.z - _spout_pos().z).length()
		if d < best_d:
			best_d = d
			best = c
	return best


# Put the cup exactly under the spout, on its own axis (a mug with a handle is not centred on its box).
func _snap_to_tray(cup: SmallProp) -> void:
	var yaw := global_rotation.y
	var off := cup.get_meta("axis_off", Vector3.ZERO) as Vector3
	var sp := _spout_pos()
	var origin := Vector3(sp.x, sp.y + cup.half_size.y + 0.003, sp.z) - Basis(Vector3.UP, yaw) * off
	cup.global_transform = Transform3D(Basis(Vector3.UP, yaw), origin)


func place_cup(cup: SmallProp, push_aside: bool = true) -> void:
	var old := cup_on_tray()
	if old and old != cup and push_aside:
		old.global_position = to_global(Vector3(0.30, -HALF.y + old.half_size.y + 0.002, 0.04))
		old.freeze = true
	cup.drop_at(cup.global_transform, Vector3.ZERO, current_room)
	_snap_to_tray(cup)
	cup.freeze = true   # stays exactly under the spout; pick it up to take it away


# ── interaction ─────────────────────────────────────────────────────────────

static func is_bean_jar(label: String) -> bool:
	var l := label.to_lower()
	return "bean" in l or "roast" in l or "arabica" in l


func accepts_item(item) -> bool:
	if not (item is SmallProp) or item == self:
		return false
	var sp := item as SmallProp
	return sp.action_mode == "coffee" or is_bean_jar(sp.prop_label)


func _player() -> Node:
	return get_tree().get_first_node_in_group("player") if is_inside_tree() else null


func _held_item() -> SmallProp:
	var p := _player()
	if p:
		var h = p.get("_held_small")
		if h and is_instance_valid(h):
			return h as SmallProp
	return null


func get_prompt() -> String:
	var held := _held_item()
	if held and accepts_item(held):
		if is_bean_jar(held.prop_label):
			return "[E] Refill Coffee Beans   (Beans %d%%)" % int(beans * 100.0)
		if held.liquid_kind == "water":
			return "[E] Pour Water Into Tank   (Water %d%%)" % int(water * 100.0)
		return "[E] Put %s Under the Spout" % held.prop_label
	if not is_powered():
		return "[E] Take Coffee Maker   (No Electricity)"
	if is_brewing:
		return "Brewing... (%d%%)   Water %d%%" % [int(brew_progress * 100.0), int(water * 100.0)]
	return "[E] Take Coffee Maker   [F] Brew   —   Water %d%% · Beans %d%%" % [int(water * 100.0), int(beans * 100.0)]


func interact() -> void:
	interact_from(null)


func interact_from(actor: Node) -> void:
	var held: SmallProp = null
	if actor:
		var h = actor.get("_held_small")
		if h and is_instance_valid(h):
			held = h as SmallProp
	if held and accepts_item(held):
		_use_item(actor, held)
		return
	if actor and actor.has_method("pickup_small_prop"):
		if is_brewing:
			_stop_brew(false)
		actor.pickup_small_prop(self)


func _use_item(actor: Node, item: SmallProp) -> void:
	if is_bean_jar(item.prop_label):
		if beans >= 0.99:
			_notify("The bean hopper is already full")
			return
		beans = minf(beans + 0.5, 1.0)
		_refresh_levels()
		_chime(1.25)
		_notify("Refilled the bean hopper")
		return
	if item.liquid_kind == "water":
		var room := 1.0 - water
		if room < 0.01:
			_notify("The water tank is full")
			return
		var pour := minf(item.liquid_level * WATER_PER_CUP, room)
		water += pour
		item.set_liquid("water", item.liquid_level - pour / WATER_PER_CUP)
		_refresh_levels()
		_chime(1.15)
		_notify("Poured water into the tank")
		return
	# any other cup goes under the spout, replacing whatever is there
	if actor:
		actor.set("_held_small", null)
		if actor.has_method("trigger_hand_push"):
			actor.call("trigger_hand_push", 0.30)
	item.set_held(false)
	place_cup(item)
	_chime(1.0)
	_notify("%s is under the spout" % item.prop_label)


func trigger_action() -> void:
	var why := can_brew()
	if why != "":
		_chime(0.72)
		_notify(why)
		return
	start_brew()


func can_brew() -> String:
	if is_held():
		return "Put the coffee maker down first"
	if not is_powered():
		return "No Electricity — Kitchen Breaker is off"
	if is_brewing:
		return "Already brewing..."
	if water < WATER_PER_CUP * 0.5:
		return "The water tank is empty — pour water in"
	if beans < BEANS_PER_CUP * 0.5:
		return "Out of coffee beans — refill the hopper"
	var cup := cup_on_tray()
	if not cup:
		return "Put a cup under the spout first"
	if cup.liquid_kind == "water" and cup.liquid_level > 0.05:
		return "That cup has water in it — pour it out first"
	if cup.liquid_kind == "coffee" and cup.liquid_level > 0.92:
		return "That cup is already full"
	return ""


func start_brew() -> bool:
	if can_brew() != "":
		return false
	_active_cup = cup_on_tray()
	_cup_start = _active_cup.liquid_level if _active_cup.liquid_kind == "coffee" else 0.0
	is_brewing = true
	brew_progress = 0.0
	if _pour_stream:
		_pour_stream.visible = true
	_chime(1.12)
	if _brew_audio and is_inside_tree():
		_brew_audio.play()
	_sync_power()
	_notify("Brewing fresh coffee...")
	return true


# Mita keeps house: she tops up supplies and finds a cup, then brews.
func mita_prepare() -> SmallProp:
	water = maxf(water, 0.6)
	beans = maxf(beans, 0.4)
	_refresh_levels()
	var cup := cup_on_tray()
	if cup and cup.liquid_kind == "coffee" and cup.liquid_level > 0.5:
		return null
	if not cup:
		var best: SmallProp = null
		var best_d := 7.0
		for n in get_tree().get_nodes_in_group("cups"):
			var c := n as SmallProp
			if not c or c.is_held() or c.liquid_kind != "":
				continue
			var d := c.global_position.distance_to(global_position)
			if d < best_d:
				best_d = d
				best = c
		if best:
			place_cup(best, false)
		cup = best
	return cup


func set_held(held: bool) -> void:
	super.set_held(held)
	for c in _extra_cols:
		c.disabled = held
	if held and is_brewing:
		_stop_brew(false)


# ── power / audio / brewing ─────────────────────────────────────────────────

func is_powered() -> bool:
	if not _electricity:
		return true
	return _electricity.is_circuit_powered(current_room) and _electricity.is_circuit_powered("appliances")


func _on_power_changed(_c: String) -> void:
	_sync_power()


func _sync_power() -> void:
	var ok := is_powered()
	if not ok and is_brewing:
		_stop_brew(false)
	if _led_mat:
		if not ok:
			_led_mat.emission_enabled = false
			_led_mat.albedo_color = Color(0.18, 0.14, 0.14)
		elif is_brewing:
			_led_mat.emission_enabled = true
			_led_mat.emission = Color(1.0, 0.62, 0.18)
			_led_mat.albedo_color = Color(1.0, 0.65, 0.22)
		else:
			_led_mat.emission_enabled = true
			_led_mat.emission = Color(0.24, 0.88, 0.45)
			_led_mat.albedo_color = Color(0.24, 0.88, 0.45)


func _build_audio() -> void:
	_brew_audio = AudioStreamPlayer3D.new()
	_brew_audio.name = "CoffeeBrewAudio"
	_brew_audio.stream = load("res://assets/audio/espresso_machine.mp3") as AudioStream
	_brew_audio.volume_db = -3.0
	_brew_audio.max_distance = 10.0
	_brew_audio.unit_size = 3.0
	add_child(_brew_audio)
	_chime_audio = AudioStreamPlayer3D.new()
	_chime_audio.stream = load("res://assets/audio/ui_click.ogg") as AudioStream
	_chime_audio.volume_db = -6.0
	_chime_audio.max_distance = 7.0
	add_child(_chime_audio)


func _chime(pitch: float) -> void:
	if _chime_audio and _chime_audio.stream and is_inside_tree():
		_chime_audio.pitch_scale = pitch
		_chime_audio.play()


func _stop_brew(complete: bool) -> void:
	is_brewing = false
	if _pour_stream:
		_pour_stream.visible = false
	if not complete and _brew_audio and _brew_audio.playing:
		_brew_audio.stop()   # a finished brew lets the recording play out
	var cup := _active_cup
	_active_cup = null
	if complete and cup and is_instance_valid(cup):
		_chime(1.32)
		_notify("Coffee ready! Pick up the cup and press [F] to sip")
		brew_finished.emit(cup)
	elif not complete:
		_notify("Brewing stopped")
	_sync_power()


func _process(delta: float) -> void:
	super._process(delta)
	if not is_brewing:
		return
	if not is_powered():
		_stop_brew(false)
		return
	if not _active_cup or not is_instance_valid(_active_cup) or _active_cup.is_held() or not _on_tray(_active_cup, 1.8):
		_stop_brew(false)
		return
	var dp := delta / BREW_SECONDS
	brew_progress = minf(brew_progress + dp, 1.0)
	water = maxf(water - WATER_PER_CUP * dp, 0.0)
	beans = maxf(beans - BEANS_PER_CUP * dp, 0.0)
	_refresh_levels()
	_active_cup.set_liquid("coffee", lerpf(_cup_start, 1.0, brew_progress))
	_aim_stream(_active_cup)
	if water <= 0.001 and brew_progress < 1.0:
		_stop_brew(false)
		_notify("The tank ran dry")
		return
	if brew_progress >= 1.0:
		_stop_brew(true)


# Pour stream runs from the spout down to the surface of the coffee in the real cup.
func _aim_stream(cup: SmallProp) -> void:
	if not _pour_stream:
		return
	var liq := cup.find_child("Liquid", true, false) as Node3D
	var surface_world := liq.global_position if liq else cup.global_position
	var top_m := 0.19                                   # spout bottom, model units
	var low_m := _root.to_local(surface_world).y
	var len_m := maxf(top_m - low_m, 0.02)
	(_pour_stream.mesh as CylinderMesh).height = len_m
	_pour_stream.position = Vector3(0.0, low_m + len_m * 0.5, TRAY_Z)


func _notify(msg: String) -> void:
	var p := get_tree().get_first_node_in_group("player") if is_inside_tree() else null
	if p and p.has_method("show_toast"):
		p.call("show_toast", msg)
