@tool
extends Node3D

const HOUSE_SCENE := preload("res://assets/house_static.glb")
const SHELF_BOOKS_SCENE := preload("res://assets/shelf_books.glb")
const DOOR_SCRIPT := preload("res://scripts/door.gd")
const HINGED_PROP_SCRIPT := preload("res://scripts/hinged_prop.gd")
const LAMP_PROP_SCRIPT := preload("res://scripts/lamp_prop.gd")
const WINDOW_LIGHTING_SCRIPT := preload("res://scripts/window_lighting.gd")
const MOTION_BLUR_SCRIPT := preload("res://scripts/motion_blur_effect.gd")
const PAUSE_MENU_SCRIPT := preload("res://scripts/ui/pause_menu.gd")
const SUN_FLARE_SCRIPT := preload("res://scripts/sun_flare.gd")
const MITA_PICKER_SCRIPT := preload("res://scripts/mita_picker.gd")
const COLLIDERS_JSON := "res://assets/house_colliders.json"
const SHELF_BOOKS_JSON := "res://assets/shelf_books.json"
const SHOW_MITA := true

const CLOCK_SOUNDS := [
	"res://assets/audio/clock_1.ogg",
	"res://assets/audio/clock_2.ogg",
	"res://assets/audio/clock_3.ogg",
]

var _fan: Node3D
var _recorder: RecorderProp
var _tv: TvProp
var _screens := []      # Array[TvProp]
var _remote: RemoteProp
var _chairs := []       # Array[ChairProp]
var _small_props := []  # Array[SmallProp]
var _gadgets := []      # Array[DeskGadget]
var _kitchen_cupboards: KitchenCupboards
var _drawers: FurnitureDrawers
var _electricity: ElectricityManager
var _coffee_maker: CoffeeMakerProp
var _room_interactables: RoomInteractables
var _weather: WeatherController
var _env_ref: Environment
var _sun_ref: DirectionalLight3D
var _clocks := [] # {h, m, s, axis}
var _clock_audio_players := []
var _clock_streams := []
var _ambient_players := []
var _last_second := -1

var _room_nodes := {}   # room_name -> Node3D
var _room_lights := {}  # room_name -> Array[OmniLight3D]
var _room_lamps := {}   # room_name -> Array[Node3D]
var _books := []        # Array[BookProp]
var _blanket: BlanketProp
var _doors := {}        # door_name -> Node3D
var _window_lighting: Node3D
var _vis_key := ""
var _player_ref: Node
var _mita_ref: Node3D
var _motion_blur_ref: CompositorEffect
var _pause_menu: Node
var _mita_picker: Node
var _sun_flare: Node


func _ready() -> void:
	_setup_environment()
	_build_house()
	if not Engine.is_editor_hint():
		_prefer_fastest_display()
		_setup_ambient_audio()
		_build_player()
		if SHOW_MITA:
			_build_mita()
			_build_vr()
		_build_sun_flare()
		_build_pause_menu()
		_update_room_visibility()


func _prefer_fastest_display() -> void:
	var best_idx := DisplayServer.window_get_current_screen()
	var best_hz := DisplayServer.screen_get_refresh_rate(best_idx)
	for i in range(DisplayServer.get_screen_count()):
		var hz := DisplayServer.screen_get_refresh_rate(i)
		if hz > best_hz + 1.0:
			best_hz = hz
			best_idx = i
	if best_idx != DisplayServer.window_get_current_screen():
		var was_fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN or DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		if was_fs:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_current_screen(best_idx)
		if was_fs:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	if best_hz >= 60.0:
		if Engine.has_singleton("LatencyUpscaling"):
			var lu := Engine.get_singleton("LatencyUpscaling")
			lu.set("reflex_fps_limit", best_hz)
			if lu.call("is_reflex_supported"):
				Engine.max_fps = 0
			else:
				Engine.max_fps = int(roundf(best_hz))
			_log_latency_upscaling.call_deferred()
		else:
			Engine.max_fps = int(roundf(best_hz))


func _log_latency_upscaling() -> void:
	for _i in range(8):
		await get_tree().process_frame
	if Engine.has_singleton("LatencyUpscaling"):
		var lu := Engine.get_singleton("LatencyUpscaling")
		print("LatencyUpscaling: Reflex=", lu.call("get_reflex_status"), " | DLSS=", lu.call("get_dlss_status"))


func _exit_tree() -> void:
	for sc in _screens:
		if sc and is_instance_valid(sc):
			(sc as TvProp).close_app(true)
	for p in _ambient_players + _clock_audio_players:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	_clock_streams.clear()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var st := _get_acoustics_state()
	_update_room_visibility_with(st)
	if _recorder:
		_recorder.update_spatial_acoustics(delta, st["room"], st["open_km"], st["open_mb"], st["open_bt"])
	if _fan and _room_nodes.get("main") and (_room_nodes["main"] as Node3D).visible:
		_fan.rotate_object_local(Vector3.BACK, deg_to_rad(140.0 * delta))

	var t := Time.get_time_dict_from_system()
	var sec := int(t["second"])
	if sec != _last_second:
		_last_second = sec
		_update_clock_hands(int(t["hour"]), int(t["minute"]), sec)
		_tick_clock_audio()


# ── Environment & Room Lighting ───────────────────────────────────────────────

func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.84, 0.64, 0.58)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.95, 0.72, 0.64)
	env.ambient_light_energy = 0.34
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.78
	env.glow_enabled = true
	env.glow_intensity = 0.32
	env.glow_strength = 0.50
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.12
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.ssao_enabled = true
	env.ssao_radius = 0.65
	env.ssao_intensity = 1.25
	env.ssao_power = 1.5
	env.ssao_detail = 0.45
	env.ssao_horizon = 0.08
	env.ssao_sharpness = 0.98
	env.ssao_light_affect = 0.20

	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	_env_ref = env

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.78, 0.60)
	sun.light_energy = 0.26
	sun.shadow_enabled = false
	sun.rotation_degrees = Vector3(-42, -32, 0)
	add_child(sun)
	_sun_ref = sun

	_room_lights["main"] = []
	_room_lights["kitchen"] = []
	_room_lights["bedroom"] = []
	_room_lights["bathroom"] = []


func _omni(pos: Vector3, color: Color, energy: float, rng: float, atten: float = 0.75) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = rng
	light.omni_attenuation = atten
	light.shadow_enabled = false
	add_child(light)
	return light


# ── Apartment Geometry, Colliders & Interactive Doors ─────────────────────────

func _build_house() -> void:
	var house: Node3D = null
	if HOUSE_SCENE:
		house = HOUSE_SCENE.instantiate() as Node3D
		add_child(house)
		_enable_glb_prop_surface_layer(house)
		_room_nodes["main"] = house.find_child("Main", true, false)
		_room_nodes["kitchen"] = house.find_child("Kitchen", true, false)
		_room_nodes["bedroom"] = house.find_child("Bedroom", true, false)
		_room_nodes["bathroom"] = house.find_child("Toilet*", true, false)

	_window_lighting = Node3D.new()
	_window_lighting.name = "WindowLighting"
	_window_lighting.set_script(WINDOW_LIGHTING_SCRIPT)
	add_child(_window_lighting)
	_window_lighting.call("setup", house)

	if not FileAccess.file_exists(COLLIDERS_JSON):
		return
	var text := FileAccess.get_file_as_string(COLLIDERS_JSON)
	var data: Variant = JSON.parse_string(text)
	if not (data is Dictionary):
		return

	var static_body := StaticBody3D.new()
	static_body.name = "HouseColliders"
	static_body.collision_layer = 9 # Layer 1 (player/interact) + bit 8 (prop surfaces)
	add_child(static_body)

	var blocker_body := StaticBody3D.new()
	blocker_body.name = "HouseBlockers"
	blocker_body.collision_layer = 1 # Player blockers only; books use exact trimesh on bit 8
	add_child(blocker_body)

	var custom_slabs := {
		"LivingRoomBookScaff": true,
		"Bedroom Cube Shelves 1": true,
		"Bedroom Cube Shelves 2": true,
		"Bed": true,
	}
	# Non-flat / cushioned / stepped furniture whose bounding boxes would float props in midair
	var shaped_surfaces := {
		"SofaChair": true, "Sofa": true, "CornerSofa": true, "ChairPC": true,
		"LivingRoomBook Chair": true, "Bedroom BedSeat": true, "Bedroom MUTableSeat": true,
		"Kitchen Stool 1": true, "Kitchen Stool 2": true, "SofaOttoman": true,
		"MiniShelvesStairs": true, "Bedroom ComputerTable": true, "Bedroom MUTable": true,
		"Bedroom TumbonRoll": true, "BedroomMiniTable": true, "Bedroom TrashBucket": true,
		"Bedroom Mirror": true, "BedroomBoxes": true, "BedroomBasket": true,
		"TumbBedroom": true, "BedroomCornerTumb": true, "LivingRoomBigTumb": true,
		"TVTumb": true, "UmbrellaBucket": true, "LivingRoomPlantTumb1": true,
		"BathroomShelves": true, "BathroomShelves 2": true, "BathroomShelves 3": true,
		"Bathroom Sink": true, "Toilet": true, "WashBasket": true,
		"WashMachine": true, "WashPlasticBasket 3": true, "Shower": true,
		"Kitchen BusketBox": true, "TumbVegetablesBuskets": true, "TrashBox": true,
		"Kitchen TV Tumb": true, "Kitchen Tumb": true, "Kitchen Stove": true,
		"Bigplant2": true, "Plant 6": true, "BigLamp": true,
		"Electrical panel": true, "HangingClothes": true, "ScarfEnterMain": true,
	}
	var skip_dynamic := {
		"DoorPhysic Exit": true,
		"DoorUp": true,
		"ChairPC": true,
		"Bedroom MUTableSeat": true,
		"LivingRoomBook Chair": true,
		"Kitchen Stool 1": true,
		"Kitchen Stool 2": true,
		"SofaOttoman": true,
	}
	var trimesh_attached := {}

	for c in data.get("colliders", []):
		# Skip Exit door & dynamic chairs/freezers wrapped as interactive rigid/hinged nodes;
		# skip hollow bookcases & multi-tier Bed so exact convex slabs take over.
		var cname := str(c["name"])
		if skip_dynamic.has(cname):
			continue
		if custom_slabs.has(cname):
			var sp: Array = c["pos"]
			var sr: Array = c["rot"]
			_add_custom_slabs(static_body, cname, Vector3(sp[0], sp[1], sp[2]), Quaternion(sr[0], sr[1], sr[2], sr[3]))
			continue
		var col := CollisionShape3D.new()
		var p: Array = c["pos"]
		var r: Array = c["rot"]
		col.position = Vector3(p[0], p[1], p[2])
		col.quaternion = Quaternion(r[0], r[1], r[2], r[3])

		if c["type"] == "box":
			var s: Array = c["size"]
			var box := BoxShape3D.new()
			box.size = Vector3(maxf(s[0], 0.02), maxf(s[1], 0.02), maxf(s[2], 0.02))
			col.shape = box
		elif c["type"] == "capsule":
			var cap := CapsuleShape3D.new()
			cap.radius = maxf(float(c["radius"]), 0.02)
			cap.height = maxf(float(c["height"]), cap.radius * 2.0)
			col.shape = cap
			var cdir := int(c.get("direction", 1))
			if cdir == 0:
				col.quaternion = col.quaternion * Quaternion.from_euler(Vector3(0, 0, PI * 0.5))
			elif cdir == 2:
				col.quaternion = col.quaternion * Quaternion.from_euler(Vector3(PI * 0.5, 0, 0))

		if shaped_surfaces.has(cname):
			blocker_body.add_child(col)
			if house and not trimesh_attached.has(cname):
				trimesh_attached[cname] = true
				_attach_prop_trimesh(house, cname)
		else:
			static_body.add_child(col)

	# Solid sub-floor slab prevents fast props from tunneling zero-thickness GLB floor planes,
	# plus wall-mounted shelf planks (Kitchen Shelves1/2 & TVTumb upper shelf).
	for ws in [
		[Vector3(-17.0, -0.500, -8.5), Vector3(21.0, 0.000, 9.5)],     # Apartment floor slab flush at Y=0
		[Vector3(-10.32, 1.725, 1.127), Vector3(-10.12, 1.775, 1.798)], # Kitchen Shelves1
		[Vector3(-6.53, 1.568, 5.733), Vector3(-5.98, 1.608, 6.021)],  # Kitchen Shelves2 lower
		[Vector3(-6.53, 2.131, 5.733), Vector3(-5.98, 2.171, 6.021)],  # Kitchen Shelves2 upper
		[Vector3(-1.42, 1.806, -4.252), Vector3(0.42, 1.846, -3.955)], # TVTumb wall shelf
	]:
		_add_box_bounds(static_body, ws[0], ws[1])

	for d in data.get("doors", []):
		var door := Node3D.new()
		door.name = str(d["name"])
		var dp: Array = d["pos"]
		door.position = Vector3(dp[0], dp[1], dp[2])
		door.set_script(DOOR_SCRIPT)
		add_child(door)
		_doors[door.name] = door

	# Locked apartment exit door
	var exit_door := Node3D.new()
	exit_door.name = "DoorPhysic Exit"
	exit_door.set_script(DOOR_SCRIPT)
	exit_door.set("locked", true)
	exit_door.set("attach_leaf_mesh", false)
	add_child(exit_door)

	if house and not Engine.is_editor_hint():
		_wire_house_props(house)


func _enable_glb_prop_surface_layer(node: Node) -> void:
	if node is StaticBody3D:
		(node as StaticBody3D).collision_layer |= 8
	for ch in node.get_children():
		_enable_glb_prop_surface_layer(ch)


func _attach_prop_trimesh(house: Node3D, cname: String) -> void:
	var targets := house.find_children(cname, "MeshInstance3D", true, false)
	for n in targets:
		var mi := n as MeshInstance3D
		if not mi or not mi.mesh:
			continue
		var before := {}
		for ch in mi.get_children():
			before[ch] = true
		mi.create_trimesh_collision()
		for ch in mi.get_children():
			if not before.has(ch) and ch is StaticBody3D:
				var sb := ch as StaticBody3D
				sb.collision_layer = 8
				sb.collision_mask = 0


func _add_box_bounds(static_body: StaticBody3D, mn: Vector3, mx: Vector3) -> void:
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = mx - mn
	col.shape = box
	col.position = (mn + mx) * 0.5
	static_body.add_child(col)


func _add_custom_slabs(static_body: StaticBody3D, cname: String, pos: Vector3, rot: Quaternion) -> void:
	# Replace enclosing bounding boxes with solid convex plank/mattress slabs so
	# hollow shelves stay open and surfaces match the visual geometry.
	if cname == "Bed":
		_add_box_bounds(static_body, Vector3(6.807, 0.004, -3.880), Vector3(8.485, 0.526, -1.230))
		_add_box_bounds(static_body, Vector3(6.807, 0.004, -3.930), Vector3(8.485, 0.873, -3.880))
		_add_box_bounds(static_body, Vector3(6.807, 0.004, -1.230), Vector3(8.485, 0.669, -1.180))
		return
	var slabs := []
	if cname == "LivingRoomBookScaff":
		slabs = [
			[Vector3(-0.559, -0.234, -1.236), Vector3( 0.559,  0.234, -0.507)],
			[Vector3(-0.583, -0.234, -0.507), Vector3(-0.533,  0.234,  1.236)],
			[Vector3( 0.533, -0.234, -0.507), Vector3( 0.583,  0.234,  1.236)],
			[Vector3(-0.559,  0.180, -0.507), Vector3( 0.559,  0.234,  1.236)],
			[Vector3(-0.533, -0.218,  0.043), Vector3( 0.533,  0.180,  0.083)],
			[Vector3(-0.533, -0.218,  0.632), Vector3( 0.533,  0.180,  0.672)],
			[Vector3(-0.559, -0.234,  1.196), Vector3( 0.559,  0.234,  1.236)],
		]
	else:
		slabs = [
			[Vector3(-0.432, -0.152, -0.443), Vector3( 0.432,  0.152, -0.403)],
			[Vector3(-0.418, -0.152, -0.030), Vector3( 0.418,  0.152,  0.010)],
			[Vector3(-0.432, -0.152,  0.381), Vector3( 0.432,  0.152,  0.421)],
			[Vector3(-0.458, -0.152, -0.421), Vector3(-0.418,  0.152,  0.421)],
			[Vector3( 0.418, -0.152, -0.421), Vector3( 0.458,  0.152,  0.421)],
			[Vector3(-0.015, -0.152, -0.403), Vector3( 0.015,  0.152,  0.403)],
			[Vector3(-0.432,  0.150, -0.421), Vector3( 0.432,  0.180,  0.421)],
		]
	for pair in slabs:
		var mn: Vector3 = pair[0]
		var mx: Vector3 = pair[1]
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = mx - mn
		col.shape = box
		col.quaternion = rot
		col.position = pos + rot * ((mn + mx) * 0.5)
		static_body.add_child(col)


func _wire_house_props(house: Node3D) -> void:
	_fan = house.find_child("RoomFloorLampVent", true, false) as Node3D

	# Clock arrows inside house_static
	_register_clock_group(house, "HallWallClocks HoursArrow", "HallWallClocks MinutesArrow", "HallWallClocks SecondsArrow", Vector3.UP)
	_register_clock_group(house, "WallClocksSmallArrow", "WallClocksMiddleArrow", "WallClocksBigArrow", Vector3.RIGHT)
	_register_clock_group(house, "BedroomSleepClocks H", "BedroomSleepClocks M", "BedroomSleepClocks S", Vector3.UP)

	# Warm golden glow on Bedroom MoonLamp + toggleable cozy table/floor lamps
	_tint_moon_lamp(house)
	_add_lamp("bedroom", "Moon Lamp", Vector3(7.74, 3.45, -3.90), Color(1.0, 0.78, 0.42), 0.20, 2.5, false, house.find_child("MoonLamp", true, false) as MeshInstance3D)
	_add_lamp("bedroom", "Desk Lamp", Vector3(6.26, 1.25, -3.59), Color(1.0, 0.76, 0.68), 0.30, 2.6, false, house.find_child("Bedroom TableLamp", true, false) as MeshInstance3D)
	_add_lamp("bedroom", "Bedside Lamp", Vector3(8.66, 0.92, -3.68), Color(1.0, 0.78, 0.58), 0.28, 2.4, false, house.find_child("Bedroom TumbLamp 1", true, false) as MeshInstance3D)
	_add_lamp("bedroom", "Vanity Lamp", Vector3(10.75, 1.24, -1.48), Color(1.0, 0.80, 0.62), 0.28, 2.4, false, house.find_child("Bedroom TumbLamp 2", true, false) as MeshInstance3D)
	_add_lamp("bedroom", "Corner Lamp", Vector3(4.70, 0.88, 2.56), Color(1.0, 0.78, 0.58), 0.28, 2.4, false, house.find_child("Bedroom TumbLamp 3", true, false) as MeshInstance3D)
	_add_lamp("main", "Side Lamp", Vector3(-4.79, 1.06, -0.56), Color(1.0, 0.82, 0.58), 0.30, 2.8, false, house.find_child("LittleLamp 1", true, false) as MeshInstance3D)
	_add_lamp("main", "Entry Lamp", Vector3(-1.76, 1.30, 3.28), Color(1.0, 0.82, 0.58), 0.30, 2.8, false, house.find_child("LittleLamp 2", true, false) as MeshInstance3D)
	_add_lamp("main", "Corner Floor Lamp", Vector3(3.58, 1.52, 1.48), Color(1.0, 0.84, 0.62), 0.38, 3.6, false, house.find_child("BigLamp", true, false) as MeshInstance3D)
	_add_lamp("kitchen", "Counter Lamp", Vector3(-5.58, 1.29, 3.61), Color(1.0, 0.84, 0.60), 0.32, 2.8, false, house.find_child("Kitchen LittleLamp", true, false) as MeshInstance3D)

	# Interactive Cassette Deck (Recorder + Tape) on the Main Hall TV stand
	_recorder = RecorderProp.new()
	_recorder.name = "CassetteRecorder"
	_recorder.position = Vector3(-1.55, 0.801, -3.55)
	_recorder.rotation_degrees = Vector3(0.0, 18.0, 0.0)
	_recorder.scale = Vector3(0.72, 0.72, 0.72)
	add_child(_recorder)

	# Interactive Living Room Smart TV, Kitchen TV, Bedroom Zen PC, & Remote
	_tv = TvProp.new()
	add_child(_tv)
	_screens.append(_tv)
	_spawn_kitchen_tv()
	_spawn_bedroom_pc()
	_wrap_remote(house)

	# Movable & sittable chairs, fixed sofas/benches, dining & bedroom gadgets
	_wrap_chairs(house)
	_spawn_seat_zones()
	_wrap_dining_and_bedroom_extras(house)

	_electricity = ElectricityManager.new()
	add_child(_electricity)
	_electricity.setup(house, _room_lamps)

	for sc in _screens:
		(sc as TvProp).set_electricity(_electricity)
	for gd in _gadgets:
		(gd as DeskGadget).set_electricity(_electricity)

	_kitchen_cupboards = KitchenCupboards.new()
	add_child(_kitchen_cupboards)
	FridgeStock.fill(self, _small_props)
	KitchenDecor.build_props(house, self, _small_props)   # real mugs, cups, glasses and bowls become props first
	_kitchen_cupboards.setup(house, _room_nodes.get("kitchen") as Node3D, _small_props)

	_drawers = FurnitureDrawers.new()
	add_child(_drawers)
	_drawers.setup(house)

	_coffee_maker = CoffeeMakerProp.new()
	_coffee_maker.setup_machine(_room_nodes.get("kitchen") as Node3D, Vector3(-8.05, 0.903, -0.35), _electricity, _small_props, self)

	var oven := OvenProp.new()
	add_child(oven)
	oven.setup(house, _electricity)

	var trash_bin := TrashBin.new()
	add_child(trash_bin)
	trash_bin.setup(house)

	_room_interactables = RoomInteractables.new()
	add_child(_room_interactables)
	_room_interactables.setup(house, _electricity, _small_props)

	_weather = WeatherController.new()
	_weather.add_to_group("weather")
	add_child(_weather)
	_weather.setup(_env_ref, _sun_ref, _window_lighting, _room_lights, _room_lamps, house, _electricity)

	var curtains := CurtainController.new()
	add_child(curtains)
	curtains.setup(house)

	# Interactive pullable books on shelves (replaces static merged Books1/4/5/Bedroom/Kitchen meshes)
	_spawn_shelf_books(house)

	# Interactive cabinet, electrical panel, freezer, wardrobe, and fridge doors
	_wrap_hinged_node(house, "DoorDown", "Fridge", 1.35,
		"res://assets/audio/fridge_open.ogg", "res://assets/audio/fridge_close.ogg",
		Vector3(0.14, 1.35, 0.78), Vector3(0.0, -0.68, 0.38))
	_wrap_hinged_baked(house, "DoorUp", "Freezer", Vector3(-9.687, 1.685, -1.769), 1.35,
		"res://assets/audio/fridge_open.ogg", "res://assets/audio/fridge_close.ogg",
		Vector3(0.14, 0.66, 0.76), Vector3(-0.02, 0.0, 0.38))
	_wrap_hinged_baked(house, "Bedroom WardrobeDoorL", "Wardrobe", Vector3(10.17, 1.41, -3.607), -1.35,
		"res://assets/audio/cabinet_open.ogg", "res://assets/audio/cabinet_close.ogg",
		Vector3(0.10, 2.75, 0.65), Vector3(0.03, 0.0, 0.33))
	_wrap_hinged_baked(house, "Bedroom WardrobeDoorR", "Wardrobe", Vector3(10.17, 1.41, -2.281), 1.35,
		"res://assets/audio/cabinet_open.ogg", "res://assets/audio/cabinet_close.ogg",
		Vector3(0.10, 2.75, 0.65), Vector3(0.03, 0.0, -0.33))

	for n in house.find_children("Door*", "", true, false):
		var par := n.get_parent()
		if not par:
			continue
		if "Electrical panel" in par.name:
			_wrap_hinged_node_ref(n as Node3D, "Panel", -2.0,
				"res://assets/audio/panel_open.ogg", "res://assets/audio/panel_close.ogg",
				Vector3(0.36, 0.36, 0.08), Vector3(-0.175, 0.0, 0.0))
		elif "Scarf" in par.name:
			_wrap_hinged_node_ref(n as Node3D, "Cabinet", -1.55,
				"res://assets/audio/cabinet_open.ogg", "res://assets/audio/cabinet_close.ogg",
				Vector3(0.76, 0.38, 0.12), Vector3(0.37, 0.08, 0.0))


func _spawn_kitchen_tv() -> void:
	var n := Vector3(0.6255, 0.0, -0.7802).normalized()
	var r := Vector3.UP.cross(n).normalized()
	var pos := Vector3(-9.5041, 1.1966, 5.2395) + n * 0.011
	var ktv := TvProp.new()
	ktv.setup({
		"name": "KitchenTvYoutube",
		"label": "Kitchen YouTube TV",
		"room": "kitchen",
		"uses_remote": false,
		"screen_w": 0.392,
		"screen_h": 0.328,
		"app_w": 768,
		"app_h": 640,
		"mode": "youtube",
		"url": "https://www.youtube.com",
		"profile_dir": "/tmp/miside_youtube_kitchen",
		"transform": Transform3D(Basis(r, Vector3.UP, n), pos),
	})
	add_child(ktv)
	_screens.append(ktv)


func _spawn_bedroom_pc() -> void:
	var bl := Vector3(4.979, 1.110, -3.640)
	var br := Vector3(5.834, 1.110, -3.706)
	var tl := Vector3(4.973, 1.623, -3.720)
	var tr := Vector3(5.828, 1.623, -3.786)
	var r := (br - bl).normalized()
	var u := (tl - bl).normalized()
	var n := r.cross(u).normalized()
	var pos := (bl + tr) * 0.5 + n * 0.0025
	var pc := TvProp.new()
	pc.setup({
		"name": "BedroomPcMonitor",
		"label": "Zen Browser (PC)",
		"room": "bedroom",
		"uses_remote": false,
		"screen_w": 0.846,
		"screen_h": 0.506,
		"app_w": 1024,
		"app_h": 612,
		"mode": "zen",
		"profile_dir": "/tmp/miside_zen_bedroom",
		"transform": Transform3D(Basis(r, u, n), pos),
	})
	add_child(pc)
	_screens.append(pc)


func _wrap_remote(house: Node3D) -> void:
	var rmesh := house.find_child("RemoteTV", true, false) as MeshInstance3D
	if not rmesh or not rmesh.mesh:
		return
	_remote = RemoteProp.new()
	_remote.setup(rmesh, _tv)
	add_child(_remote)


func _wrap_chairs(house: Node3D) -> void:
	var specs := [
		["Kitchen Chair 1", "Dining Chair", "kitchen", Vector3.RIGHT, 0.51],
		["Kitchen Chair 2", "Dining Chair", "kitchen", Vector3.RIGHT, 0.51],
		["Kitchen Chair 3", "Dining Chair", "kitchen", Vector3.LEFT, 0.51],
		["Kitchen Chair 4", "Dining Chair", "kitchen", Vector3.LEFT, 0.51],
		["Kitchen Stool 1", "Kitchen Stool", "kitchen", Vector3.RIGHT, 0.70],
		["Kitchen Stool 2", "Kitchen Stool", "kitchen", Vector3(-0.7, 0.0, -0.7), 0.70],
		["ChairPC", "Gaming Chair", "bedroom", Vector3(0.35, 0.0, -0.94), 0.55],
		["Bedroom MUTableSeat", "Vanity Stool", "bedroom", Vector3.RIGHT, 0.61],
		["LivingRoomBook Chair", "Reading Stool", "main", Vector3(-0.8, 0.0, 0.6), 0.49],
		["SofaOttoman", "Ottoman", "main", Vector3.BACK, 0.56],
	]
	for sp in specs:
		var mi := house.find_child(sp[0], true, false) as MeshInstance3D
		if mi and mi.mesh:
			var cp := ChairProp.new()
			cp.setup(mi, sp[1], sp[2], sp[3], float(sp[4]))
			add_child(cp)
			_chairs.append(cp)


func _spawn_seat_zones() -> void:
	var sofa := SeatProp.new()
	sofa.setup("Sofa", "main", Vector3(-0.52, 0.50, 0.72), Vector3(3.10, 0.72, 1.15), [
		{"pos": Vector3(-1.25, 0.50, 0.62), "fwd": Vector3.FORWARD, "stand": Vector3(-1.25, 0.875, -0.28)},
		{"pos": Vector3(-0.52, 0.50, 0.62), "fwd": Vector3.FORWARD, "stand": Vector3(-0.52, 0.875, -0.28)},
		{"pos": Vector3(0.20, 0.50, 0.62), "fwd": Vector3.FORWARD, "stand": Vector3(0.20, 0.875, -0.28)},
	])
	add_child(sofa)

	var csofa := SeatProp.new()
	csofa.setup("Corner Sofa", "main", Vector3(-4.46, 0.48, -2.21), Vector3(1.05, 0.72, 2.02), [
		{"pos": Vector3(-4.35, 0.48, -2.65), "fwd": Vector3.RIGHT, "stand": Vector3(-3.55, 0.875, -2.65)},
		{"pos": Vector3(-4.35, 0.48, -1.78), "fwd": Vector3.RIGHT, "stand": Vector3(-3.55, 0.875, -1.78)},
	])
	add_child(csofa)

	var achair := SeatProp.new()
	achair.setup("Lounge Chair", "main", Vector3(3.16, 0.52, 2.20), Vector3(1.32, 0.76, 1.32), [
		{"pos": Vector3(3.02, 0.52, 2.06), "fwd": Vector3(-0.7, 0.0, -0.7), "stand": Vector3(2.25, 0.875, 1.32)},
	])
	add_child(achair)

	var bseat := SeatProp.new()
	bseat.setup("Bed Bench", "bedroom", Vector3(7.65, 0.30, -0.90), Vector3(1.18, 0.54, 0.60), [
		{"pos": Vector3(7.35, 0.49, -0.90), "fwd": Vector3.BACK, "stand": Vector3(7.35, 0.875, -0.22)},
		{"pos": Vector3(7.95, 0.49, -0.90), "fwd": Vector3.BACK, "stand": Vector3(7.95, 0.875, -0.22)},
	])
	add_child(bseat)

	# the bed: two lying spots (hips position, head toward -Z), each with a stand-up spot beside the bed
	var bed := SeatProp.new()
	bed.setup("Bed", "bedroom", Vector3(7.67, 0.56, -2.55), Vector3(1.8, 0.2, 2.9), [
		{"pos": Vector3(7.25, 0.585, -2.55), "fwd": Vector3.BACK, "stand": Vector3(6.45, 0.875, -2.3), "lie": true},
		{"pos": Vector3(8.10, 0.585, -2.55), "fwd": Vector3.BACK, "stand": Vector3(8.95, 0.875, -2.3), "lie": true},
	])
	add_child(bed)


# Throws baked into furniture meshes become loose props: [mesh node, surface, label, room, picks a piece by its AABB]
func _loosen_cloths(house: Node3D) -> void:
	for c in [
		["CornerSofa", 1, "Sofa Cloth", "main", func(_b: AABB) -> bool: return true],
		["Bedroom BedSeat", 0, "Bench Cloth", "bedroom", func(b: AABB) -> bool: return b.size.x > 0.5 and b.size.y > 0.4 and b.position.x > 7.5],
	]:
		var mi := house.find_child(c[0], true, false) as MeshInstance3D
		if not mi or not mi.mesh:
			continue
		var cut := MeshSplit.cut(mi.mesh, int(c[1]), c[4])
		if cut["piece"] == null:
			continue
		mi.mesh = cut["rest"]
		var cm := MeshInstance3D.new()
		cm.name = str(c[2])
		cm.mesh = cut["piece"]
		cm.transform = mi.transform
		mi.get_parent().add_child(cm)
		var prop := SmallProp.new()
		prop.setup(cm, str(c[2]), str(c[3]))
		add_child(prop)
		_small_props.append(prop)


func _wrap_dining_and_bedroom_extras(house: Node3D) -> void:
	_loosen_cloths(house)
	for sp in [
		["Kitchen Teapot", "Kettle", "kitchen", "kettle"],
		["Kitchen SaltShaker", "Salt Shaker", "kitchen", "salt"],
		["ApplePlate", "Apple Plate", "kitchen", ""],
		["Kitchen CutBoard", "Cutting Board", "kitchen", ""],
		["Discketa", "Floppy Disk", "bedroom", "disk"],
	]:
		var mi := house.find_child(sp[0], true, false) as MeshInstance3D
		if mi and mi.mesh:
			var prop := SmallProp.new()
			prop.setup(mi, sp[1], sp[2], sp[3])
			add_child(prop)
			_small_props.append(prop)

	for gp in [
		["StoveOven", "oven", "Oven"],
		["RoomFan", "fan", "Desk Fan"],
		["DigitalClock", "clock", "Desk Clock"],
		["ChibiAnita", "bobble", "Chibi Anita"],
	]:
		var gmi := house.find_child(gp[0], true, false) as MeshInstance3D
		if gmi and gmi.mesh:
			var gd := DeskGadget.new()
			gd.setup(gmi, gp[1], gp[2])
			var par := house.find_child("Bedroom" if gp[1] != "oven" else "Kitchen", true, false)
			(par if par else self).add_child(gd)
			_gadgets.append(gd)


func cycle_weather() -> String:
	if _weather:
		return _weather.cycle_weather()
	return ""


func _wrap_hinged_baked(house: Node3D, node_name: String, noun: String, hinge_world: Vector3, angle: float,
		open_sfx: String, close_sfx: String, col_size: Vector3, col_off: Vector3) -> void:
	var target := house.find_child(node_name, true, false) as Node3D
	if not target or not target.get_parent():
		return
	var par := target.get_parent()
	var pivot := Node3D.new()
	pivot.name = noun + "BakedHinge"
	pivot.position = hinge_world
	pivot.set_script(HINGED_PROP_SCRIPT)
	pivot.call("setup", noun, angle, open_sfx, close_sfx, col_size, col_off)
	par.remove_child(target)
	target.position = -hinge_world
	pivot.add_child(target)
	par.add_child(pivot)


func _wrap_hinged_node(house: Node3D, node_name: String, noun: String, angle: float,
		open_sfx: String, close_sfx: String, col_size: Vector3, col_off: Vector3) -> void:
	var target := house.find_child(node_name, true, false) as Node3D
	if target:
		_wrap_hinged_node_ref(target, noun, angle, open_sfx, close_sfx, col_size, col_off)


func _wrap_hinged_node_ref(target: Node3D, noun: String, angle: float,
		open_sfx: String, close_sfx: String, col_size: Vector3, col_off: Vector3) -> void:
	var par := target.get_parent()
	if not par:
		return
	var pivot := Node3D.new()
	pivot.name = noun + "Hinge"
	pivot.position = target.position
	pivot.set_script(HINGED_PROP_SCRIPT)
	pivot.call("setup", noun, angle, open_sfx, close_sfx, col_size, col_off)

	par.remove_child(target)
	target.position = Vector3.ZERO
	pivot.add_child(target)
	par.add_child(pivot)


func _register_clock_group(house: Node3D, h_name: String, m_name: String, s_name: String, local_axis: Vector3) -> void:
	var hours := house.find_children(h_name + "*", "", true, false)
	var mins := house.find_children(m_name + "*", "", true, false)
	var secs := house.find_children(s_name + "*", "", true, false)
	for i in range(mini(hours.size(), mini(mins.size(), secs.size()))):
		var h_node := hours[i] as Node3D
		if h_node:
			_clocks.append({
				"h": h_node,
				"m": mins[i] as Node3D,
				"s": secs[i] as Node3D,
				"axis": local_axis,
			})


func _tint_moon_lamp(_house: Node3D) -> void:
	pass


func _add_lamp(room: String, label: String, lamp_pos: Vector3, col: Color, energy: float, rng: float,
		start_on: bool, shade_mesh: MeshInstance3D = null) -> void:
	var lamp := Node3D.new()
	lamp.name = "Lamp_" + label.replace(" ", "")
	lamp.set_script(LAMP_PROP_SCRIPT)
	lamp.call("setup", label, lamp_pos, col, energy, rng, start_on, shade_mesh)
	add_child(lamp)
	if not _room_lamps.has(room):
		_room_lamps[room] = []
	_room_lamps[room].append(lamp)


func _update_clock_hands(hour: int, minute: int, second: int) -> void:
	var s_ang := -(float(second) / 60.0) * TAU
	var m_ang := -((float(minute) + float(second) / 60.0) / 60.0) * TAU
	var h_ang := -((float(hour % 12) + float(minute) / 60.0) / 12.0) * TAU
	for c in _clocks:
		var ax: Vector3 = c["axis"]
		var hn := c["h"] as Node3D
		var mn := c["m"] as Node3D
		var sn := c["s"] as Node3D
		if not c.has("base_h"):
			c["base_h"] = hn.basis
			c["base_m"] = mn.basis
			c["base_s"] = sn.basis
		hn.basis = (c["base_h"] as Basis) * Basis(ax, h_ang)
		mn.basis = (c["base_m"] as Basis) * Basis(ax, m_ang)
		sn.basis = (c["base_s"] as Basis) * Basis(ax, s_ang)


# ── 3D Spatial Room Ambience & Props Audio ────────────────────────────────────

func _setup_ambient_audio() -> void:
	# Subtle house room tone
	var amb_stream := load("res://assets/audio/house_ambient.ogg") as AudioStream
	if amb_stream:
		if amb_stream is AudioStreamOggVorbis:
			(amb_stream as AudioStreamOggVorbis).loop = true
		var amb := AudioStreamPlayer.new()
		amb.stream = amb_stream
		amb.volume_db = -18.0
		amb.autoplay = true
		add_child(amb)
		_ambient_players.append(amb)

	# 3D Kitchen Fridge hum
	var fridge_stream := load("res://assets/audio/fridge_hum.ogg") as AudioStream
	if fridge_stream:
		if fridge_stream is AudioStreamOggVorbis:
			(fridge_stream as AudioStreamOggVorbis).loop = true
		var fridge_audio := AudioStreamPlayer3D.new()
		fridge_audio.position = Vector3(-9.9, 1.0, -1.4)
		fridge_audio.stream = fridge_stream
		fridge_audio.volume_db = -11.0
		fridge_audio.max_distance = 6.5
		fridge_audio.autoplay = true
		add_child(fridge_audio)
		_ambient_players.append(fridge_audio)

	for path in CLOCK_SOUNDS:
		var cs := load(path) as AudioStream
		if cs:
			_clock_streams.append(cs)

	# 3D Ticking Clocks (Main Hall, Kitchen, Bedroom)
	for pos in [
		Vector3(-0.50, 2.62, -3.97),
		Vector3(-10.27, 2.51, 1.46),
		Vector3(7.65, 2.59, 2.97),
	]:
		var clk := AudioStreamPlayer3D.new()
		clk.position = pos
		clk.volume_db = -15.0
		clk.max_distance = 5.5
		add_child(clk)
		_clock_audio_players.append(clk)


func _tick_clock_audio() -> void:
	if _clock_streams.is_empty():
		return
	var stream := _clock_streams[randi() % _clock_streams.size()] as AudioStream
	for clk in _clock_audio_players:
		var p := clk as AudioStreamPlayer3D
		p.stream = stream
		p.play()


# ── Player ────────────────────────────────────────────────────────────────────

func _get_acoustics_state() -> Dictionary:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	var cur := "main"
	if player:
		var px := player.global_position.x
		if px < -5.15: cur = "kitchen"
		elif px < 4.15: cur = "main"
		elif px < 11.15: cur = "bedroom"
		else: cur = "bathroom"
	return {
		"room": cur,
		"open_km": _doors.has("DoorPhysic Kitchen-Main") and _doors["DoorPhysic Kitchen-Main"].is_open,
		"open_mb": _doors.has("DoorPhysic Main-Bedroom") and _doors["DoorPhysic Main-Bedroom"].is_open,
		"open_bt": _doors.has("DoorPhysic Bedroom-Toilet") and _doors["DoorPhysic Bedroom-Toilet"].is_open,
	}


func _update_room_visibility() -> void:
	_update_room_visibility_with(_get_acoustics_state())


func _update_room_visibility_with(st: Dictionary) -> void:
	var cur: String = st["room"]
	var open_km: bool = st["open_km"]
	var open_mb: bool = st["open_mb"]
	var open_bt: bool = st["open_bt"]

	var key := "%s_%d_%d_%d" % [cur, int(open_km), int(open_mb), int(open_bt)]
	if key == _vis_key:
		return
	_vis_key = key

	var vis := {"main": false, "kitchen": false, "bedroom": false, "bathroom": false}
	vis[cur] = true
	if open_km and (cur == "kitchen" or cur == "main"):
		vis["kitchen"] = true
		vis["main"] = true
	if open_mb and (cur == "main" or cur == "bedroom"):
		vis["main"] = true
		vis["bedroom"] = true
	if open_bt and (cur == "bedroom" or cur == "bathroom"):
		vis["bedroom"] = true
		vis["bathroom"] = true

	for r in _room_nodes:
		var n := _room_nodes[r] as Node3D
		if n and is_instance_valid(n):
			n.visible = vis[r]
	for r in _room_lights:
		for l in _room_lights[r]:
			if is_instance_valid(l):
				(l as Light3D).visible = vis[r]
	for r in _room_lamps:
		for lamp in _room_lamps[r]:
			if is_instance_valid(lamp):
				lamp.call("set_room_visible", vis[r])
	for b in _books:
		if not is_instance_valid(b):
			continue
		var bp := b as BookProp
		if bp:
			bp.visible = (vis.get(bp.current_room, true) or bp.is_held()) and not bool(bp.get_meta("drawer_hidden", false))
	if _blanket and is_instance_valid(_blanket):
		_blanket.visible = vis.get(_blanket.current_room, true) or _blanket.is_held()
	for sc in _screens:
		if not is_instance_valid(sc):
			continue
		var tvp := sc as TvProp
		if tvp:
			var rvis := bool(vis.get(tvp.room_name, true))
			tvp.visible = rvis
			tvp.set_room_occluded(not rvis)
	if _remote and is_instance_valid(_remote):
		_remote.visible = (vis.get("main", true) or _remote.is_held()) and not bool(_remote.get_meta("drawer_hidden", false))
	for ch in _chairs:
		if not is_instance_valid(ch):
			continue
		var cp := ch as ChairProp
		if cp:
			cp.visible = vis.get(cp.current_room, true) or cp.is_held()
	for sp in _small_props:
		if not is_instance_valid(sp):
			continue
		var sm := sp as SmallProp
		if sm:
			sm.visible = (vis.get(sm.current_room, true) or sm.is_held()) and not bool(sm.get_meta("drawer_hidden", false))
	if _electricity:
		_electricity.set_visible_rooms(vis)
	if _room_interactables:
		_room_interactables.update_room_acoustics(vis)
	if _window_lighting:
		_window_lighting.call("set_visible_rooms", vis)


func _spawn_shelf_books(house: Node3D) -> void:
	if not SHELF_BOOKS_SCENE or not FileAccess.file_exists(SHELF_BOOKS_JSON):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SHELF_BOOKS_JSON))
	if not (data is Dictionary):
		return

	for hide_nm in data.get("hidden_nodes", []):
		for n in house.find_children(str(hide_nm), "", true, false):
			if n is Node3D:
				(n as Node3D).visible = false

	var tmp_pack := SHELF_BOOKS_SCENE.instantiate() as Node3D
	var mesh_map := {}
	for c in tmp_pack.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh:
			mesh_map[c.name] = (c as MeshInstance3D).mesh
	tmp_pack.queue_free()

	for part_nm in data.get("static_parts", []):
		var pname := str(part_nm)
		if mesh_map.has(pname):
			var mi := MeshInstance3D.new()
			mi.name = pname
			mi.mesh = mesh_map[pname] as Mesh
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var parent_room := (_room_nodes.get("bedroom") as Node3D) if _room_nodes.get("bedroom") else self
			parent_room.add_child(mi)

	var bmesh_name := str(data.get("blanket_mesh", ""))
	if not bmesh_name.is_empty() and mesh_map.has(bmesh_name):
		_blanket = BlanketProp.new()
		_blanket.name = bmesh_name
		_blanket.setup(BlanketProp.make_sheet(mesh_map[bmesh_name] as Mesh), "bedroom")
		add_child(_blanket)

	var apps := AppCatalog.get_apps()
	var room_order := {"main": [], "bedroom": [], "kitchen": [], "bathroom": []}

	for b in data.get("books", []):
		var mname := str(b["mesh"])
		if not mesh_map.has(mname):
			continue
		var p: Array = b["pos"]
		var s: Array = b["size"]
		var q_rot := Quaternion.IDENTITY
		if b.has("quat"):
			var qa: Array = b["quat"]
			q_rot = Quaternion(float(qa[0]), float(qa[1]), float(qa[2]), float(qa[3]))
		elif b.has("rot_y"):
			q_rot = Quaternion(Vector3.UP, float(b["rot_y"]))
		var prop := BookProp.new()
		prop.name = mname
		var lbl := str(b.get("label", "Book"))
		var rname := str(b["room"])
		prop.setup(
			mesh_map[mname] as Mesh,
			Vector3(float(s[0]), float(s[1]), float(s[2])),
			rname,
			Vector3(float(p[0]), float(p[1]), float(p[2])),
			q_rot,
			lbl
		)
		prop.picked_up.connect(_on_book_picked_up)
		add_child(prop)
		_books.append(prop)
		if lbl == "Book" and room_order.has(rname):
			room_order[rname].append(prop)

	if not apps.is_empty():
		var ordered_books := []
		for rkey in ["main", "bedroom", "kitchen", "bathroom"]:
			ordered_books.append_array(room_order[rkey])
		for idx in range(ordered_books.size()):
			(ordered_books[idx] as BookProp).set_app_data(apps[idx % apps.size()])


func _on_book_picked_up(picked: BookProp) -> void:
	# Wake any stacked prop (e.g. Folder Box or upper horizontal book) so it settles instead of floating.
	var ppos := picked.position
	for b in _books:
		var other := b as BookProp
		if not other or other == picked or not other.freeze or other.is_held():
			continue
		if other.current_room != picked.current_room:
			continue
		var dy := other.position.y - ppos.y
		if dy > 0.01 and dy < 0.42 and absf(other.position.x - ppos.x) < 0.24 and absf(other.position.z - ppos.z) < 0.24:
			other.wake_gravity()


func _build_player() -> void:
	var player := CharacterBody3D.new()
	player.position = Vector3(-0.5, 0.875, 2.55)
	player.set_script(load("res://scripts/player.gd"))

	var shape := CapsuleShape3D.new()
	shape.radius = 0.26
	shape.height = 1.75
	var col := CollisionShape3D.new()
	col.shape = shape
	player.add_child(col)

	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.position = Vector3(0.0, 0.78, -0.14)
	cam.fov = 75.0
	cam.near = 0.03
	cam.current = true
	if RenderingServer.get_rendering_device() != null:
		var comp := Compositor.new()
		_motion_blur_ref = MOTION_BLUR_SCRIPT.new()
		comp.compositor_effects = [_motion_blur_ref]
		cam.compositor = comp
	player.add_child(cam)
	_player_ref = player

	var ray := RayCast3D.new()
	ray.name = "RayCast3D"
	ray.target_position = Vector3(0, 0, -2.6)
	ray.collision_mask = 3
	ray.enabled = true
	cam.add_child(ray)

	add_child(player)


func _build_vr() -> void:
	add_child(VrBridge.new())   # F10: phone-in-a-VR-box mode


func _build_mita() -> void:
	var mita := CharacterBody3D.new()
	mita.name = "Mita"
	mita.set_script(load("res://scripts/mita.gd"))
	add_child(mita)
	_mita_ref = mita
	var live := MitaLive.new()
	add_child(live)
	live.setup(mita)   # voice + agent tools; stays silent unless a Gemini API key is configured


func _build_sun_flare() -> void:
	_sun_flare = SUN_FLARE_SCRIPT.new()
	_sun_flare.name = "SunFlare"
	add_child(_sun_flare)
	_sun_flare.call("setup", _sun_ref, _player_ref, _weather)


func _build_pause_menu() -> void:
	if SHOW_MITA:
		_mita_picker = MITA_PICKER_SCRIPT.new()
		_mita_picker.name = "MitaPicker"
		add_child(_mita_picker)
	var pm := PAUSE_MENU_SCRIPT.new()
	pm.name = "PauseMenu"
	add_child(pm)
	pm.call("setup", {
		"player": _player_ref,
		"env": _env_ref,
		"sun": _sun_ref,
		"weather": _weather,
		"electricity": _electricity,
		"motion_blur": _motion_blur_ref,
		"mita": _mita_ref,
		"mita_picker": _mita_picker,
		"ambient_players": _ambient_players,
	})
	_pause_menu = pm
