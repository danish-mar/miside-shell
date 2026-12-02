extends CharacterBody3D

const SPEED = 3.8
var mouse_sensitivity := 0.002
const STEP_INTERVAL = 0.44
const ARMS_SCENE := preload("res://assets/player_arms.glb")

const STEP_WOOD := [
	"res://assets/audio/step_wood_1.ogg",
	"res://assets/audio/step_wood_2.ogg",
	"res://assets/audio/step_wood_3.ogg",
	"res://assets/audio/step_wood_4.ogg",
	"res://assets/audio/step_wood_5.ogg",
]
const STEP_CARPET := [
	"res://assets/audio/step_carpet_1.ogg",
	"res://assets/audio/step_carpet_2.ogg",
	"res://assets/audio/step_carpet_3.ogg",
	"res://assets/audio/step_carpet_4.ogg",
	"res://assets/audio/step_carpet_5.ogg",
]

# XZ carpet bounds: [min_x, max_x, min_z, max_z]
const CARPET_RECTS := [
	[-2.50,  1.56, -3.02, -0.06], # HallCarpet
	[-1.35,  0.34,  3.37,  4.21], # HallwayCarpet
	[ 6.04,  9.25, -3.85, -0.35], # BedRoomCarpet
	[ 6.49,  8.58, -0.24,  1.85], # Bedroom round carpet
	[ 4.87,  5.85, -3.49, -2.83], # BedroomPCcarpet
	[-7.16, -5.56, -1.81, -0.88], # Kitchen CarpetStolve
	[11.88, 14.76, -0.35,  1.67], # BathroomCarpet
]

const RIGHT_ARM_BONES := [
	"Right shoulder", "Right arm", "Right elbow", "Right wrist",
	"Thumb0_R", "Thumb1_R", "Thumb2_R",
	"IndexFinger1_R", "IndexFinger2_R", "IndexFinger3_R",
	"MiddleFinger1_R", "MiddleFinger2_R", "MiddleFinger3_R",
	"RingFinger1_R", "RingFinger2_R", "RingFinger3_R",
	"LittleFinger1_R", "LittleFinger2_R", "LittleFinger3_R",
]

var camera: Camera3D
var interact_ray: RayCast3D
var prop_ray: RayCast3D
var _mouse_captured := false
var _ui_lock := false
var _hud_root: Control
var _prompt_label: Label
var _anim_player: AnimationPlayer
var _skel: Skeleton3D
var _step_audio: AudioStreamPlayer3D
var _step_timer := 0.15
var _wood_streams := []
var _carpet_streams := []
var _held_book: BookProp
var _held_blanket: BlanketProp
var _held_chair: ChairProp
var _held_small: SmallProp
var _held_remote: RemoteProp
var _chair_yaw := 0.0
var _remote_press_t := 0.0
var _seated_target: Node
var _lying := false
var _seat_stand_pos := Vector3.ZERO
var _last_prop_hit := Vector3.ZERO
var _weather_toast: Label
var _weather_toast_timer := 0.0
var _focused_screen: Node
var _app_fullscreen := false
var _fs_bg: ColorRect
var _fs_rect: TextureRect
var _fs_bar: Label
var _focus_bar: Label
var _prompt_icon: TextureRect
var _app_mouse_down := false
var _precision_mode := false
var _precision_ghost: MeshInstance3D
var _precision_mat: StandardMaterial3D
var _precision_yaw := 0.0
var _precision_upright := false

# Procedural IK-style right arm reach blend over Idle/Walk (matches Unity IK_HandTrigger)
var _reach_targets := {} # bone_idx -> Quaternion
var _hand_push_timer := 0.0
var _hand_weight := 0.0

func _ready() -> void:
	add_to_group("player")
	for child in get_children():
		if child is Camera3D:
			camera = child
			break
	if camera:
		for child in camera.get_children():
			if child is RayCast3D:
				interact_ray = child
				interact_ray.collision_mask = 1
				break
		prop_ray = RayCast3D.new()
		prop_ray.name = "PropRayCast3D"
		prop_ray.target_position = Vector3(0.0, 0.0, -2.8)
		prop_ray.collision_mask = 2
		prop_ray.enabled = true
		camera.add_child(prop_ray)
	_build_body()
	_build_audio()
	_build_hud()
	_capture_mouse()

func _build_body() -> void:
	if not ARMS_SCENE:
		return
	var body := ARMS_SCENE.instantiate() as Node3D
	body.name = "PlayerBody"
	body.position = Vector3(0.0, -0.875, 0.0)
	body.rotation.y = PI
	add_child(body)

	_skel = body.find_child("Skeleton3D", true, false) as Skeleton3D
	_anim_player = body.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim_player:
		for loop_name in ["Idle", "Walk"]:
			if _anim_player.has_animation(loop_name):
				_anim_player.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
		_cache_reach_pose()
		_anim_player.mixer_applied.connect(_apply_right_arm_overlay)
		_anim_player.play("Idle")

func _cache_reach_pose() -> void:
	if not _skel or not _anim_player or not _anim_player.has_animation("ReachOpen"):
		return
	var anim := _anim_player.get_animation("ReachOpen")
	var sample_t := 0.72
	for bone_name in RIGHT_ARM_BONES:
		var idx := _skel.find_bone(bone_name)
		if idx < 0:
			continue
		for ti in range(anim.get_track_count()):
			if anim.track_get_type(ti) != Animation.TYPE_ROTATION_3D:
				continue
			var path_str := String(anim.track_get_path(ti))
			if path_str.ends_with(":" + bone_name):
				_reach_targets[idx] = anim.rotation_track_interpolate(ti, sample_t)
				break

func _build_audio() -> void:
	_step_audio = AudioStreamPlayer3D.new()
	_step_audio.position = Vector3(0.0, -0.85, 0.0)
	_step_audio.volume_db = -8.0
	_step_audio.max_distance = 8.0
	add_child(_step_audio)
	for p in STEP_WOOD:
		var s := load(p) as AudioStream
		if s: _wood_streams.append(s)
	for p in STEP_CARPET:
		var s := load(p) as AudioStream
		if s: _carpet_streams.append(s)

func _exit_tree() -> void:
	if _step_audio:
		_step_audio.stop()
		_step_audio.stream = null
	_wood_streams.clear()
	_carpet_streams.clear()

func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root = center
	hud.add_child(center)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 6)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(vbox)

	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(5, 5)
	dot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	dot.color = Color(1.0, 0.92, 0.96, 0.9)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(dot)

	var prompt_row := HBoxContainer.new()
	prompt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	prompt_row.add_theme_constant_override("separation", 8)
	prompt_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(prompt_row)

	_prompt_icon = TextureRect.new()
	_prompt_icon.custom_minimum_size = Vector2(22, 22)
	_prompt_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_prompt_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_prompt_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_icon.visible = false
	prompt_row.add_child(_prompt_icon)

	_prompt_label = MisideTheme.style_label(Label.new(), 14, MisideTheme.TEXT_PRIMARY)
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_color_override("font_outline_color", Color(0.145, 0.024, 0.157, 0.95))
	_prompt_label.add_theme_constant_override("outline_size", 5)
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_label.visible = false
	prompt_row.add_child(_prompt_label)

	var bot := MarginContainer.new()
	bot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bot.add_theme_constant_override("margin_bottom", 14)
	bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(bot)

	_focus_bar = MisideTheme.style_label(Label.new(), 13, MisideTheme.TEXT_PRIMARY)
	_focus_bar.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_focus_bar.add_theme_color_override("font_outline_color", Color(0.145, 0.024, 0.157, 0.95))
	_focus_bar.add_theme_constant_override("outline_size", 5)
	_focus_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_focus_bar.visible = false
	bot.add_child(_focus_bar)

	var top_m := MarginContainer.new()
	top_m.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_m.add_theme_constant_override("margin_top", 18)
	top_m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(top_m)

	_weather_toast = MisideTheme.style_label(Label.new(), 15, MisideTheme.TEXT_PRIMARY)
	_weather_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_weather_toast.add_theme_color_override("font_outline_color", Color(0.145, 0.024, 0.157, 0.95))
	_weather_toast.add_theme_constant_override("outline_size", 5)
	_weather_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_weather_toast.visible = false
	top_m.add_child(_weather_toast)

	var fs_layer := CanvasLayer.new()
	fs_layer.layer = 15
	add_child(fs_layer)

	_fs_bg = ColorRect.new()
	_fs_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fs_bg.color = Color(0.05, 0.03, 0.07, 0.96)
	_fs_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fs_bg.visible = false
	fs_layer.add_child(_fs_bg)

	_fs_rect = TextureRect.new()
	_fs_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fs_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fs_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_fs_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_fs_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fs_rect.visible = false
	fs_layer.add_child(_fs_rect)

	var fs_bot := MarginContainer.new()
	fs_bot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	fs_bot.add_theme_constant_override("margin_bottom", 10)
	fs_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fs_layer.add_child(fs_bot)

	_fs_bar = MisideTheme.style_label(Label.new(), 13, MisideTheme.TEXT_PRIMARY)
	_fs_bar.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fs_bar.add_theme_color_override("font_outline_color", Color(0.145, 0.024, 0.157, 0.95))
	_fs_bar.add_theme_constant_override("outline_size", 5)
	_fs_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fs_bar.visible = false
	fs_bot.add_child(_fs_bar)

func set_ui_lock(locked: bool) -> void:
	if locked and _focused_screen:
		_unfocus_screen()
	_ui_lock = locked
	if _hud_root:
		_hud_root.visible = not locked
	if locked:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_mouse_captured = false
	else:
		_capture_mouse()


func _get_focused_session() -> AppSession:
	if _focused_screen and is_instance_valid(_focused_screen) and _focused_screen.has_method("get_app_session"):
		return _focused_screen.get_app_session() as AppSession
	return null


func _find_main_remote() -> RemoteProp:
	var par := get_parent()
	if par and par.get("_remote") is RemoteProp:
		return par.get("_remote") as RemoteProp
	return null


func _trigger_weather_cycle() -> void:
	var w := get_tree().get_first_node_in_group("weather")
	if w and w.has_method("cycle_weather"):
		var wname: String = w.call("cycle_weather")
		if _weather_toast and not wname.is_empty():
			_weather_toast.text = "Weather: %s" % wname
			_weather_toast.visible = true
			_weather_toast_timer = 2.4


func _try_open_or_focus_app() -> bool:
	if _held_chair and is_instance_valid(_held_chair):
		return false
	if _held_book and is_instance_valid(_held_book):
		if _held_book.is_app_book():
			return focus_screen_target(_held_book)
		return false
	var target := _get_interact_target()
	if target is BookProp:
		var tb := target as BookProp
		if tb.is_open():
			return focus_screen_target(tb)
		elif tb.is_app_book():
			pickup_book(tb)
			return focus_screen_target(tb)
	elif target is TvProp:
		return focus_screen_target(target)
	elif target is RemoteProp:
		var rm := target as RemoteProp
		if rm.target_tv:
			return focus_screen_target(rm.target_tv)
	return false


func focus_screen_target(target: Node) -> bool:
	if not target or not is_instance_valid(target) or not target.has_method("open_app"):
		return false
	if not target.open_app():
		return false
	_exit_precision_mode()
	_focused_screen = target
	_app_mouse_down = false
	if target is TvProp and (target as TvProp).uses_remote:
		var rm := _find_main_remote()
		if rm and not _held_book and not _held_small and not _held_chair:
			pickup_remote(rm)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_mouse_captured = false
	if _hud_root:
		_hud_root.visible = false
	var lbl := str(target.get("prop_label")) if target.get("prop_label") != null else "App"
	if _focus_bar:
		_focus_bar.text = "Focused: %s   |   [Shift+F] Fullscreen   [Esc] Walk   [Shift+Esc] App Esc   [Click Outside] Unfocus" % lbl
		_focus_bar.visible = not _app_fullscreen
	var sess := _get_focused_session()
	if sess:
		sess.focus_window()
	return true


func _set_app_fullscreen(on: bool) -> void:
	if on and (not _focused_screen or not is_instance_valid(_focused_screen)):
		return
	_app_fullscreen = on
	var sess := _get_focused_session()
	if on and sess and sess.texture:
		if _fs_bg: _fs_bg.visible = true
		if _fs_rect:
			_fs_rect.texture = sess.texture
			_fs_rect.visible = true
		var lbl := str(_focused_screen.get("prop_label")) if _focused_screen.get("prop_label") != null else "App"
		var view_kind := "TV" if _focused_screen is TvProp else "Book"
		if _fs_bar:
			_fs_bar.text = "Fullscreen: %s   |   [Shift+F] 3D %s View   [Esc] Exit to Room   [Shift+Esc] App Esc" % [lbl, view_kind]
			_fs_bar.visible = true
		if _focus_bar: _focus_bar.visible = false
	else:
		_app_fullscreen = false
		if _fs_bg: _fs_bg.visible = false
		if _fs_rect: _fs_rect.visible = false
		if _fs_bar: _fs_bar.visible = false
		if _focus_bar and _focused_screen and is_instance_valid(_focused_screen):
			_focus_bar.visible = true


func _toggle_window_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _toggle_fullscreen_app() -> void:
	if not _focused_screen or not is_instance_valid(_focused_screen):
		if _try_open_or_focus_app():
			_set_app_fullscreen(true)
		return
	_set_app_fullscreen(not _app_fullscreen)


func _fullscreen_pixel_from_mouse(mpos: Vector2) -> Dictionary:
	if not _fs_rect or not _fs_rect.visible:
		return {"hit": false}
	var sess := _get_focused_session()
	var sw := sess.width if sess else AppSession.WIDTH
	var sh := sess.height if sess else AppSession.HEIGHT
	var r := _fs_rect.get_rect()
	var tex_aspect := float(sw) / float(sh)
	var view_aspect := r.size.x / maxf(r.size.y, 1.0)
	var draw_size := r.size
	var draw_pos := r.position
	if view_aspect > tex_aspect:
		draw_size.x = r.size.y * tex_aspect
		draw_pos.x += (r.size.x - draw_size.x) * 0.5
	else:
		draw_size.y = r.size.x / tex_aspect
		draw_pos.y += (r.size.y - draw_size.y) * 0.5
	var rel := (mpos - draw_pos) / draw_size
	if rel.x < 0.0 or rel.x > 1.0 or rel.y < 0.0 or rel.y > 1.0:
		return {"hit": false}
	return {
		"hit": true,
		"x": clampi(int(rel.x * float(sw)), 0, sw - 1),
		"y": clampi(int(rel.y * float(sh)), 0, sh - 1),
	}


func _unfocus_screen() -> void:
	_set_app_fullscreen(false)
	var sess := _get_focused_session()
	if sess and _app_mouse_down:
		sess.send_button(1, false)
	_app_mouse_down = false
	_focused_screen = null
	if _focus_bar:
		_focus_bar.visible = false
	if _hud_root and not _ui_lock:
		_hud_root.visible = true
	if not _ui_lock:
		_capture_mouse()


func _pulse_held_remote() -> void:
	if _held_remote and is_instance_valid(_held_remote) and _focused_screen is TvProp and (_focused_screen as TvProp).uses_remote:
		_remote_press_t = 1.0
		_held_remote.pulse_ir()


func _handle_focused_app_input(event: InputEvent) -> void:
	var sess := _get_focused_session()
	if not sess or not _focused_screen or not is_instance_valid(_focused_screen) or not _focused_screen.is_open():
		_unfocus_screen()
		return
	if _app_fullscreen and _fs_rect and sess.texture and _fs_rect.texture != sess.texture:
		_fs_rect.texture = sess.texture

	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.keycode == KEY_F7 and Input.is_key_pressed(KEY_SHIFT):
			if kev.pressed and not kev.echo:
				_trigger_weather_cycle()
			get_viewport().set_input_as_handled()
			return
		if (kev.keycode == KEY_F and Input.is_key_pressed(KEY_SHIFT)) or kev.keycode == KEY_F11:
			if kev.pressed and not kev.echo:
				_toggle_fullscreen_app()
			get_viewport().set_input_as_handled()
			return
		if kev.keycode == KEY_ESCAPE and kev.pressed and not kev.echo and not Input.is_key_pressed(KEY_SHIFT):
			_unfocus_screen()
			get_viewport().set_input_as_handled()
			return
		if not kev.echo:
			sess.send_key_event(kev)
			if kev.pressed:
				_pulse_held_remote()
		get_viewport().set_input_as_handled()
		return

	if not camera:
		return
	var mpos := Vector2.ZERO
	if event is InputEventMouse:
		mpos = (event as InputEventMouse).position
	else:
		return

	var hit: Dictionary = _fullscreen_pixel_from_mouse(mpos) if _app_fullscreen else _focused_screen.screen_ray_to_pixel(camera.project_ray_origin(mpos), camera.project_ray_normal(mpos))
	if event is InputEventMouseMotion:
		if hit["hit"]:
			sess.send_motion(int(hit["x"]), int(hit["y"]))
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed and hit["hit"]:
				sess.send_motion(int(hit["x"]), int(hit["y"]))
				var wbtn := 4 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 5
				sess.send_button(wbtn, true)
				sess.send_button(wbtn, false)
				_pulse_held_remote()
			get_viewport().set_input_as_handled()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if hit["hit"]:
				sess.send_motion(int(hit["x"]), int(hit["y"]))
				sess.send_button(1, mb.pressed)
				_app_mouse_down = mb.pressed
				if mb.pressed:
					_pulse_held_remote()
			elif mb.pressed and not _app_fullscreen:
				_unfocus_screen()
			get_viewport().set_input_as_handled()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			if hit["hit"]:
				sess.send_motion(int(hit["x"]), int(hit["y"]))
				sess.send_button(3 if mb.button_index == MOUSE_BUTTON_RIGHT else 2, mb.pressed)
				if mb.pressed:
					_pulse_held_remote()
			get_viewport().set_input_as_handled()

func is_ui_locked() -> bool:
	return _ui_lock

func _capture_mouse() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_mouse_captured = true

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.alt_pressed and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER):
		_toggle_window_fullscreen()
		get_viewport().set_input_as_handled()
		return
	if _focused_screen and is_instance_valid(_focused_screen):
		_handle_focused_app_input(event)
		return
	if _ui_lock:
		return
	if event is InputEventMouseMotion and _mouse_captured and camera:
		rotate_y(-event.relative.x * mouse_sensitivity)
		camera.rotate_x(-event.relative.y * mouse_sensitivity)
		camera.rotation.x = clamp(camera.rotation.x, -PI * 0.42, PI * 0.42)

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _mouse_captured:
			_capture_mouse()
			return
		elif _held_chair and is_instance_valid(_held_chair):
			drop_held_chair()
			return
		elif not _precision_mode and _try_open_or_focus_app():
			return

	if _held_chair and is_instance_valid(_held_chair) and event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_chair_yaw += deg_to_rad(15.0)
			return
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_chair_yaw -= deg_to_rad(15.0)
			return

	if _precision_mode:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_precision_yaw += deg_to_rad(15.0)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_precision_yaw -= deg_to_rad(15.0)
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				_precision_upright = not _precision_upright
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
			_precision_upright = not _precision_upright

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F7 and Input.is_key_pressed(KEY_SHIFT):
			_trigger_weather_cycle()
			return
		if event.keycode == KEY_SPACE and _seated_target:
			stand_up()
			return
		if event.keycode == KEY_L and not _seated_target and not _ui_lock and _near_bed() != null:
			sit_on_target(_near_bed(), global_position)
			return
		if event.keycode == KEY_G:
			if _held_chair and is_instance_valid(_held_chair):
				drop_held_chair()
				return
			if _held_remote and is_instance_valid(_held_remote):
				drop_held_remote()
				return
			if _held_small and is_instance_valid(_held_small):
				drop_held_small()
				return
			var gt := _get_interact_target()
			if gt is ChairProp:
				pickup_chair(gt as ChairProp)
				return
		if event.keycode == KEY_F or event.keycode == KEY_F11:
			if Input.is_key_pressed(KEY_SHIFT) or event.keycode == KEY_F11:
				if _try_open_or_focus_app():
					_set_app_fullscreen(true)
					return
				if event.keycode == KEY_F11:
					_toggle_window_fullscreen()
					return
			elif not _precision_mode:
				var ft := _get_interact_target()
				if ft is SmallProp and not (ft as SmallProp).action_mode.is_empty():
					(ft as SmallProp).trigger_action()
					return
				if _try_open_or_focus_app():
					return
		elif event.keycode == KEY_C:
			if _held_book and is_instance_valid(_held_book) and _held_book.is_open():
				_held_book.close_app()
				return
			var ct := _get_interact_target()
			if not ct and _held_remote and is_instance_valid(_held_remote) and _held_remote.target_tv and _held_remote.target_tv.is_open():
				ct = _held_remote.target_tv
			if ct and (ct is BookProp or ct is TvProp) and ct.call("is_open"):
				ct.call("close_app")
				if ct is TvProp and (ct as TvProp).uses_remote and _held_remote and is_instance_valid(_held_remote):
					_held_remote.return_to_rest()
					_held_remote = null
				return

	if event.is_action_pressed("interact"):
		_try_interact()

func _physics_process(delta: float) -> void:
	if _weather_toast_timer > 0.0:
		_weather_toast_timer = maxf(_weather_toast_timer - delta, 0.0)
		if _weather_toast_timer <= 0.0 and _weather_toast:
			_weather_toast.visible = false
	if _remote_press_t > 0.0:
		_remote_press_t = maxf(_remote_press_t - delta * 6.5, 0.0)

	if _focused_screen and (not is_instance_valid(_focused_screen) or not _focused_screen.is_open()):
		_unfocus_screen()

	var moving := false
	if _seated_target and is_instance_valid(_seated_target):
		velocity = Vector3.ZERO
	else:
		if not is_on_floor():
			velocity.y -= 9.8 * delta
		var dir := Vector3.ZERO
		if not _ui_lock and not _focused_screen:
			var basis := global_transform.basis
			if Input.is_action_pressed("move_forward"): dir -= basis.z
			if Input.is_action_pressed("move_back"):    dir += basis.z
			if Input.is_action_pressed("move_left"):    dir -= basis.x
			if Input.is_action_pressed("move_right"):   dir += basis.x
			dir = dir.normalized()
		velocity.x = dir.x * SPEED
		velocity.z = dir.z * SPEED
		move_and_slide()
		moving = Vector2(velocity.x, velocity.z).length() > 0.4 and is_on_floor()

	_update_locomotion_anim(moving)
	_update_hand_blend(delta)
	_update_held_book(delta)
	_update_held_extras(delta)
	_update_footsteps(delta, moving)
	_update_prompt()

func _update_locomotion_anim(moving: bool) -> void:
	if not _anim_player:
		return
	var want := "Walk" if moving else "Idle"
	if _anim_player.current_animation != want:
		_anim_player.play(want, 0.2)

func _update_hand_blend(delta: float) -> void:
	var target_w := 0.0
	if _hand_push_timer > 0.0:
		_hand_push_timer = maxf(0.0, _hand_push_timer - delta)
		target_w = 1.0
	elif (_held_book and is_instance_valid(_held_book)) or (_held_blanket and is_instance_valid(_held_blanket) and _held_blanket.is_held()):
		target_w = 0.48
	var rate := 14.0 if target_w > _hand_weight else 8.0
	_hand_weight = lerpf(_hand_weight, target_w, 1.0 - exp(-rate * delta))

func _update_held_book(delta: float) -> void:
	if _held_blanket and is_instance_valid(_held_blanket) and _held_blanket.is_held() and camera:
		_held_blanket.update_grab_target(camera.global_transform * Vector3(0.24, -0.18, -0.58))
	if not _held_book or not is_instance_valid(_held_book) or not camera:
		_exit_precision_mode()
		return

	if Input.is_key_pressed(KEY_SHIFT) and not _ui_lock:
		if not _precision_mode:
			_enter_precision_mode()
		_update_precision_ghost(delta)
		return
	elif _precision_mode:
		_exit_precision_mode()

	if _held_book == _focused_screen and _focused_screen.is_open():
		var f_xf := camera.global_transform * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, -0.015, -0.44))
		var fk := 1.0 - exp(-20.0 * delta)
		_held_book.global_transform = _held_book.global_transform.interpolate_with(f_xf, fk)
		return

	if _held_book.is_open():
		var open_xf := camera.global_transform * Transform3D(Basis.from_euler(Vector3(0.65, -0.22, 0.0)), Vector3(0.24, -0.20, -0.48))
		var ok := 1.0 - exp(-22.0 * delta)
		_held_book.global_transform = _held_book.global_transform.interpolate_with(open_xf, ok)
		return

	var local_b := Basis.from_euler(Vector3(0.36, 0.34, -0.14)) * _held_book.get_flat_basis(0.0)
	var hand_pos := Vector3(0.26, -0.18, -0.56) if _held_book.is_pillow() else Vector3(0.24, -0.09, -0.44)
	var target_xf := camera.global_transform * Transform3D(local_b, hand_pos)
	var k := 1.0 - exp(-22.0 * delta)
	_held_book.global_transform = _held_book.global_transform.interpolate_with(target_xf, k)

func pickup_book(book: BookProp) -> void:
	if not book:
		return
	_exit_precision_mode()
	if _held_blanket and is_instance_valid(_held_blanket) and _held_blanket.is_held():
		_held_blanket.release()
		_held_blanket = null
	if _held_book and is_instance_valid(_held_book) and _held_book != book:
		drop_held_book()
	_held_book = book
	_held_book.set_held(true)
	trigger_hand_push(0.32)

func toggle_blanket(blanket: BlanketProp, hit_pt: Vector3) -> void:
	if not blanket:
		return
	if _held_blanket and is_instance_valid(_held_blanket) and _held_blanket.is_held():
		_held_blanket.release()
		_held_blanket = null
		trigger_hand_push(0.25)
		return
	if _held_book and is_instance_valid(_held_book):
		drop_held_book()
	_held_blanket = blanket
	_held_blanket.grab(hit_pt)
	trigger_hand_push(0.35)

func _is_shelf_bay(hp: Vector3) -> bool:
	var in_main_scaff := hp.x >= 2.80 and hp.x <= 4.00 and hp.z >= -4.02 and hp.z <= -2.82 and hp.y >= 0.68 and hp.y <= 2.45
	var in_bed_1 := hp.x >= 4.22 and hp.x <= 4.70 and hp.z >= -3.82 and hp.z <= -2.80 and hp.y >= 1.20 and hp.y <= 2.18
	var in_bed_2 := hp.x >= 4.22 and hp.x <= 4.70 and hp.z >= 1.48 and hp.z <= 2.48 and hp.y >= 1.20 and hp.y <= 2.18
	var in_kit_1 := hp.x >= -10.35 and hp.x <= -10.05 and hp.z >= 1.10 and hp.z <= 1.82 and hp.y >= 1.70 and hp.y <= 2.15
	var in_kit_2 := hp.x >= -6.56 and hp.x <= -5.94 and hp.z >= 5.68 and hp.z <= 6.06 and hp.y >= 1.54 and hp.y <= 2.35
	var in_tv_wall := hp.x >= -1.45 and hp.x <= 0.45 and hp.z >= -4.28 and hp.z <= -3.90 and hp.y >= 1.78 and hp.y <= 2.25
	return in_main_scaff or in_bed_1 or in_bed_2 or in_kit_1 or in_kit_2 or in_tv_wall

func _has_shelf_headroom(hp: Vector3, need_h: float) -> bool:
	var space := get_world_3d().direct_space_state
	if not space:
		return true
	var q := PhysicsRayQueryParameters3D.create(hp + Vector3(0.0, 0.04, 0.0), hp + Vector3(0.0, need_h + 0.04, 0.0), 8)
	return space.intersect_ray(q).is_empty()

func _probe_shelf_plank_below(hit_pt: Vector3, hit_n: Vector3) -> Dictionary:
	var space := get_world_3d().direct_space_state
	if not space or not _is_shelf_bay(hit_pt):
		return {}
	var horiz_n := Vector3(hit_n.x, 0.0, hit_n.z)
	var step := horiz_n.normalized() * 0.08 if horiz_n.length() > 0.1 else Vector3.ZERO
	var probe := hit_pt + step + Vector3(0.0, 0.02, 0.0)
	var q := PhysicsRayQueryParameters3D.create(probe, probe - Vector3(0.0, 0.60, 0.0), 8)
	var res := space.intersect_ray(q)
	if not res.is_empty() and res["normal"].y > 0.7 and _is_shelf_bay(res["position"]):
		return res
	return {}

# Shelves above eye level (and the ones inside cupboards/fridge) are never hit by the main ray: it flies over
# them to the back wall. Walk along the view ray and look straight down for the first shelf top.
func _probe_small_surface(space: PhysicsDirectSpaceState3D, cam_pos: Vector3, cam_fwd: Vector3) -> Dictionary:
	var wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(cam_pos, cam_pos + cam_fwd * 2.2, 1 | 8))
	var reach: float = cam_pos.distance_to(wall["position"]) - 0.04 if not wall.is_empty() else 2.2
	var d := 0.35
	while d <= reach:
		var p := cam_pos + cam_fwd * d
		var res := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p - Vector3(0.0, 0.32, 0.0), 1 | 8))
		if not res.is_empty() and (res["normal"] as Vector3).y > 0.85:
			return res
		d += 0.07
	return {}


# Explicit shelf tops (fridge etc.): first one the view ray crosses coming down from above, only while its door is open.
func _registered_surface(cam_pos: Vector3, cam_fwd: Vector3) -> Dictionary:
	var best := {}
	var best_t := 3.0
	for n in get_tree().get_nodes_in_group("place_surfaces"):
		var y: float = n.get_meta("y")
		if cam_fwd.y > -0.02 or cam_pos.y <= y:
			continue
		var gate_name: String = n.get_meta("gate", "")
		if gate_name != "":
			var g := get_tree().root.find_child(gate_name, true, false)
			if not g or g.get("is_open") != true:
				continue
		var t := (y - cam_pos.y) / cam_fwd.y
		if t < 0.25 or t >= best_t:
			continue
		var p := cam_pos + cam_fwd * t
		if p.x >= float(n.get_meta("x0")) and p.x <= float(n.get_meta("x1")) and p.z >= float(n.get_meta("z0")) and p.z <= float(n.get_meta("z1")):
			best_t = t
			best = {"position": p}
	return best


func _get_surface_hit() -> Dictionary:
	var best_pt := Vector3.ZERO
	var best_n := Vector3.ZERO
	var best_dist := 999.0
	var found := false
	var space := get_world_3d().direct_space_state
	var cam_xf := camera.global_transform if camera else global_transform
	var cam_pos := cam_xf.origin
	var cam_fwd := -cam_xf.basis.z.normalized()

	if space:
		var s_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(cam_pos, cam_pos + cam_fwd * 2.5, 8))
		if not s_hit.is_empty():
			var p1: Vector3 = s_hit["position"]
			var n1: Vector3 = s_hit["normal"]
			var d1 := cam_pos.distance_to(p1)
			if d1 <= 2.4:
				if n1.y > 0.45:
					best_pt = p1; best_n = n1; best_dist = d1; found = true
				else:
					var plank := _probe_shelf_plank_below(p1, n1)
					if not plank.is_empty():
						best_pt = plank["position"]; best_n = plank["normal"]; best_dist = d1; found = true

	if prop_ray and prop_ray.is_colliding():
		var col := prop_ray.get_collider()
		if col is BookProp and not (col as BookProp).is_held():
			var p2 := prop_ray.get_collision_point()
			var n2 := prop_ray.get_collision_normal()
			var d2 := cam_pos.distance_to(p2)
			if d2 <= 2.4:
				if n2.y > 0.45 and (not found or p2.y >= best_pt.y - 0.01):
					best_pt = p2; best_n = n2; best_dist = d2; found = true
				elif not found or d2 < best_dist - 0.05:
					var plank2 := _probe_shelf_plank_below(p2, n2)
					if not plank2.is_empty():
						best_pt = plank2["position"]; best_n = plank2["normal"]; best_dist = d2; found = true

	if _held_small and is_instance_valid(_held_small):
		var reg := _registered_surface(cam_pos, cam_fwd)
		if not reg.is_empty():
			return {"hit": true, "pos": reg["position"], "normal": Vector3.UP, "dist": cam_pos.distance_to(reg["position"])}
	if not found and _held_small and is_instance_valid(_held_small) and space:
		var sp := _probe_small_surface(space, cam_pos, cam_fwd)
		if not sp.is_empty():
			best_pt = sp["position"]; best_n = sp["normal"]; best_dist = cam_pos.distance_to(best_pt); found = true

	return {"hit": found, "pos": best_pt, "normal": best_n, "dist": best_dist}

func _find_shelf_slot(book: BookProp, xf: Transform3D, plank_y: float, half_h: float) -> Dictionary:
	var space := get_world_3d().direct_space_state
	if not space or not book.box_shape:
		return {"ok": true, "xform": xf}
	var prm := PhysicsShapeQueryParameters3D.new()
	prm.shape = book.box_shape
	prm.collision_mask = 10 # Books (2) + PropSurfaces (8)
	prm.exclude = [book.get_rid()]
	var side := global_transform.basis.x.normalized()
	var front := global_transform.basis.z.normalized()
	var slot_offsets: Array[float] = [0.0]
	for step in range(1, 17):
		var d := float(step) * 0.03
		slot_offsets.append(d)
		slot_offsets.append(-d)
	for f_off: float in [0.0, 0.05, 0.10, -0.04, 0.14]:
		var row_center: Vector3 = xf.origin + front * f_off
		for s_off: float in slot_offsets:
			var cand: Vector3 = row_center + side * s_off
			if absf(s_off) > 0.02:
				var wall_q := PhysicsRayQueryParameters3D.create(row_center, cand, 8)
				if not space.intersect_ray(wall_q).is_empty():
					continue
			var floor_q := PhysicsRayQueryParameters3D.create(cand, Vector3(cand.x, plank_y - 0.08, cand.z), 8)
			var f_hit := space.intersect_ray(floor_q)
			if f_hit.is_empty() or absf(f_hit["position"].y - plank_y) > 0.045:
				continue
			var cur := Transform3D(xf.basis, Vector3(cand.x, f_hit["position"].y + half_h + 0.005, cand.z))
			prm.transform = cur
			if space.intersect_shape(prm, 1).is_empty():
				return {"ok": true, "xform": cur}
	return {"ok": false, "xform": xf}

func _resolve_place_overlap(book: BookProp, xf: Transform3D, max_steps: int = 14, allow_cam_fallback: bool = true) -> Transform3D:
	var space := get_world_3d().direct_space_state
	if not space or not book.box_shape:
		return xf
	var prm := PhysicsShapeQueryParameters3D.new()
	prm.shape = book.box_shape
	prm.collision_mask = 10 # Books (2) + PropSurfaces (8)
	prm.exclude = [book.get_rid()]
	var cur := xf
	for _i in range(max_steps):
		prm.transform = cur
		if space.intersect_shape(prm, 1).is_empty():
			return cur
		cur.origin.y += 0.025
	var side := global_transform.basis.x.normalized()
	var front := global_transform.basis.z.normalized()
	for f_off: float in [0.0, 0.08, -0.08, 0.16]:
		for s_off: float in [0.06, -0.06, 0.12, -0.12, 0.20, -0.20, 0.30, -0.30]:
			var cand_pos: Vector3 = xf.origin + side * s_off + front * f_off
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(xf.origin, cand_pos, 8)).is_empty():
				continue
			cur = Transform3D(xf.basis, cand_pos)
			prm.transform = cur
			if space.intersect_shape(prm, 1).is_empty():
				return cur
	if allow_cam_fallback:
		var cam_xf := camera.global_transform if camera else global_transform
		var safe_pos := cam_xf.origin - cam_xf.basis.z.normalized() * 0.45 + Vector3(0.0, -0.12, 0.0)
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(cam_xf.origin, safe_pos, 8)).is_empty():
			cur = Transform3D(xf.basis, safe_pos)
			prm.transform = cur
			if space.intersect_shape(prm, 1).is_empty():
				return cur
	return xf

func _enter_precision_mode() -> void:
	if _precision_mode or not _held_book or not is_instance_valid(_held_book):
		return
	_precision_mode = true
	_precision_yaw = 0.0
	_precision_upright = false
	_held_book.visible = false
	if not _precision_ghost:
		_precision_ghost = MeshInstance3D.new()
		_precision_ghost.name = "PrecisionGhost"
		_precision_ghost.top_level = true
		_precision_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_precision_ghost)
	_precision_ghost.mesh = _held_book.get_mesh()
	if not _precision_mat:
		_precision_mat = StandardMaterial3D.new()
		_precision_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_precision_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_precision_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_precision_mat.albedo_color = Color(0.22, 0.92, 0.85, 0.58)
	_precision_ghost.material_override = _precision_mat
	_precision_ghost.visible = true


func _exit_precision_mode() -> void:
	if not _precision_mode:
		return
	_precision_mode = false
	if _held_book and is_instance_valid(_held_book):
		_held_book.visible = true
	if _precision_ghost:
		_precision_ghost.visible = false


func _get_precision_hit() -> Dictionary:
	var space := get_world_3d().direct_space_state
	if not space or not camera:
		return {"hit": false}
	var cam_xf := camera.global_transform
	var cam_pos := cam_xf.origin
	var cam_fwd := -cam_xf.basis.z.normalized()
	var ex: Array[RID] = [get_rid()]
	if _held_book and is_instance_valid(_held_book):
		ex.append(_held_book.get_rid())
	var q := PhysicsRayQueryParameters3D.create(cam_pos, cam_pos + cam_fwd * 3.6, 10, ex)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		q.collision_mask = 1
		hit = space.intersect_ray(q)
	if hit.is_empty():
		return {"hit": false, "fallback_pos": cam_pos + cam_fwd * 0.72, "normal": Vector3.UP}
	var hp: Vector3 = hit["position"]
	var hn: Vector3 = hit["normal"]
	if hn.y <= 0.55:
		var plank := _probe_shelf_plank_below(hp, hn)
		if not plank.is_empty():
			hp = plank["position"]
			hn = plank["normal"]
	return {"hit": true, "pos": hp, "normal": hn}


func _resolve_exact_nudge(book: BookProp, xf: Transform3D) -> Transform3D:
	var space := get_world_3d().direct_space_state
	if not space or not book.box_shape:
		return xf
	var prm := PhysicsShapeQueryParameters3D.new()
	prm.shape = book.box_shape
	prm.collision_mask = 10
	prm.exclude = [book.get_rid()]
	var cur := xf
	for _step in range(3):
		prm.transform = cur
		var info := space.get_rest_info(prm)
		if info.is_empty():
			break
		var n: Vector3 = info["normal"]
		var pt: Vector3 = info["point"]
		var d := (cur.origin - pt).dot(n)
		# Tiny de-penetration only (up to 4 cm total) so item stays right at ghost
		if n.length_squared() > 0.5:
			var push := n * clampf(0.015, 0.005, 0.04)
			if d < 0.0:
				push = n * minf(absf(d) + 0.004, 0.04)
			cur.origin += push
	return cur


func _update_precision_ghost(_delta: float) -> void:
	if not _precision_ghost or not _held_book or not is_instance_valid(_held_book) or not camera:
		return
	var res := _get_precision_hit()
	var yaw := rotation.y + _precision_yaw
	if res["hit"]:
		var hp: Vector3 = res["pos"]
		var sn: Vector3 = res["normal"]
		var auto_stand := _is_shelf_bay(hp) and not _held_book.is_pillow() and _has_shelf_headroom(hp, _held_book.get_standing_half_height() * 2.0)
		var stand := auto_stand if not _precision_upright else (not auto_stand and not _held_book.is_pillow())
		var ghost_b: Basis
		if stand and sn.y > 0.55:
			ghost_b = _held_book.get_standing_basis(yaw)
		else:
			ghost_b = _held_book.get_flat_basis(yaw)
		var bs := _held_book.box_shape.size if _held_book.box_shape else _held_book.book_size
		var support_d := (absf(ghost_b.x.dot(sn)) * bs.x + absf(ghost_b.y.dot(sn)) * bs.y + absf(ghost_b.z.dot(sn)) * bs.z) * 0.5
		var target_pos := hp + sn * (support_d + 0.004)
		_precision_ghost.global_transform = Transform3D(ghost_b, target_pos)
	else:
		var fallback_b := _held_book.get_standing_basis(yaw) if _precision_upright else _held_book.get_flat_basis(yaw)
		_precision_ghost.global_transform = Transform3D(fallback_b, res["fallback_pos"])
	_precision_ghost.visible = true

	if _precision_mat and _held_book.box_shape:
		var space := get_world_3d().direct_space_state
		var blocked := false
		if space:
			var prm := PhysicsShapeQueryParameters3D.new()
			prm.shape = _held_book.box_shape
			prm.collision_mask = 10
			prm.exclude = [_held_book.get_rid()]
			prm.transform = _precision_ghost.global_transform
			blocked = not space.intersect_shape(prm, 1).is_empty()
		_precision_mat.albedo_color = Color(1.0, 0.30, 0.38, 0.62) if blocked else Color(0.22, 0.92, 0.85, 0.58)


func _precision_place() -> void:
	if not _held_book or not is_instance_valid(_held_book):
		return
	if not _precision_mode:
		_enter_precision_mode()
	_update_precision_ghost(0.0)
	var book := _held_book
	_held_book = null
	_precision_mode = false
	if _precision_ghost:
		_precision_ghost.visible = false
	book.visible = true

	var place_xf := _precision_ghost.global_transform if _precision_ghost else book.global_transform
	place_xf = _resolve_exact_nudge(book, place_xf)
	place_xf.origin.y = maxf(place_xf.origin.y, book.get_flat_half_height() + 0.004)

	var px := place_xf.origin.x
	var room := "main"
	if px < -5.15: room = "kitchen"
	elif px < 4.15: room = "main"
	elif px < 11.15: room = "bedroom"
	else: room = "bathroom"

	book.drop_at(place_xf, Vector3(0.0, -0.02, 0.0), room)
	trigger_hand_push(0.28)


func drop_held_book() -> void:
	if not _held_book or not is_instance_valid(_held_book):
		_held_book = null
		return
	var book := _held_book
	_held_book = null
	var drop_xf := global_transform
	var throw_vel := Vector3.ZERO
	var cam_xf := camera.global_transform if camera else global_transform
	var fwd := -cam_xf.basis.z.normalized()
	var space := get_world_3d().direct_space_state

	var surf := _get_surface_hit()
	if surf["hit"]:
		var hp: Vector3 = surf["pos"]
		var stand_half := book.get_standing_half_height()
		var stand_h := stand_half * 2.0
		var on_shelf := _is_shelf_bay(hp) and not book.is_pillow() and not book.is_open()
		var placed := false
		if on_shelf:
			if _has_shelf_headroom(hp, stand_h):
				var stand_b := book.get_standing_basis(rotation.y)
				var cand_xf := Transform3D(stand_b, hp + Vector3(0.0, stand_half + 0.005, 0.0))
				var slot := _find_shelf_slot(book, cand_xf, hp.y, stand_half)
				if slot["ok"]:
					drop_xf = slot["xform"]
					throw_vel = Vector3(0.0, -0.02, 0.0)
					placed = true
			if not placed:
				var flat_half := book.get_flat_half_height()
				var flat_xf := Transform3D(book.get_flat_basis(rotation.y), hp + Vector3(0.0, flat_half + 0.005, 0.0))
				var flat_slot := _find_shelf_slot(book, flat_xf, hp.y, flat_half)
				if flat_slot["ok"]:
					drop_xf = flat_slot["xform"]
					throw_vel = Vector3(0.0, -0.04, 0.0)
					placed = true
		if not placed:
			var yaw_jit := 0.0 if book.is_open() else randf_range(-0.14, 0.14)
			var flat_b := book.get_flat_basis(rotation.y + yaw_jit)
			drop_xf = Transform3D(flat_b, hp + Vector3(0.0, book.get_flat_half_height() + 0.006, 0.0))
			drop_xf = _resolve_place_overlap(book, drop_xf, 5 if on_shelf else 14, not on_shelf)
			throw_vel = Vector3(0.0, -0.04 if on_shelf else -0.15, 0.0)
	else:
		var wall_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(cam_xf.origin, cam_xf.origin + fwd * 2.5, 8)) if space else {}
		if not wall_hit.is_empty():
			var dist := cam_xf.origin.distance_to(wall_hit["position"])
			var safe_d := maxf(0.08, minf(0.55, dist - 0.22))
			drop_xf = Transform3D(book.get_flat_basis(rotation.y + 0.3), cam_xf.origin + fwd * safe_d)
			drop_xf = _resolve_place_overlap(book, drop_xf, 14)
			throw_vel = fwd * 0.4 + Vector3(0.0, -0.25, 0.0)
		else:
			drop_xf = Transform3D(book.get_flat_basis(rotation.y + 0.3), cam_xf.origin + fwd * 0.55 + Vector3(0.0, -0.10, 0.0))
			drop_xf = _resolve_place_overlap(book, drop_xf, 14)
			throw_vel = fwd * 1.4 + Vector3(0.0, 0.20, 0.0)

	drop_xf.origin.y = maxf(drop_xf.origin.y, book.get_flat_half_height() + 0.005)

	var px := drop_xf.origin.x
	var room := "main"
	if px < -5.15: room = "kitchen"
	elif px < 4.15: room = "main"
	elif px < 11.15: room = "bedroom"
	else: room = "bathroom"

	book.drop_at(drop_xf, throw_vel, room)
	trigger_hand_push(0.28)

func get_held_book() -> BookProp:
	return _held_book

func _apply_right_arm_overlay() -> void:
	if not _skel or _hand_weight <= 0.005 or _reach_targets.is_empty():
		return
	for idx in _reach_targets:
		var cur_rot := _skel.get_bone_pose_rotation(idx)
		var target_rot: Quaternion = _reach_targets[idx]
		_skel.set_bone_pose_rotation(idx, cur_rot.slerp(target_rot, _hand_weight))

func trigger_hand_push(duration := 0.5) -> void:
	_hand_push_timer = maxf(_hand_push_timer, duration)

func _update_footsteps(delta: float, moving: bool) -> void:
	if not moving:
		_step_timer = 0.08
		return
	_step_timer -= delta
	if _step_timer <= 0.0:
		_step_timer = STEP_INTERVAL
		_play_footstep()

func _is_on_carpet() -> bool:
	var px := global_position.x
	var pz := global_position.z
	for r in CARPET_RECTS:
		if px >= r[0] and px <= r[1] and pz >= r[2] and pz <= r[3]:
			return true
	return false

func _play_footstep() -> void:
	if not _step_audio:
		return
	var on_carpet := _is_on_carpet()
	var pool := _carpet_streams if on_carpet else _wood_streams
	if pool.is_empty():
		return
	var stream := pool[randi() % pool.size()] as AudioStream
	if stream:
		_step_audio.stream = stream
		_step_audio.volume_db = -10.0 if on_carpet else -7.5
		_step_audio.pitch_scale = randf_range(0.93, 1.07)
		_step_audio.play()

func _room_for_x(px: float) -> String:
	if px < -5.15: return "kitchen"
	if px < 4.15: return "main"
	if px < 11.15: return "bedroom"
	return "bathroom"


func _get_last_prop_hit_point() -> Vector3:
	return _last_prop_hit


func _set_player_col_disabled(dis: bool) -> void:
	for c in get_children():
		if c is CollisionShape3D:
			(c as CollisionShape3D).disabled = dis


func _near_bed() -> Node:
	for sp in get_tree().get_nodes_in_group("seats"):
		if str(sp.get("prop_label")) == "Bed" and bool(sp.call("covers", global_position, 1.0)):
			return sp
	return null


func sit_on_target(target: Node, hit_pos := Vector3.ZERO) -> void:
	if not target or not is_instance_valid(target) or not target.has_method("get_seat_pose"):
		return
	if _held_chair and is_instance_valid(_held_chair):
		drop_held_chair()
	var pose: Dictionary = target.get_seat_pose(hit_pos)
	var spos: Vector3 = pose["seat_pos"]
	var fwd: Vector3 = pose["forward"]
	_seat_stand_pos = pose["stand_pos"]
	_seated_target = target
	_set_player_col_disabled(true)
	velocity = Vector3.ZERO
	_lying = bool(pose.get("lie", false))
	if _lying:
		# on your back, head toward the headboard, looking at the ceiling
		global_position = Vector3(spos.x - fwd.x * 0.55, spos.y + 0.28 - 0.78, spos.z - fwd.z * 0.55)
	else:
		global_position = Vector3(spos.x, spos.y + 0.62 - 0.78, spos.z)
	if fwd.length() > 0.05:
		rotation.y = atan2(-fwd.x, -fwd.z)
	if camera:
		camera.rotation.x = 0.9 if _lying else clampf(camera.rotation.x, -0.35, 0.35)
	trigger_hand_push(0.25)


func stand_up() -> void:
	if not _seated_target:
		return
	var target := _seated_target
	_seated_target = null
	if _lying:
		_lying = false
		if camera:
			camera.rotation.x = 0.0
	var space := get_world_3d().direct_space_state
	var dest := Vector3(_seat_stand_pos.x, 0.875, _seat_stand_pos.z)
	if space and is_instance_valid(target):
		var cands := [
			dest,
			global_position + Vector3.FORWARD * 0.65,
			global_position + Vector3.RIGHT * 0.65,
			global_position + Vector3.LEFT * 0.65,
			global_position + Vector3.BACK * 0.65,
		]
		for cand in cands:
			var p: Vector3 = Vector3(cand.x, 0.875, cand.z)
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3(0.0, 0.4, 0.0), 1)).is_empty():
				dest = p
				break
	global_position = dest
	_set_player_col_disabled(false)
	trigger_hand_push(0.22)


func _clear_hands_for_pickup() -> void:
	_exit_precision_mode()
	if _held_blanket and is_instance_valid(_held_blanket) and _held_blanket.is_held():
		_held_blanket.release()
		_held_blanket = null
	if _held_book and is_instance_valid(_held_book):
		drop_held_book()
	if _held_small and is_instance_valid(_held_small):
		drop_held_small()
	if _held_chair and is_instance_valid(_held_chair):
		drop_held_chair()


func pickup_chair(chair: ChairProp) -> void:
	if not chair:
		return
	if _seated_target == chair:
		stand_up()
	_clear_hands_for_pickup()
	if _held_remote and is_instance_valid(_held_remote):
		drop_held_remote()
	_held_chair = chair
	_chair_yaw = chair.rotation.y - rotation.y
	chair.set_held(true)
	trigger_hand_push(0.35)


func drop_held_chair() -> void:
	if not _held_chair or not is_instance_valid(_held_chair):
		_held_chair = null
		return
	var chair := _held_chair
	_held_chair = null
	var place_pos := chair.global_position
	var cam_xf := camera.global_transform if camera else global_transform
	var fwd := -cam_xf.basis.z.normalized()
	var space := get_world_3d().direct_space_state
	if space:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(cam_xf.origin, cam_xf.origin + fwd * 3.0, 1 | 8))
		if not hit.is_empty() and (hit["normal"] as Vector3).y > 0.6:
			place_pos = hit["position"]
		else:
			var flat_fwd := Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z).normalized()
			var down_org := global_position + flat_fwd * 0.95 + Vector3(0.0, 0.5, 0.0)
			var fhit := space.intersect_ray(PhysicsRayQueryParameters3D.create(down_org, down_org - Vector3(0.0, 1.8, 0.0), 1 | 8))
			place_pos = fhit["position"] if not fhit.is_empty() else Vector3(down_org.x, 0.0, down_org.z)
	var xf := Transform3D(Basis(Vector3.UP, rotation.y + _chair_yaw), Vector3(place_pos.x, maxf(place_pos.y, 0.002), place_pos.z))
	chair.drop_at(xf, _room_for_x(xf.origin.x))
	trigger_hand_push(0.30)


func pickup_small_prop(prop: SmallProp) -> void:
	if not prop:
		return
	_clear_hands_for_pickup()
	if _held_remote and is_instance_valid(_held_remote):
		drop_held_remote()
	_held_small = prop
	prop.set_held(true)
	trigger_hand_push(0.30)


func drop_held_small() -> void:
	if not _held_small or not is_instance_valid(_held_small):
		_held_small = null
		return
	var prop := _held_small
	var surf := _get_surface_hit()   # while still held: shelf surfaces only apply to a held item
	_held_small = null
	var drop_xf := Transform3D(Basis(Vector3.UP, rotation.y), global_position - global_transform.basis.z * 0.65)
	var vel := Vector3.ZERO
	if surf["hit"]:
		var hp: Vector3 = surf["pos"]
		drop_xf = Transform3D(Basis(Vector3.UP, rotation.y), hp + Vector3(0.0, prop.get_flat_half_height() + 0.005, 0.0))
		vel = Vector3(0.0, -0.06, 0.0)
	else:
		vel = Vector3(0.0, -0.20, 0.0)
	prop.drop_at(drop_xf, vel, _room_for_x(drop_xf.origin.x))
	trigger_hand_push(0.26)


func pickup_remote(rm: RemoteProp) -> void:
	if not rm or rm == _held_remote:
		return
	_clear_hands_for_pickup()
	_held_remote = rm
	rm.set_held(true)
	trigger_hand_push(0.28)


func drop_held_remote() -> void:
	if not _held_remote or not is_instance_valid(_held_remote):
		_held_remote = null
		return
	var rm := _held_remote
	_held_remote = null
	var surf := _get_surface_hit()
	if surf["hit"]:
		var hp: Vector3 = surf["pos"]
		rm.drop_at(Transform3D(Basis(Vector3.UP, rotation.y), hp + Vector3(0.0, 0.025, 0.0)), Vector3(0.0, -0.05, 0.0))
	else:
		rm.return_to_rest()
	trigger_hand_push(0.22)


func _update_held_extras(delta: float) -> void:
	if not camera:
		return
	var k := 1.0 - exp(-22.0 * delta)
	if _held_chair and is_instance_valid(_held_chair):
		var cam_fwd := -camera.global_transform.basis.z
		cam_fwd.y = 0.0
		cam_fwd = cam_fwd.normalized() if cam_fwd.length() > 0.05 else -global_transform.basis.z
		var target_pos := Vector3(global_position.x, 0.14, global_position.z) + cam_fwd * 0.95
		var xf := Transform3D(Basis(Vector3.UP, rotation.y + _chair_yaw), target_pos)
		_held_chair.global_transform = _held_chair.global_transform.interpolate_with(xf, k)
	if _held_small and is_instance_valid(_held_small):
		var xf_s := camera.global_transform * Transform3D(Basis.from_euler(Vector3(0.18, 0.30, -0.08)), Vector3(0.24, -0.14, -0.45))
		_held_small.global_transform = _held_small.global_transform.interpolate_with(xf_s, k)
	if _held_remote and is_instance_valid(_held_remote):
		var aim_pitch := -0.06 - _remote_press_t * 0.14
		var aim_off := Vector3(0.23, -0.17 - _remote_press_t * 0.012, -0.37)
		var xf_r := camera.global_transform * Transform3D(Basis.from_euler(Vector3(aim_pitch, 0.10, -0.06)), aim_off)
		_held_remote.global_transform = _held_remote.global_transform.interpolate_with(xf_r, k)


func _find_interact_owner(collider: Object) -> Node:
	var node := collider as Node
	while node and not node.has_method("interact"):
		node = node.get_parent()
	return node

# True when a closed hinged door (fridge, cupboards...) stands between the camera and this point.
func _door_blocks_view(point: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	if not space or not camera:
		return false
	var org := camera.global_position
	var q := PhysicsRayQueryParameters3D.create(org, point, 1)
	var h := space.intersect_ray(q)
	if h.is_empty():
		return false
	var door := _find_interact_owner(h["collider"])
	return door != null and door.get("is_open") == false and org.distance_to(h["position"]) < org.distance_to(point) - 0.03


func _get_interact_target() -> Node:
	if _held_chair and is_instance_valid(_held_chair):
		return null
	var wall_dist := 999.0
	if interact_ray and interact_ray.is_colliding():
		wall_dist = camera.global_position.distance_to(interact_ray.get_collision_point())
	if prop_ray and prop_ray.is_colliding():
		var prop_dist := camera.global_position.distance_to(prop_ray.get_collision_point())
		if prop_dist <= wall_dist + 0.55:
			var hit_pt := prop_ray.get_collision_point()
			_last_prop_hit = hit_pt
			var owner := _find_interact_owner(prop_ray.get_collider())
			if owner is SmallProp and _door_blocks_view(hit_pt):
				owner = null   # behind a closed fridge/cupboard door
			if owner and _held_small and owner.has_method("get_prompt") and owner.get("is_open") == true:
				owner = null   # open cupboard/fridge door: you are reaching past it to place something
			if owner:
				if owner is BlanketProp and not _held_book and not _held_small:
					(owner as BlanketProp).set_hit_hint(hit_pt)
					return owner
				var accepts_held: bool = _held_small != null and owner.has_method("accepts_item") and owner.call("accepts_item", _held_small)
				if accepts_held or not ((_held_book or _held_small) and (owner is BookProp or owner is BlanketProp or owner is SmallProp or owner is ChairProp or owner is SeatProp or owner is RemoteProp or (owner is DrawerProp and (owner as DrawerProp).is_open))):
					if owner != _seated_target:
						return owner
	if interact_ray and interact_ray.is_colliding():
		var wowner := _find_interact_owner(interact_ray.get_collider())
		if wowner and _held_small and wowner.has_method("get_prompt") and wowner.get("is_open") == true:
			wowner = null
		if wowner != _seated_target:
			return wowner
	if camera and not _held_book and not _held_small:
		var space := get_world_3d().direct_space_state
		if space:
			var r_org := camera.global_position
			var r_end := r_org - camera.global_transform.basis.z * 3.8
			var tv_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(r_org, r_end, 1 | 8))
			if not tv_hit.is_empty():
				var tv_owner := _find_interact_owner(tv_hit["collider"])
				if tv_owner is TvProp:
					return tv_owner
	return null

func _update_prompt() -> void:
	if not _prompt_label:
		return
	var icon_tex: Texture2D = null
	if _held_blanket and is_instance_valid(_held_blanket) and _held_blanket.is_held():
		_prompt_label.text = "[E] Release Blanket"
		_prompt_label.visible = true
	elif _held_chair and is_instance_valid(_held_chair):
		_prompt_label.text = "[E / LMB / G] Place %s   [Wheel] Rotate" % _held_chair.prop_label
		_prompt_label.visible = true
	elif _precision_mode and _held_book and is_instance_valid(_held_book):
		_prompt_label.text = "[E] Precise Place  [Wheel] Rotate  [R] Flip"
		_prompt_label.visible = true
		icon_tex = _held_book.get_app_icon()
	else:
		var target := _get_interact_target()
		if target and target.has_method("get_prompt"):
			var txt: String = target.get_prompt()
			if _seated_target and not txt.is_empty():
				txt += "   |   [Space] Stand Up"
			_prompt_label.text = txt
			_prompt_label.visible = not txt.is_empty()
			if target is BookProp or target is TvProp:
				icon_tex = target.call("get_app_icon") as Texture2D
		elif _held_book and is_instance_valid(_held_book):
			icon_tex = _held_book.get_app_icon()
			var act_hint := ""
			if _held_book.is_open():
				act_hint = "  [LMB/F] Focus  [C] Close"
			elif _held_book.is_app_book():
				act_hint = "  [LMB/F] Open"
			var surf := _get_surface_hit()
			if surf["hit"]:
				if _is_shelf_bay(surf["pos"]) and not _held_book.is_pillow() and not _held_book.is_open():
					_prompt_label.text = "[E] Place on Shelf  [Shift] Precise%s" % act_hint
				else:
					_prompt_label.text = "[E] Place %s  [Shift] Precise%s" % [_held_book.prop_label, act_hint]
			else:
				_prompt_label.text = "[E] Drop %s%s" % [_held_book.prop_label, act_hint]
			_prompt_label.visible = true
		elif _held_small and is_instance_valid(_held_small):
			var s_surf := _get_surface_hit()
			_prompt_label.text = ("[E] Place %s" if s_surf["hit"] else "[E] Drop %s") % _held_small.prop_label
			_prompt_label.visible = true
		elif _seated_target and is_instance_valid(_seated_target):
			_prompt_label.text = "[Space / E] Stand Up"
			_prompt_label.visible = true
		elif _held_remote and is_instance_valid(_held_remote):
			_prompt_label.text = "[G] Put Down TV Remote"
			_prompt_label.visible = true
		elif _near_bed() != null and not _seated_target:
			_prompt_label.text = "[L] Lie on Bed"
			_prompt_label.visible = true
		else:
			_prompt_label.visible = false
	if _prompt_icon:
		_prompt_icon.texture = icon_tex
		_prompt_icon.visible = icon_tex != null and _prompt_label.visible

func _try_interact() -> void:
	if _held_blanket and is_instance_valid(_held_blanket) and _held_blanket.is_held():
		_held_blanket.release()
		_held_blanket = null
		trigger_hand_push(0.25)
		return
	if _held_chair and is_instance_valid(_held_chair):
		drop_held_chair()
		return
	if (_precision_mode or Input.is_key_pressed(KEY_SHIFT)) and _held_book and is_instance_valid(_held_book):
		_precision_place()
		return
	var target := _get_interact_target()
	if not target:
		if _held_book and is_instance_valid(_held_book):
			drop_held_book()
		elif _held_small and is_instance_valid(_held_small):
			drop_held_small()
		elif _seated_target:
			stand_up()
		return
	trigger_hand_push(0.55)
	if target.has_method("interact_from"):
		target.interact_from(self)
	else:
		target.interact()
