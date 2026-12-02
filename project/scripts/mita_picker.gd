class_name MitaPicker
extends CanvasLayer

## Character select screen (F3), styled after the MiSide Zero menu: purple stage, big 3D preview, arrows to flip
## through the Mitas in MitaModels.LIST. Picking one swaps the live Mita and remembers the choice.

signal model_picked(id: String)

const BOLD := preload("res://assets/fonts/oswald_bold.ttf")
const PINK := Color(1.0, 0.45, 0.85)
const LAVENDER := Color(0.86, 0.78, 1.0)
const CLIPS := preload("res://assets/mita_clips.glb")
const MITA_SCRIPT := preload("res://scripts/mita.gd")
const REST := PI   # her model faces -z, the preview camera looks down -z



# little drifting hearts/dots behind everything
class Sparkles extends Control:
	var dots: Array = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		for i in 70:
			dots.append([randf(), randf(), randf_range(0.004, 0.012), randf_range(0.01, 0.04), randf() * 6.28])

	func _process(delta: float) -> void:
		for d in dots:
			d[1] -= d[3] * delta
			if d[1] < -0.02:
				d[1] = 1.02
				d[0] = randf()
		queue_redraw()

	func _draw() -> void:
		var t := Time.get_ticks_msec() / 1000.0
		for k in 4:
			var x0 := size.x * (0.52 + k * 0.13)
			var w := size.x * 0.035
			var a := 0.07 + 0.03 * sin(t * 0.6 + k * 1.7)
			draw_colored_polygon(PackedVector2Array([Vector2(x0 + size.y * 0.5, 0), Vector2(x0 + size.y * 0.5 + w, 0), Vector2(x0 - size.y * 0.35 + w, size.y), Vector2(x0 - size.y * 0.35, size.y)]), Color(1.0, 0.35, 0.9, a))
		for d in dots:
			var a := 0.25 + 0.2 * sin(t * 1.3 + d[4])
			draw_circle(Vector2(d[0] * size.x + sin(t * 0.5 + d[4]) * 8.0, d[1] * size.y), d[2] * size.y, Color(1.0, 0.5, 0.9, a))


# triangle arrow button
class Arrow extends Control:
	signal pressed
	var dir := 1
	var hot := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_entered.connect(func(): hot = true; queue_redraw())
		mouse_exited.connect(func(): hot = false; queue_redraw())

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			pressed.emit()

	func _draw() -> void:
		var w := size.x; var h := size.y
		var pts := PackedVector2Array([Vector2(w, 0), Vector2(0, h * 0.5), Vector2(w, h)]) if dir < 0 else PackedVector2Array([Vector2(0, 0), Vector2(w, h * 0.5), Vector2(0, h)])
		draw_colored_polygon(pts, Color(0.88, 0.5, 1.0) if hot else Color(0.7, 0.35, 0.9))


var _open := false
var _idx := 0
var _prev_mouse := Input.MOUSE_MODE_CAPTURED
var _root: Control
var _stage: Node3D
var _cam: Camera3D
var _title: Label
var _name: Label
var _credit: Label
var _count: Label
var _menu_labels: Array[Control] = []
var _arrows: Array[Arrow] = []
var _cur: Node3D
var _tween: Tween
var _clip_lib: AnimationLibrary


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()
	get_viewport().size_changed.connect(_layout)


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	grad.colors = PackedColorArray([Color(0.07, 0.0, 0.11), Color(0.2, 0.0, 0.22), Color(0.4, 0.04, 0.36)])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0.1, 0.0)
	gt.fill_to = Vector2(0.9, 1.0)
	var bg := TextureRect.new()
	bg.texture = gt
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)
	var sp := Sparkles.new()
	sp.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(sp)

	# 3D preview
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.anchor_left = 0.50; svc.anchor_right = 0.92; svc.anchor_top = 0.10; svc.anchor_bottom = 1.0
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(svc)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_2X
	svc.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 0.92, 1.0)
	env.ambient_light_energy = 0.85
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, -20, 0)
	sun.light_energy = 0.8
	vp.add_child(sun)
	_stage = Node3D.new()
	vp.add_child(_stage)
	_cam = Camera3D.new()
	_cam.fov = 26.0
	vp.add_child(_cam)

	# left column
	_title = _label("MiSide Shell", PINK)
	_title.anchor_left = 0.06; _title.anchor_top = 0.07; _title.anchor_right = 0.46; _title.anchor_bottom = 0.22
	_title.add_theme_constant_override("outline_size", 14)
	_title.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.92))
	_root.add_child(_title)
	var head := _label("CHOOSE MITA", Color(1.0, 0.3, 0.85))
	head.anchor_left = 0.10; head.anchor_top = 0.40; head.anchor_right = 0.4; head.anchor_bottom = 0.46
	_root.add_child(head)
	_menu_labels.append(head)
	var y := 0.47
	for item in [["SELECT", _confirm], ["BACK", close]]:
		var b := Button.new()
		b.text = item[0]
		b.flat = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_override("font", BOLD)
		for st in ["normal", "hover", "pressed", "focus"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.38, 0.0, 0.42, 0.95) if st != "hover" else Color(0.56, 0.08, 0.6, 1.0)
			sb.set_corner_radius_all(10)
			sb.content_margin_left = 18
			b.add_theme_stylebox_override(st, sb)
		b.add_theme_color_override("font_color", Color(1.0, 0.8, 1.0))
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.anchor_left = 0.10; b.anchor_right = 0.31; b.anchor_top = y; b.anchor_bottom = y + 0.065
		b.pressed.connect(item[1])
		_root.add_child(b)
		_menu_labels.append(b)
		y += 0.075
	var hint := _label("← →  choose     Enter  select     Esc  back", Color(0.8, 0.6, 0.95))
	hint.anchor_left = 0.10; hint.anchor_top = 0.88; hint.anchor_right = 0.46; hint.anchor_bottom = 0.93
	_root.add_child(hint)
	_menu_labels.append(hint)

	# right column: name, credit, counter, arrows
	_name = _label("", LAVENDER)
	_name.anchor_left = 0.50; _name.anchor_right = 0.92; _name.anchor_top = 0.03; _name.anchor_bottom = 0.10
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.add_theme_constant_override("outline_size", 10)
	_name.add_theme_color_override("font_outline_color", Color(0.2, 0.0, 0.3))
	_root.add_child(_name)
	_credit = _label("", Color(0.82, 0.7, 0.98))
	_credit.anchor_left = 0.50; _credit.anchor_right = 0.92; _credit.anchor_top = 0.095; _credit.anchor_bottom = 0.13
	_credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(_credit)
	_count = _label("", Color(1.0, 0.7, 0.95))
	_count.anchor_left = 0.50; _count.anchor_right = 0.92; _count.anchor_top = 0.93; _count.anchor_bottom = 0.98
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(_count)
	for s in [-1, 1]:
		var a := Arrow.new()
		a.dir = s
		a.anchor_top = 0.47; a.anchor_bottom = 0.57
		a.anchor_left = 0.465 if s < 0 else 0.925
		a.anchor_right = 0.485 if s < 0 else 0.945
		a.pressed.connect(func(): _flip(s))
		_root.add_child(a)
		_arrows.append(a)
	_layout()


func _label(t: String, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", BOLD)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _layout() -> void:
	if not _root:
		return
	var k := get_viewport().get_visible_rect().size.y / 1080.0
	_title.add_theme_font_size_override("font_size", int(96 * k))
	_name.add_theme_font_size_override("font_size", int(60 * k))
	_credit.add_theme_font_size_override("font_size", int(26 * k))
	_count.add_theme_font_size_override("font_size", int(28 * k))
	for c in _menu_labels:
		c.add_theme_font_size_override("font_size", int((38 if c is Button else 26) * k))
	(_menu_labels[0] as Label).add_theme_font_size_override("font_size", int(44 * k))


func _input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.keycode == KEY_F3 and not Input.is_key_pressed(KEY_SHIFT):
			get_viewport().set_input_as_handled()
			if _open:
				close()
			else:
				open()
			return
		if not _open:
			return
		get_viewport().set_input_as_handled()
		match ev.keycode:
			KEY_LEFT, KEY_A: _flip(-1)
			KEY_RIGHT, KEY_D: _flip(1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: _confirm()
			KEY_ESCAPE: close()
	elif _open and ev is InputEventMouseButton and ev.pressed and ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_flip(-1 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1)


func open() -> void:
	if _open:
		return
	_open = true
	visible = true
	_prev_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	_idx = MitaModels.index_of(MitaModels.selected()["id"])
	_show(_idx)


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	get_tree().paused = false
	Input.mouse_mode = _prev_mouse
	if _tween:
		_tween.kill()
	for c in _stage.get_children():
		c.queue_free()
	_cur = null


func _flip(d: int) -> void:
	_idx = posmod(_idx + d, MitaModels.LIST.size())
	_show(_idx, d)


func _confirm() -> void:
	var id: String = MitaModels.LIST[_idx]["id"]
	var mita := get_tree().get_first_node_in_group("mita")
	if mita and mita.has_method("swap_model"):
		mita.call("swap_model", id)
	else:
		MitaModels.save(id)
	model_picked.emit(id)
	close()


# Turn the current Mita away, swap in the next one (also turned away), turn her to the camera and let her play her intro.
func _show(i: int, dir := 0) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_texts(0.0, 0.0 if _cur == null else 0.18)
	if _cur and dir != 0:
		_tween.tween_property(_cur, "rotation:y", REST + dir * PI, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_tween.tween_callback(_swap_in.bind(i, dir))
	_tween.tween_method(_turn_new, REST - dir * PI, REST, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(_play_intro.bind(i))


func _turn_new(a: float) -> void:
	if _cur:
		_cur.rotation.y = a


func _fade_texts(to: float, secs: float) -> void:
	for l in [_name, _credit]:
		create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_property(l, "modulate:a", to, secs)


func _swap_in(i: int, dir: int) -> void:
	if _cur:
		_stage.remove_child(_cur)
		_cur.queue_free()
		_cur = null
	var e: Dictionary = MitaModels.LIST[i]
	_name.text = e["name"]
	_credit.text = e["credit"]
	_count.text = "%d / %d" % [i + 1, MitaModels.LIST.size()]
	_fade_texts(1.0, 0.3)
	_scene(e["file"])   # warms the neighbours' background loads
	var mita := CharacterBody3D.new()
	mita.set_script(MITA_SCRIPT)
	mita.set("preview", true)
	mita.set("model_path", e["file"])
	_cur = mita
	_cur.rotation.y = REST - dir * PI
	_stage.add_child(_cur)    # her _ready builds the model, blinks, emotes and runs the hair/skirt physics
	var ap := _cur.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap:
		ap.playback_default_blend_time = 0.35
		var lib := ap.get_animation_library("")
		for n in _clips().get_animation_list():
			if not lib.has_animation(n):
				lib.add_animation(n, _clips().get_animation(n).duplicate())
		lib.get_animation("Idle").loop_mode = Animation.LOOP_LINEAR
		ap.play("Idle")
	# frame from the knees up, whatever the character's height
	var top := 0.0
	for m in _cur.find_children("*", "MeshInstance3D", true, false):
		top = maxf(top, (m as MeshInstance3D).global_transform.origin.y + (m as MeshInstance3D).get_aabb().end.y)
	top = clampf(top, 0.5, 2.2)
	var vis_h := top * 0.82
	_cam.position = Vector3(0.0, top * 0.62, vis_h * 0.5 / tan(deg_to_rad(_cam.fov * 0.5)))
	_cam.rotation = Vector3.ZERO


# neighbours are loaded on a background thread so flipping never stalls
func _scene(path: String) -> PackedScene:
	var res: PackedScene
	if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_LOADED:
		res = ResourceLoader.load_threaded_get(path) as PackedScene
	else:
		res = load(path) as PackedScene
	for d in [-1, 1]:
		var np: String = MitaModels.LIST[posmod(_idx + d, MitaModels.LIST.size())]["file"]
		if ResourceLoader.load_threaded_get_status(np) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_request(np)
	return res


func _clips() -> AnimationLibrary:
	if _clip_lib == null:
		var inst := CLIPS.instantiate()
		_clip_lib = (inst.find_child("AnimationPlayer", true, false) as AnimationPlayer).get_animation_library("")
		inst.queue_free()
	return _clip_lib


func _play_intro(i: int) -> void:
	var ap := _cur.find_child("AnimationPlayer", true, false) as AnimationPlayer if _cur else null
	var clip := str(MitaModels.LIST[i].get("intro", ""))
	if ap == null or not ap.has_animation(clip):
		return
	ap.get_animation(clip).loop_mode = Animation.LOOP_NONE
	ap.play(clip)
	await ap.animation_finished
	if is_instance_valid(ap) and _open:
		ap.play("Idle")
