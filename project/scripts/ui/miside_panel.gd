class_name MisidePanel
extends PanelContainer

signal closed

var anchor_node: Node3D
var anchor_offset := Vector3(0.0, 0.42, 0.0)
var _canvas: CanvasLayer
var _backdrop: Control
var _ui_audio: AudioStreamPlayer
var _header_title: Label
var _header_badge: Label
var _header_actions: HBoxContainer
var _body_box: VBoxContainer
var _close_btn: MisideIconButton
var _is_open := false
var _tween: Tween


func _init(p_title: String = "MISIDE DECK", p_width: float = 424.0) -> void:
	custom_minimum_size = Vector2(p_width, 0.0)
	add_theme_stylebox_override("panel", MisideTheme.make_box(
		MisideTheme.BG_PLUM, MisideTheme.BORDER_SUBTLE, MisideTheme.RADIUS_OUTER, 2,
		MisideTheme.PAD_OUTER, MisideTheme.PAD_OUTER
	))
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	_ui_audio = AudioStreamPlayer.new()
	_ui_audio.volume_db = -8.0
	add_child(_ui_audio)

	var root_box := VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 12)
	add_child(root_box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", MisideTheme.SPACE_MD)
	root_box.add_child(header)

	if ResourceLoader.exists(MisideTheme.TEX_MITA_ICON):
		var icon := TextureRect.new()
		icon.texture = load(MisideTheme.TEX_MITA_ICON) as Texture2D
		icon.custom_minimum_size = Vector2(28, 28)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		header.add_child(icon)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 2)
	header.add_child(title_col)

	_header_title = MisideTheme.style_label(Label.new(), 13, MisideTheme.TEXT_ROSE)
	_header_title.text = p_title
	title_col.add_child(_header_title)

	_header_badge = MisideTheme.style_label(Label.new(), 11, MisideTheme.TEXT_MUTED)
	_header_badge.text = "LOCAL OST"
	title_col.add_child(_header_badge)

	_header_actions = HBoxContainer.new()
	_header_actions.add_theme_constant_override("separation", MisideTheme.SPACE_SM)
	header.add_child(_header_actions)

	_close_btn = MisideIconButton.new(MisideIconButton.Glyph.CLOSE, Vector2(36, 36), false, "Close [Esc]")
	_close_btn.pressed.connect(close_panel)
	header.add_child(_close_btn)

	var sep := HSeparator.new()
	var sep_sb := StyleBoxFlat.new()
	sep_sb.bg_color = MisideTheme.HAIRLINE_LIGHT
	sep_sb.content_margin_top = 1
	sep.add_theme_stylebox_override("separator", sep_sb)
	root_box.add_child(sep)

	_body_box = VBoxContainer.new()
	_body_box.add_theme_constant_override("separation", 12)
	root_box.add_child(_body_box)


func mount_on_canvas(parent_node: Node) -> void:
	if _canvas:
		return
	_canvas = CanvasLayer.new()
	_canvas.layer = 10
	parent_node.add_child(_canvas)

	_backdrop = Control.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.visible = false
	_backdrop.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			close_panel()
	)
	_canvas.add_child(_backdrop)
	_canvas.add_child(self)


func set_badge(txt: String, col: Color = MisideTheme.TEXT_MUTED) -> void:
	if _header_badge:
		_header_badge.text = txt
		_header_badge.add_theme_color_override("font_color", col)


func open_panel() -> void:
	if _is_open:
		return
	_is_open = true
	if _backdrop:
		_backdrop.visible = true
	visible = true
	reset_size()
	_update_world_screen_pos()

	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_method("set_ui_lock"):
		player.call("set_ui_lock", true)

	if _tween:
		_tween.kill()
	pivot_offset = size * 0.5
	scale = Vector2(0.92, 0.92)
	modulate.a = 0.0
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(self, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "modulate:a", 1.0, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	MisideTheme.play_click(_ui_audio, false)


func close_panel() -> void:
	if not _is_open:
		return
	_is_open = false
	if _backdrop:
		_backdrop.visible = false

	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_method("set_ui_lock"):
		player.call("set_ui_lock", false)

	if _tween:
		_tween.kill()
	pivot_offset = size * 0.5
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(self, "scale", Vector2(0.94, 0.94), 0.12).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.tween_property(self, "modulate:a", 0.0, 0.11)
	_tween.finished.connect(func() -> void:
		if not _is_open:
			visible = false
	)
	MisideTheme.play_click(_ui_audio, true)
	closed.emit()


func is_panel_open() -> bool:
	return _is_open


func _unhandled_input(event: InputEvent) -> void:
	if _is_open and event.is_action_pressed("ui_cancel"):
		close_panel()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if _is_open:
		_update_world_screen_pos()


func _update_world_screen_pos() -> void:
	var vp := get_viewport()
	if not vp:
		return
	var vrect := vp.get_visible_rect().size
	var target := (vrect - size) * 0.5
	var cam := vp.get_camera_3d()
	if anchor_node and cam:
		var wp := anchor_node.global_position + anchor_offset
		if not cam.is_position_behind(wp):
			var sp := cam.unproject_position(wp)
			# Pop directly over the recorder (bottom of panel slightly above recorder top)
			target = Vector2(sp.x - size.x * 0.5, sp.y - size.y * 0.85)
	var margin := 24.0
	position = Vector2(
		clampf(target.x, margin, maxf(margin, vrect.x - size.x - margin)),
		clampf(target.y, margin, maxf(margin, vrect.y - size.y - margin))
	)
