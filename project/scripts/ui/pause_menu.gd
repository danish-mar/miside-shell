class_name PauseMenu
extends CanvasLayer

## MiSide-styled Pause Menu with frosted blur backdrop, pause music/SFX,
## live audio/camera/game controls, RTX/DLSS/graphics customization, and persistence.

const SETTINGS_PATH := "user://settings.cfg"
const BLUR_SHADER := preload("res://shaders/pause_blur.gdshader")
const TRACK_MENU := "res://assets/audio/pause_ambient.ogg"
const SFX_OPEN := "res://assets/audio/pause_start.ogg"
const SFX_CLOSE := "res://assets/audio/pause_start.ogg"
const SFX_CLICK := "res://assets/audio/ui_click.ogg"
const SFX_TOGGLE := "res://assets/audio/ui_toggle.ogg"
const FONT_BOLD_PATH := "res://assets/fonts/oswald_bold.ttf"
const SINGLETON_LU := "LatencyUpscaling"

const ROW_BG := Color(0.56, 0.25, 0.50, 0.48)
const ROW_HOVER := Color(0.86, 0.32, 0.78, 0.72)
const ROW_PRESSED := Color(0.95, 0.42, 0.86, 0.88)
const ROW_ACTIVE := Color(0.82, 0.28, 0.74, 0.76)
const SUBPANEL_BG := Color(0.22, 0.06, 0.24, 0.78)
const SUBPANEL_BORDER := Color(0.92, 0.48, 0.86, 0.55)
const MAGENTA_FILL := Color(0.96, 0.28, 0.90, 1.0)
const TRACK_DARK := Color(0.08, 0.02, 0.09, 0.88)

const DLSS_LABELS := ["Off", "Auto", "DLAA", "Quality", "Balanced", "Performance", "Ultra Perf"]
const DLSS_PRESETS := ["Default", "J", "K (Transformer)", "L", "M"]
const REFLEX_LABELS := ["Off", "On", "On + Boost"]
const FPS_OPTIONS := [60, 120, 144, 0]
const FPS_LABELS := ["60 FPS", "120 FPS", "144 FPS", "Unlimited"]
const QUALITY_LABELS := ["Low", "Medium", "High", "Ultra"]
const SSAO_LABELS := ["Off", "Low", "Medium", "High"]
const AA_LABELS := ["Off", "FXAA", "TAA", "2x MSAA", "4x MSAA"]
const VSYNC_LABELS := ["Off", "Adaptive", "On"]
const RES_LABELS := ["960x540 (Potato)", "1280x720 (720p)", "1366x768", "1600x900 (900p)", "1920x1080 (1080p)", "Native"]
const RES_SIZES := [
	Vector2i(960, 540),
	Vector2i(1280, 720),
	Vector2i(1366, 768),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i.ZERO,
]

var _is_open := false
var _player: Node
var _env: Environment
var _sun: DirectionalLight3D
var _weather: Node
var _electricity: Node
var _motion_blur: CompositorEffect
var _mita: Node3D
var _mita_picker: Node
var _ambient_players: Array = []
var _ambient_base_db := {}

var _root: Control
var _blur_rect: ColorRect
var _blur_mat: ShaderMaterial
var _sub_panel: PanelContainer
var _sub_title: Label
var _sub_body: VBoxContainer
var _sub_page := "" # "" | "game" | "graphics"
var _game_btn: Button
var _gfx_btn: Button
var _status_lbl: Label

var _music_player: AudioStreamPlayer
var _sfx_player: AudioStreamPlayer
var _music_tween: Tween
var _pause_tween: Tween
const PAUSE_TIME_SCALE := 0.05
var _bold_font: Font
var _open_stream: AudioStream
var _close_stream: AudioStream
var _click_stream: AudioStream
var _toggle_stream: AudioStream

# Live settings state
var _cfg := {
	"sound": 100,
	"mouse_sens": 16,
	"fov": 75,
	"motion_blur_on": true,
	"motion_blur_amt": 65,
	"fullscreen": true,
	"mita_shadows": true,
	"dlss_idx": 2, # 0 Off, 1 Auto, 2 DLAA, 3 Quality, 4 Balanced, 5 Perf, 6 Ultra Perf
	"dlss_preset": 2, # 0 Default, 1 J, 2 K, 3 L, 4 M
	"reflex_mode": 1,
	"fps_idx": 2, # 144 FPS
	"shadow_quality": 2, # High
	"ssao_quality": 2, # Medium
	"ssil": false,
	"ssr": false,
	"aa_mode": 0, # used when DLSS is Off
	"render_scale": 100, # used when DLSS is Off
	"res_idx": 5, # 5 = Native
	"vsync": 1, # 0 Off, 1 Adaptive, 2 On
	"overlay": false,
}

# Controls needing sync on preset/reset
var _bar_widgets := {} # key -> {slider: MisideBarSlider, val: Label}


class MisideBarSlider extends Control:
	signal changed(val: float)
	var min_val := 0.0
	var max_val := 100.0
	var step := 1.0
	var value := 100.0:
		set(v):
			var snapped := snappedf(clampf(v, min_val, max_val), step)
			if not is_equal_approx(value, snapped):
				value = snapped
				queue_redraw()
			else:
				value = snapped
				queue_redraw()
	var _dragging := false
	var _hover := false

	func _init(p_min: float, p_max: float, p_step: float, p_val: float) -> void:
		min_val = p_min
		max_val = p_max
		step = p_step
		value = p_val
		custom_minimum_size = Vector2(146.0, 22.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_entered.connect(func() -> void: _hover = true; queue_redraw())
		mouse_exited.connect(func() -> void: _hover = false; queue_redraw())

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			var mb := event as InputEventMouseButton
			if mb.pressed:
				_dragging = true
				_set_from_x(mb.position.x)
				accept_event()
			elif _dragging:
				_dragging = false
				_set_from_x(mb.position.x)
				accept_event()
		elif event is InputEventMouseMotion and _dragging:
			_set_from_x((event as InputEventMouseMotion).position.x)
			accept_event()

	func _set_from_x(px: float) -> void:
		var ratio := clampf(px / maxf(size.x, 1.0), 0.0, 1.0)
		var next := snappedf(lerpf(min_val, max_val, ratio), step)
		if not is_equal_approx(next, value):
			value = next
			changed.emit(value)

	func _draw() -> void:
		var bg := StyleBoxFlat.new()
		bg.bg_color = TRACK_DARK
		bg.set_corner_radius_all(4)
		draw_style_box(bg, Rect2(Vector2.ZERO, size))
		var t := clampf((value - min_val) / maxf(max_val - min_val, 0.001), 0.0, 1.0)
		var fill_w := size.x * t
		if fill_w > 2.0:
			var fill := StyleBoxFlat.new()
			fill.bg_color = MAGENTA_FILL if (_hover or _dragging) else Color(0.92, 0.24, 0.85, 0.96)
			fill.set_corner_radius_all(4)
			draw_style_box(fill, Rect2(Vector2.ZERO, Vector2(fill_w, size.y)))


func setup(refs: Dictionary) -> void:
	_player = refs.get("player")
	_env = refs.get("env")
	_sun = refs.get("sun")
	_weather = refs.get("weather")
	_electricity = refs.get("electricity")
	_motion_blur = refs.get("motion_blur")
	_mita = refs.get("mita")
	_mita_picker = refs.get("mita_picker")
	if _mita_picker and _mita_picker.has_signal("model_picked"):
		_mita_picker.connect("model_picked", func(_id: String) -> void: _apply_mita_shadows())
	_ambient_players = refs.get("ambient_players", [])
	for p in _ambient_players:
		if p and is_instance_valid(p):
			_ambient_base_db[p] = float(p.get("volume_db"))

	layer = 30
	_load_audio()
	_load_bold_font()
	_load_settings()
	_build_ui()
	_apply_all_settings()
	set_open(false, true)


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	if _pause_tween and _pause_tween.is_valid():
		_pause_tween.kill()
	if _music_tween and _music_tween.is_valid():
		_music_tween.kill()
	if _music_player:
		_music_player.stop()
		_music_player.stream = null
	if _sfx_player:
		_sfx_player.stop()
		_sfx_player.stream = null
	_open_stream = null
	_close_stream = null
	_click_stream = null
	_toggle_stream = null
	_ambient_players.clear()
	_ambient_base_db.clear()
	_bar_widgets.clear()


func _load_bold_font() -> void:
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_bold_font = load(FONT_BOLD_PATH) as Font
	else:
		_bold_font = MisideTheme.get_font()


func _load_audio() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.volume_db = -80.0
	add_child(_music_player)
	if ResourceLoader.exists(TRACK_MENU):
		var ms := load(TRACK_MENU) as AudioStream
		if ms is AudioStreamOggVorbis:
			(ms as AudioStreamOggVorbis).loop = true
		elif ms is AudioStreamMP3:
			(ms as AudioStreamMP3).loop = true
		_music_player.stream = ms

	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.volume_db = -6.0
	add_child(_sfx_player)

	if ResourceLoader.exists(SFX_OPEN): _open_stream = load(SFX_OPEN) as AudioStream
	if ResourceLoader.exists(SFX_CLOSE): _close_stream = load(SFX_CLOSE) as AudioStream
	if ResourceLoader.exists(SFX_CLICK): _click_stream = load(SFX_CLICK) as AudioStream
	if ResourceLoader.exists(SFX_TOGGLE): _toggle_stream = load(SFX_TOGGLE) as AudioStream


func _play_sfx(kind: String) -> void:
	if not _sfx_player:
		return
	var st: AudioStream = _click_stream
	if kind == "open" and _open_stream: st = _open_stream
	elif kind == "close" and _close_stream: st = _close_stream
	elif kind == "toggle" and _toggle_stream: st = _toggle_stream
	if st:
		_sfx_player.stream = st
		_sfx_player.play()


func is_open() -> bool:
	return _is_open


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _is_open:
			set_open(false)
			get_viewport().set_input_as_handled()
			return
		if _player and _player.has_method("is_ui_locked") and bool(_player.call("is_ui_locked")):
			return
		set_open(true)
		get_viewport().set_input_as_handled()


func set_open(open: bool, silent: bool = false) -> void:
	_is_open = open
	if not open:
		_sub_page = ""
		if _sub_panel:
			_sub_panel.visible = false
		_sync_nav_highlight()
	if _player and _player.has_method("set_ui_lock") and not silent:
		_player.call("set_ui_lock", open)
	if silent:
		Engine.time_scale = PAUSE_TIME_SCALE if open else 1.0
		if _root:
			_root.visible = open
			_root.modulate.a = 1.0 if open else 0.0
		if _blur_mat:
			_blur_mat.set_shader_parameter("blur_lod", 2.8 if open else 0.0)
			_blur_mat.set_shader_parameter("blur_radius", 0.0055 if open else 0.0)
		return

	if _pause_tween and _pause_tween.is_valid():
		_pause_tween.kill()
	_pause_tween = create_tween().set_parallel(true).set_ignore_time_scale(true)
	if open:
		if _root:
			if not _root.visible:
				_root.modulate.a = 0.0
			_root.visible = true
			_pause_tween.tween_property(_root, "modulate:a", 1.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if _blur_mat:
			_pause_tween.tween_property(_blur_mat, "shader_parameter/blur_lod", 2.8, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_pause_tween.tween_property(_blur_mat, "shader_parameter/blur_radius", 0.0055, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_pause_tween.tween_property(Engine, "time_scale", PAUSE_TIME_SCALE, 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		if _root:
			_pause_tween.tween_property(_root, "modulate:a", 0.0, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if _blur_mat:
			_pause_tween.tween_property(_blur_mat, "shader_parameter/blur_lod", 0.0, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_pause_tween.tween_property(_blur_mat, "shader_parameter/blur_radius", 0.0, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_pause_tween.tween_property(Engine, "time_scale", 1.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_pause_tween.chain().tween_callback(func() -> void:
			if not _is_open and _root:
				_root.visible = false
		)

	_play_sfx("open" if open else "close")
	_fade_pause_audio(open)
	if open:
		_refresh_hardware_status()


func _fade_pause_audio(paused: bool) -> void:
	if _music_tween and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = create_tween().set_parallel(true).set_ignore_time_scale(true)
	if _music_player and _music_player.stream:
		if paused:
			if _music_player.stream_paused:
				_music_player.stream_paused = false
			elif not _music_player.playing:
				_music_player.volume_db = -42.0
				_music_player.play()
			_music_tween.tween_property(_music_player, "volume_db", -14.0, 0.28)
		else:
			_music_tween.tween_property(_music_player, "volume_db", -48.0, 0.22)
			_music_tween.chain().tween_callback(func() -> void:
				if not _is_open and _music_player:
					_music_player.stream_paused = true
			)
	var music_bus := AudioServer.get_bus_index("Music")
	if music_bus >= 0:
		AudioServer.set_bus_mute(music_bus, paused)
	for p in _ambient_players:
		if p and is_instance_valid(p):
			var base_db: float = float(_ambient_base_db.get(p, -14.0))
			_music_tween.tween_property(p, "volume_db", (base_db - 14.0) if paused else base_db, 0.25)


# ── UI Construction ───────────────────────────────────────────────────────────

func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	add_child(_root)

	_blur_rect = ColorRect.new()
	_blur_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_blur_mat = ShaderMaterial.new()
	_blur_mat.shader = BLUR_SHADER
	_blur_rect.material = _blur_mat
	_root.add_child(_blur_rect)

	var layout := HBoxContainer.new()
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	layout.add_theme_constant_override("separation", 36)
	_root.add_child(layout)

	var left_margin := MarginContainer.new()
	left_margin.add_theme_constant_override("margin_left", 96)
	left_margin.add_theme_constant_override("margin_top", 40)
	left_margin.add_theme_constant_override("margin_bottom", 40)
	layout.add_child(left_margin)

	var left_center := VBoxContainer.new()
	left_center.alignment = BoxContainer.ALIGNMENT_CENTER
	left_center.custom_minimum_size = Vector2(360, 0)
	left_center.add_theme_constant_override("separation", 6)
	left_margin.add_child(left_center)

	var title := Label.new()
	title.text = "PAUSE"
	if _bold_font:
		title.add_theme_font_override("font", _bold_font)
	title.add_theme_font_size_override("font_size", 46)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.add_theme_color_override("font_shadow_color", Color(0.12, 0.02, 0.14, 0.55))
	title.add_theme_constant_override("shadow_offset_y", 2)
	left_center.add_child(title)

	var sub := Label.new()
	sub.text = "MENU"
	if _bold_font:
		sub.add_theme_font_override("font", _bold_font)
	sub.add_theme_font_size_override("font_size", 17)
	sub.add_theme_color_override("font_color", Color(1.0, 0.94, 0.98, 0.95))
	left_center.add_child(sub)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	left_center.add_child(spacer)

	left_center.add_child(_make_nav_button("CONTINUE", func() -> void: set_open(false)))
	left_center.add_child(_make_bar_row("SOUND", "sound", 0.0, 100.0, 1.0, 100.0, func(v: float) -> void:
		_cfg["sound"] = int(v)
		_apply_audio()
		_save_settings()
	))
	left_center.add_child(_make_bar_row("MOUSE SENSITIVITY", "mouse_sens", 1.0, 50.0, 1.0, 16.0, func(v: float) -> void:
		_cfg["mouse_sens"] = int(v)
		_apply_player_controls()
		_save_settings()
	))
	left_center.add_child(_make_bar_row("CAMERA ANGLE", "fov", 55.0, 105.0, 1.0, 75.0, func(v: float) -> void:
		_cfg["fov"] = int(v)
		_apply_player_controls()
		_save_settings()
	))

	_game_btn = _make_nav_button("GAME SETTINGS", func() -> void: _toggle_subpanel("game"))
	left_center.add_child(_game_btn)

	_gfx_btn = _make_nav_button("GRAPHICS", func() -> void: _toggle_subpanel("graphics"))
	left_center.add_child(_gfx_btn)

	left_center.add_child(_make_nav_button("EXIT TO DESKTOP", func() -> void:
		_play_sfx("close")
		get_tree().quit()
	))

	# Right side sub-panel container
	var right_margin := MarginContainer.new()
	right_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_margin.add_theme_constant_override("margin_right", 72)
	right_margin.add_theme_constant_override("margin_top", 56)
	right_margin.add_theme_constant_override("margin_bottom", 56)
	layout.add_child(right_margin)

	var right_center := CenterContainer.new()
	right_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_margin.add_child(right_center)

	_sub_panel = PanelContainer.new()
	_sub_panel.custom_minimum_size = Vector2(540, 0)
	_sub_panel.visible = false
	_sub_panel.add_theme_stylebox_override("panel", MisideTheme.make_box(SUBPANEL_BG, SUBPANEL_BORDER, 14, 2, 22, 18))
	right_center.add_child(_sub_panel)

	var sp_vbox := VBoxContainer.new()
	sp_vbox.add_theme_constant_override("separation", 10)
	_sub_panel.add_child(sp_vbox)

	var sp_head := HBoxContainer.new()
	sp_vbox.add_child(sp_head)

	_sub_title = Label.new()
	if _bold_font:
		_sub_title.add_theme_font_override("font", _bold_font)
	_sub_title.add_theme_font_size_override("font_size", 24)
	_sub_title.add_theme_color_override("font_color", Color.WHITE)
	_sub_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_head.add_child(_sub_title)

	var close_sub := _make_pill_btn("✕", Vector2(32, 30), func() -> void: _toggle_subpanel(_sub_page))
	sp_head.add_child(close_sub)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(500, 440)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sp_vbox.add_child(scroll)

	_sub_body = VBoxContainer.new()
	_sub_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sub_body.add_theme_constant_override("separation", 8)
	scroll.add_child(_sub_body)

	_status_lbl = MisideTheme.style_label(Label.new(), 11, MisideTheme.TEXT_ROSE)
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sp_vbox.add_child(_status_lbl)


func _row_style(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	sb.anti_aliasing = true
	return sb


func _make_nav_button(label_text: String, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size = Vector2(360, 38)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if _bold_font:
		btn.add_theme_font_override("font", _bold_font)
	btn.add_theme_font_size_override("font_size", 18)
	btn.add_theme_color_override("font_color", Color(1.0, 0.92, 0.98, 0.96))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_stylebox_override("normal", _row_style(ROW_BG))
	btn.add_theme_stylebox_override("hover", _row_style(ROW_HOVER))
	btn.add_theme_stylebox_override("pressed", _row_style(ROW_PRESSED))
	btn.add_theme_stylebox_override("focus", _row_style(ROW_HOVER))
	btn.pressed.connect(func() -> void:
		_play_sfx("click")
		on_press.call()
	)
	return btn


func _make_bar_row(label_text: String, key: String, mn: float, mx: float, step: float, def_val: float, on_change: Callable) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(360, 38)
	pc.add_theme_stylebox_override("panel", _row_style(ROW_BG))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	pc.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	if _bold_font:
		lbl.add_theme_font_override("font", _bold_font)
	lbl.add_theme_font_size_override("font_size", 14 if label_text.length() > 10 else 16)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.98, 0.96))
	lbl.custom_minimum_size = Vector2(132, 0)
	row.add_child(lbl)

	var cur_val := float(_cfg.get(key, def_val))
	var bar := MisideBarSlider.new(mn, mx, step, cur_val)
	row.add_child(bar)

	var num := Label.new()
	num.text = str(int(cur_val))
	num.custom_minimum_size = Vector2(34, 22)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if _bold_font:
		num.add_theme_font_override("font", _bold_font)
	num.add_theme_font_size_override("font_size", 13)
	num.add_theme_color_override("font_color", Color(0.20, 0.05, 0.22))
	var badge := StyleBoxFlat.new()
	badge.bg_color = Color(1.0, 0.96, 0.99, 0.96)
	badge.set_corner_radius_all(4)
	num.add_theme_stylebox_override("normal", badge)
	row.add_child(num)

	var rst := Button.new()
	rst.text = "↺"
	rst.custom_minimum_size = Vector2(24, 24)
	rst.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	rst.tooltip_text = "Reset to %d" % int(def_val)
	rst.add_theme_font_size_override("font_size", 14)
	rst.add_theme_color_override("font_color", Color(0.25, 0.04, 0.26))
	var r_sb := StyleBoxFlat.new()
	r_sb.bg_color = Color(1.0, 0.90, 0.98, 0.92)
	r_sb.set_corner_radius_all(12)
	rst.add_theme_stylebox_override("normal", r_sb)
	var r_hb := r_sb.duplicate() as StyleBoxFlat
	r_hb.bg_color = Color.WHITE
	rst.add_theme_stylebox_override("hover", r_hb)
	rst.pressed.connect(func() -> void:
		_play_sfx("toggle")
		bar.value = def_val
		num.text = str(int(def_val))
		on_change.call(def_val)
	)
	row.add_child(rst)

	bar.changed.connect(func(v: float) -> void:
		num.text = str(int(v))
		on_change.call(v)
	)
	_bar_widgets[key] = {"slider": bar, "val": num}
	return pc


func _make_pill_btn(txt: String, min_sz: Vector2, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = min_sz
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if MisideTheme.get_font():
		b.add_theme_font_override("font", MisideTheme.get_font())
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", MisideTheme.make_box(Color(0.36, 0.14, 0.40, 0.9), SUBPANEL_BORDER, 8, 1, 10, 4))
	b.add_theme_stylebox_override("hover", MisideTheme.make_box(ROW_HOVER, MisideTheme.BORDER_BRIGHT, 8, 1, 10, 4))
	b.add_theme_stylebox_override("pressed", MisideTheme.make_box(ROW_PRESSED, MisideTheme.BORDER_BRIGHT, 8, 1, 10, 4))
	b.pressed.connect(func() -> void:
		_play_sfx("click")
		on_press.call()
	)
	return b


func _toggle_subpanel(page: String) -> void:
	if _sub_page == page:
		_sub_page = ""
		_sub_panel.visible = false
	else:
		_sub_page = page
		_sub_panel.visible = true
		_rebuild_subpanel()
	_sync_nav_highlight()


func _sync_nav_highlight() -> void:
	if _game_btn:
		_game_btn.add_theme_stylebox_override("normal", _row_style(ROW_ACTIVE if _sub_page == "game" else ROW_BG))
	if _gfx_btn:
		_gfx_btn.add_theme_stylebox_override("normal", _row_style(ROW_ACTIVE if _sub_page == "graphics" else ROW_BG))


func _clear_sub_body() -> void:
	for c in _sub_body.get_children():
		c.queue_free()


func _rebuild_subpanel() -> void:
	_clear_sub_body()
	if _sub_page == "game":
		_sub_title.text = "GAME SETTINGS"
		_build_game_settings()
	elif _sub_page == "graphics":
		_sub_title.text = "GRAPHICS  ·  RTX / DLSS"
		_build_graphics_settings()
	_refresh_hardware_status()


func _add_section_header(text: String) -> void:
	var lbl := MisideTheme.style_label(Label.new(), 12, MisideTheme.TEXT_ROSE)
	lbl.text = text
	_sub_body.add_child(lbl)


func _add_cycle_row(title: String, items: Array, cur_idx: int, on_pick: Callable, enabled: bool = true) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_sub_body.add_child(row)

	var lbl := MisideTheme.style_label(Label.new(), 13, MisideTheme.TEXT_PRIMARY if enabled else MisideTheme.TEXT_MUTED)
	lbl.text = title
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)

	var val_lbl := MisideTheme.style_label(Label.new(), 13, Color.WHITE if enabled else MisideTheme.TEXT_MUTED)
	val_lbl.custom_minimum_size = Vector2(142, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var idx_box := [posmod(cur_idx, items.size())]
	val_lbl.text = str(items[idx_box[0]])

	var prev_btn := _make_pill_btn("◀", Vector2(30, 28), func() -> void:
		idx_box[0] = posmod(idx_box[0] - 1, items.size())
		val_lbl.text = str(items[idx_box[0]])
		on_pick.call(idx_box[0])
	)
	var next_btn := _make_pill_btn("▶", Vector2(30, 28), func() -> void:
		idx_box[0] = posmod(idx_box[0] + 1, items.size())
		val_lbl.text = str(items[idx_box[0]])
		on_pick.call(idx_box[0])
	)
	prev_btn.disabled = not enabled
	next_btn.disabled = not enabled

	row.add_child(prev_btn)
	row.add_child(val_lbl)
	row.add_child(next_btn)


func _add_toggle_row(title: String, state: bool, on_toggle: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_sub_body.add_child(row)

	var lbl := MisideTheme.style_label(Label.new(), 13, MisideTheme.TEXT_PRIMARY)
	lbl.text = title
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)

	var box := [state]
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(96, 28)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if MisideTheme.get_font():
		btn.add_theme_font_override("font", MisideTheme.get_font())
	btn.add_theme_font_size_override("font_size", 12)
	var sync_btn := func() -> void:
		btn.text = "ON" if box[0] else "OFF"
		var c := MAGENTA_FILL if box[0] else Color(0.28, 0.10, 0.32, 0.9)
		btn.add_theme_stylebox_override("normal", MisideTheme.make_box(c, SUBPANEL_BORDER, 8, 1, 10, 4))
		btn.add_theme_stylebox_override("hover", MisideTheme.make_box(c.lightened(0.12), MisideTheme.BORDER_BRIGHT, 8, 1, 10, 4))
	sync_btn.call()
	btn.pressed.connect(func() -> void:
		_play_sfx("toggle")
		box[0] = not box[0]
		sync_btn.call()
		on_toggle.call(box[0])
	)
	row.add_child(btn)


func _add_slider_row(title: String, mn: float, mx: float, step: float, cur: float, suffix: String, on_change: Callable, enabled: bool = true) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_sub_body.add_child(row)

	var lbl := MisideTheme.style_label(Label.new(), 13, MisideTheme.TEXT_PRIMARY if enabled else MisideTheme.TEXT_MUTED)
	lbl.text = title
	lbl.custom_minimum_size = Vector2(180, 0)
	row.add_child(lbl)

	var bar := MisideBarSlider.new(mn, mx, step, cur)
	bar.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	bar.modulate.a = 1.0 if enabled else 0.45
	row.add_child(bar)

	var val_lbl := MisideTheme.style_label(Label.new(), 12, Color.WHITE if enabled else MisideTheme.TEXT_MUTED, true)
	val_lbl.custom_minimum_size = Vector2(52, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.text = "%d%s" % [int(cur), suffix]
	row.add_child(val_lbl)

	bar.changed.connect(func(v: float) -> void:
		val_lbl.text = "%d%s" % [int(v), suffix]
		on_change.call(v)
	)


func _build_game_settings() -> void:
	_add_section_header("CHARACTER  ·  MITA VARIANT")
	var mita_names := []
	for m in MitaModels.LIST:
		mita_names.append(str(m["name"]))
	var cur_mita := MitaModels.index_of(str(MitaModels.selected()["id"]))
	_add_cycle_row("Mita Model", mita_names, cur_mita, func(i: int) -> void:
		var entry: Dictionary = MitaModels.LIST[posmod(i, MitaModels.LIST.size())]
		var mid := str(entry["id"])
		if _mita and _mita.has_method("swap_model"):
			_mita.call("swap_model", mid)
			_apply_mita_shadows()
		else:
			MitaModels.save(mid)
		if _status_lbl:
			_status_lbl.text = "%s  (%s)" % [entry["name"], entry["credit"]]
	)
	if _mita_picker and _mita_picker.has_method("open"):
		var row_3d := HBoxContainer.new()
		_sub_body.add_child(row_3d)
		var lbl_3d := MisideTheme.style_label(Label.new(), 13, MisideTheme.TEXT_PRIMARY)
		lbl_3d.text = "Interactive 3D Wardrobe"
		lbl_3d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_3d.add_child(lbl_3d)
		var btn_3d := _make_pill_btn("Open 3D Showcase (F3)", Vector2(180, 28), func() -> void:
			set_open(false, true)
			Engine.time_scale = 1.0
			if _player and _player.has_method("set_ui_lock"):
				_player.call("set_ui_lock", false)
			if _music_player and _music_player.playing:
				_music_player.stream_paused = true
			_mita_picker.call("open")
		)
		row_3d.add_child(btn_3d)

	var emote_keys := ["neutral", "happy", "excited", "playful", "sad", "surprised", "shy", "annoyed", "sleepy", "mischievous", "yandere", "puff", "tongue"]
	var emote_labels := ["Neutral", "Happy", "Excited", "Playful", "Sad", "Surprised", "Shy", "Annoyed", "Sleepy", "Mischievous", "Yandere", "Puff Cheeks", "Tongue Out"]
	_add_cycle_row("Mita Expression", emote_labels, 0, func(i: int) -> void:
		if _mita and _mita.has_method("emote"):
			_mita.call("emote", emote_keys[i], 9999.0)
	)

	var pose_clips := ["", "Hello", "Cheerful", "Ask", "Selfie", "Monitor", "Oi", "Gift", "Wait", "Tired"]
	var pose_labels := ["Auto (Wander)", "Hello", "Cheerful", "Ask", "Selfie", "Monitor", "Oi", "Gift", "Wait", "Tired"]
	_add_cycle_row("Mita Pose / Action", pose_labels, 0, func(i: int) -> void:
		if _mita and _mita.has_method("play_pose"):
			_mita.call("play_pose", pose_clips[i])
	)

	_add_section_header("CAMERA & MOTION")
	_add_toggle_row("Camera Motion Blur", bool(_cfg["motion_blur_on"]), func(on: bool) -> void:
		_cfg["motion_blur_on"] = on
		_apply_motion_blur()
		_save_settings()
	)
	_add_slider_row("Motion Blur Strength", 0.0, 150.0, 5.0, float(_cfg["motion_blur_amt"]), "%", func(v: float) -> void:
		_cfg["motion_blur_amt"] = int(v)
		_apply_motion_blur()
		_save_settings()
	)

	_add_section_header("DISPLAY & WORLD")
	_add_toggle_row("Fullscreen Mode", bool(_cfg["fullscreen"]), func(on: bool) -> void:
		_cfg["fullscreen"] = on
		_apply_display()
		_save_settings()
	)
	_add_toggle_row("Character Shadows (Mita)", bool(_cfg["mita_shadows"]), func(on: bool) -> void:
		_cfg["mita_shadows"] = on
		_apply_mita_shadows()
		_save_settings()
	)

	if _weather:
		var names := []
		var presets: Variant = _weather.get("PRESETS")
		if presets is Array:
			for p in presets:
				names.append(str(p.get("name", "Preset")))
		if not names.is_empty():
			var cur_w := int(_weather.get("current_index"))
			_add_cycle_row("Room Lighting / Weather", names, cur_w, func(i: int) -> void:
				_weather.call("apply_preset", i)
				_apply_shadow_quality()
			)


func _build_graphics_settings() -> void:
	# One-click quality presets
	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 6)
	_sub_body.add_child(preset_row)
	for p_spec in [
		["iGPU", {"shadow_quality": 0, "ssao_quality": 0, "ssil": false, "ssr": false, "dlss_idx": 0, "aa_mode": 0, "render_scale": 65, "res_idx": 1}],
		["Low", {"shadow_quality": 0, "ssao_quality": 0, "ssil": false, "ssr": false, "dlss_idx": 4}],
		["Med", {"shadow_quality": 1, "ssao_quality": 1, "ssil": false, "ssr": false, "dlss_idx": 3}],
		["High", {"shadow_quality": 2, "ssao_quality": 2, "ssil": false, "ssr": false, "dlss_idx": 2}],
		["Ultra", {"shadow_quality": 3, "ssao_quality": 3, "ssil": false, "ssr": true, "dlss_idx": 2}],
		["RTX Max", {"shadow_quality": 3, "ssao_quality": 3, "ssil": true, "ssr": true, "dlss_idx": 2, "dlss_preset": 2}],
	]:
		var pname: String = p_spec[0]
		var pvals: Dictionary = p_spec[1]
		var pb := _make_pill_btn(pname, Vector2(72, 28), func() -> void:
			for k in pvals:
				_cfg[k] = pvals[k]
			_apply_display()
			_apply_graphics()
			_save_settings()
			_rebuild_subpanel()
		)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		preset_row.add_child(pb)

	_add_section_header("NVIDIA RTX / DLSS & LATENCY")
	var dlss_avail := _is_dlss_available()
	var reflex_avail := _is_reflex_available()
	_add_cycle_row("NVIDIA DLSS / DLAA", DLSS_LABELS, int(_cfg["dlss_idx"]), func(i: int) -> void:
		_cfg["dlss_idx"] = i
		_apply_latency_upscaling()
		_save_settings()
		_rebuild_subpanel()
	, dlss_avail)
	_add_cycle_row("DLSS Model Preset", DLSS_PRESETS, int(_cfg["dlss_preset"]), func(i: int) -> void:
		_cfg["dlss_preset"] = i
		_apply_latency_upscaling()
		_save_settings()
		_refresh_hardware_status()
	, dlss_avail and int(_cfg["dlss_idx"]) > 0)
	_add_cycle_row("NVIDIA Reflex", REFLEX_LABELS, int(_cfg["reflex_mode"]), func(i: int) -> void:
		_cfg["reflex_mode"] = i
		_apply_latency_upscaling()
		_save_settings()
		_refresh_hardware_status()
	, reflex_avail)
	_add_cycle_row("FPS Limit", FPS_LABELS, int(_cfg["fps_idx"]), func(i: int) -> void:
		_cfg["fps_idx"] = i
		_apply_latency_upscaling()
		_save_settings()
	)
	_add_toggle_row("Latency / FPS Overlay", bool(_cfg["overlay"]), func(on: bool) -> void:
		_cfg["overlay"] = on
		_apply_latency_upscaling()
		_save_settings()
	)

	_add_section_header("SHADOWS, LIGHTING & RESOLUTION")
	_add_cycle_row("Shadow Quality", QUALITY_LABELS, int(_cfg["shadow_quality"]), func(i: int) -> void:
		_cfg["shadow_quality"] = i
		_apply_shadow_quality()
		_save_settings()
	)
	_add_cycle_row("Contact Shadows (SSAO)", SSAO_LABELS, int(_cfg["ssao_quality"]), func(i: int) -> void:
		_cfg["ssao_quality"] = i
		_apply_environment_fx()
		_save_settings()
	)
	_add_toggle_row("Indirect Light (SSIL)", bool(_cfg["ssil"]), func(on: bool) -> void:
		_cfg["ssil"] = on
		_apply_environment_fx()
		_save_settings()
	)
	_add_toggle_row("Reflections (SSR)", bool(_cfg["ssr"]), func(on: bool) -> void:
		_cfg["ssr"] = on
		_apply_environment_fx()
		_save_settings()
	)
	var dlss_on := dlss_avail and int(_cfg["dlss_idx"]) > 0
	_add_cycle_row("Display Resolution", RES_LABELS, int(_cfg["res_idx"]), func(i: int) -> void:
		_cfg["res_idx"] = i
		_apply_display()
		_save_settings()
	)
	_add_cycle_row("Anti-Aliasing (DLSS Off)", AA_LABELS, int(_cfg["aa_mode"]), func(i: int) -> void:
		_cfg["aa_mode"] = i
		_apply_aa_and_scale()
		_save_settings()
	, not dlss_on)
	_add_slider_row("3D Render Scale (DLSS Off)", 40.0, 150.0, 5.0, float(_cfg["render_scale"]), "%", func(v: float) -> void:
		_cfg["render_scale"] = int(v)
		_apply_aa_and_scale()
		_save_settings()
	, not dlss_on)
	_add_cycle_row("VSync", VSYNC_LABELS, int(_cfg["vsync"]), func(i: int) -> void:
		_cfg["vsync"] = i
		_apply_display()
		_save_settings()
	)


func _refresh_hardware_status() -> void:
	if not _status_lbl:
		return
	var gpu := RenderingServer.get_video_adapter_name()
	if Engine.has_singleton(SINGLETON_LU):
		var lu := Engine.get_singleton(SINGLETON_LU)
		_status_lbl.text = "%s  ·  DLSS: %s  ·  Reflex: %s" % [
			gpu, str(lu.call("get_dlss_status")), str(lu.call("get_reflex_status"))
		]
	else:
		_status_lbl.text = "%s  ·  Vulkan Forward+" % gpu


# ── Settings Application & Persistence ────────────────────────────────────────

func _is_dlss_available() -> bool:
	return Engine.has_singleton(SINGLETON_LU) and bool(Engine.get_singleton(SINGLETON_LU).call("is_dlss_supported"))


func _is_reflex_available() -> bool:
	return Engine.has_singleton(SINGLETON_LU) and bool(Engine.get_singleton(SINGLETON_LU).call("is_reflex_supported"))


func _apply_all_settings() -> void:
	_apply_audio()
	_apply_player_controls()
	_apply_motion_blur()
	_apply_display()
	_apply_mita_shadows()
	_apply_graphics()


func _apply_graphics() -> void:
	_apply_latency_upscaling()
	_apply_shadow_quality()
	_apply_environment_fx()
	_apply_aa_and_scale()


func _apply_audio() -> void:
	var pct := clampf(float(_cfg["sound"]) / 100.0, 0.0, 1.0)
	AudioServer.set_bus_mute(0, pct <= 0.001)
	if pct > 0.001:
		AudioServer.set_bus_volume_db(0, linear_to_db(pct))


func _apply_player_controls() -> void:
	if not _player:
		return
	_player.set("mouse_sensitivity", 0.002 * (float(_cfg["mouse_sens"]) / 16.0))
	var cam := _player.get("camera") as Camera3D
	if cam:
		cam.fov = float(_cfg["fov"])


func _apply_motion_blur() -> void:
	if _motion_blur:
		_motion_blur.enabled = bool(_cfg["motion_blur_on"])
		_motion_blur.set("blur_intensity", float(_cfg["motion_blur_amt"]) / 100.0)


func _apply_display() -> void:
	var want_fs := bool(_cfg["fullscreen"])
	var mode := DisplayServer.window_get_mode()
	var is_fs := mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if want_fs != is_fs:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if want_fs else DisplayServer.WINDOW_MODE_WINDOWED)
	if not want_fs:
		var ridx := clampi(int(_cfg["res_idx"]), 0, RES_SIZES.size() - 1)
		var target_sz: Vector2i = RES_SIZES[ridx]
		if target_sz == Vector2i.ZERO:
			target_sz = Vector2i(1280, 720)
		if DisplayServer.window_get_size() != target_sz:
			DisplayServer.window_set_size(target_sz)
			var scr := DisplayServer.window_get_current_screen()
			var usable := DisplayServer.screen_get_usable_rect(scr)
			var centered := usable.position + (usable.size - target_sz) / 2
			DisplayServer.window_set_position(Vector2i(maxi(centered.x, usable.position.x), maxi(centered.y, usable.position.y)))
	var vs_idx := clampi(int(_cfg["vsync"]), 0, 2)
	var vs_modes := [DisplayServer.VSYNC_DISABLED, DisplayServer.VSYNC_ADAPTIVE, DisplayServer.VSYNC_ENABLED]
	if DisplayServer.window_get_vsync_mode() != vs_modes[vs_idx]:
		DisplayServer.window_set_vsync_mode(vs_modes[vs_idx])
	_apply_aa_and_scale()


func _apply_mita_shadows() -> void:
	if not _mita or not is_instance_valid(_mita):
		return
	var on := bool(_cfg["mita_shadows"])
	_set_shadows_recursive(_mita, GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)


func _set_shadows_recursive(node: Node, setting: int) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).cast_shadow = setting
	for c in node.get_children():
		_set_shadows_recursive(c, setting)


func _apply_latency_upscaling() -> void:
	var fps_val := float(FPS_OPTIONS[clampi(int(_cfg["fps_idx"]), 0, FPS_OPTIONS.size() - 1)])
	if Engine.has_singleton(SINGLETON_LU):
		var lu := Engine.get_singleton(SINGLETON_LU)
		lu.set("reflex_mode", clampi(int(_cfg["reflex_mode"]), 0, 2))
		lu.set("reflex_fps_limit", fps_val)
		lu.set("overlay_visible", bool(_cfg["overlay"]))
		var didx := clampi(int(_cfg["dlss_idx"]), 0, 6)
		lu.set("dlss_enabled", didx > 0)
		if didx > 0:
			lu.set("dlss_quality", didx - 1) # 0 Auto, 1 DLAA, 2 Quality, 3 Balanced, 4 Perf, 5 Ultra Perf
		lu.set("dlss_preset", clampi(int(_cfg["dlss_preset"]), 0, 4))
		if bool(lu.call("is_reflex_supported")):
			Engine.max_fps = 0
		else:
			Engine.max_fps = int(fps_val)
	else:
		Engine.max_fps = int(fps_val)


func _apply_shadow_quality() -> void:
	var q := clampi(int(_cfg["shadow_quality"]), 0, 3)
	var dir_sizes := [1024, 2048, 2048, 4096]
	var filter_q := [
		RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		RenderingServer.SHADOW_QUALITY_SOFT_ULTRA,
	]
	RenderingServer.directional_shadow_atlas_set_size(dir_sizes[q], false)
	RenderingServer.directional_soft_shadow_filter_set_quality(filter_q[q])
	RenderingServer.positional_soft_shadow_filter_set_quality(filter_q[q])
	if _sun:
		_sun.light_angular_distance = 0.0
		_sun.shadow_blur = [0.8, 1.1, 1.5, 1.8][q]
	if _electricity:
		for room_list in _electricity.get("_room_lights").values() if _electricity.get("_room_lights") is Dictionary else []:
			for entry in room_list:
				var l := entry.get("light") as Light3D
				if l and l.shadow_enabled:
					l.shadow_blur = [0.8, 1.1, 1.5, 1.8][q]


func _apply_environment_fx() -> void:
	if not _env:
		return
	var sq := clampi(int(_cfg["ssao_quality"]), 0, 3)
	_env.ssao_enabled = sq > 0
	if sq > 0:
		var rs_modes: Array[RenderingServer.EnvironmentSSAOQuality] = [
			RenderingServer.ENV_SSAO_QUALITY_VERY_LOW,
			RenderingServer.ENV_SSAO_QUALITY_LOW,
			RenderingServer.ENV_SSAO_QUALITY_MEDIUM,
			RenderingServer.ENV_SSAO_QUALITY_HIGH,
		]
		RenderingServer.environment_set_ssao_quality(rs_modes[sq], sq < 3, 0.5, 2, 50.0, 300.0)
	_env.ssil_enabled = bool(_cfg["ssil"])
	_env.ssr_enabled = bool(_cfg["ssr"])


func _apply_aa_and_scale() -> void:
	var vp := get_viewport()
	if not vp:
		return
	var dlss_on := _is_dlss_available() and int(_cfg["dlss_idx"]) > 0
	if dlss_on:
		vp.msaa_3d = Viewport.MSAA_DISABLED
		return
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	var scale_f := float(_cfg["render_scale"]) / 100.0
	if bool(_cfg["fullscreen"]):
		var ridx := clampi(int(_cfg["res_idx"]), 0, RES_SIZES.size() - 1)
		var target_sz: Vector2i = RES_SIZES[ridx]
		var scr_h := maxi(DisplayServer.screen_get_size(DisplayServer.window_get_current_screen()).y, 720)
		if target_sz != Vector2i.ZERO:
			scale_f *= clampf(float(target_sz.y) / float(scr_h), 0.35, 1.0)
	vp.scaling_3d_scale = clampf(scale_f, 0.35, 1.5)
	var aa := clampi(int(_cfg["aa_mode"]), 0, 4)
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa == 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = (aa == 2)
	if aa == 3:
		vp.msaa_3d = Viewport.MSAA_2X
	elif aa == 4:
		vp.msaa_3d = Viewport.MSAA_4X
	else:
		vp.msaa_3d = Viewport.MSAA_DISABLED


func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) != OK:
		return
	for k in _cfg:
		if cf.has_section_key("settings", k):
			_cfg[k] = cf.get_value("settings", k)


func _save_settings() -> void:
	var cf := ConfigFile.new()
	for k in _cfg:
		cf.set_value("settings", k, _cfg[k])
	cf.save(SETTINGS_PATH)
