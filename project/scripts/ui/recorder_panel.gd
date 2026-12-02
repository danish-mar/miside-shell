class_name RecorderPanel
extends MisidePanel

signal play_pause_pressed
signal next_pressed
signal prev_pressed
signal shuffle_toggled(enabled: bool)
signal loop_toggled(enabled: bool)
signal seek_requested(seconds: float)
signal volume_changed(linear_vol: float)
signal track_selected(index: int)
signal tab_requested(tab_name: String)
signal playlist_requested(playlist_id: String)
signal search_requested(query: String)
signal navidrome_saved(url: String, user: String, password: String)


class SpectrumViz extends Control:
	var bars := PackedFloat32Array([0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1])

	func _init() -> void:
		custom_minimum_size = Vector2(0.0, 22.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func set_levels(levels: PackedFloat32Array, delta: float) -> void:
		if bars.size() != levels.size():
			bars.resize(levels.size())
		for i in range(levels.size()):
			var target := levels[i]
			var rate := 22.0 if target > bars[i] else 8.0
			bars[i] = lerpf(bars[i], target, 1.0 - exp(-rate * delta))
		queue_redraw()

	func _draw() -> void:
		var n := bars.size()
		if n <= 0:
			return
		var gap := 4.0
		var bw := maxf((size.x - gap * float(n - 1)) / float(n), 3.0)
		for i in range(n):
			var h := maxf(3.0, bars[i] * (size.y - 2.0))
			var x := float(i) * (bw + gap)
			var y := size.y - h
			var col := MisideTheme.TEXT_ROSE.lerp(MisideTheme.ACCENT_PINK, bars[i])
			var sb := StyleBoxFlat.new()
			sb.bg_color = col
			sb.set_corner_radius_all(2)
			draw_style_box(sb, Rect2(x, y, bw, h))


var _gear_btn: MisideIconButton
var _art_tex: TextureRect
var _spinner_tex: TextureRect
var _default_art: Texture2D
var _title_lbl: Label
var _artist_lbl: Label
var _viz: SpectrumViz
var _time_cur_lbl: Label
var _time_tot_lbl: Label
var _seek_slider: MisideSlider
var _play_btn: MisideIconButton
var _shuffle_btn: MisideIconButton
var _loop_btn: MisideIconButton
var _mute_btn: MisideIconButton
var _vol_slider: MisideSlider
var _vol_lbl: Label

var _tabs_box: HBoxContainer
var _tab_btns := {}
var _search_row: HBoxContainer
var _search_edit: LineEdit
var _list_box: VBoxContainer
var _settings_box: VBoxContainer
var _url_edit: LineEdit
var _user_edit: LineEdit
var _pass_edit: LineEdit

var _duration := 0.0
var _position := 0.0
var _is_playing := false
var _is_loading := false
var _shuffle_on := false
var _loop_on := false
var _volume := 0.75
var _muted := false
var _pre_mute_vol := 0.75
var _current_tab := "queue"


func _init() -> void:
	super._init("CASSETTE DECK", 436.0)
	_build_contents()


func _build_contents() -> void:
	_gear_btn = MisideIconButton.new(MisideIconButton.Glyph.GEAR, Vector2(36, 36), false, "Navidrome Settings")
	_gear_btn.pressed.connect(_toggle_settings)
	_header_actions.add_child(_gear_btn)

	if ResourceLoader.exists(MisideTheme.TEX_MITA_ICON):
		_default_art = load(MisideTheme.TEX_MITA_ICON) as Texture2D

	# Now Playing Card (concentric radius 8px inside 16px panel)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", MisideTheme.make_box(
		MisideTheme.SURFACE_CARD, MisideTheme.HAIRLINE_LIGHT, MisideTheme.RADIUS_INNER, 1, 12, 12
	))
	_body_box.add_child(card)

	var np_row := HBoxContainer.new()
	np_row.add_theme_constant_override("separation", 12)
	card.add_child(np_row)

	var art_frame := PanelContainer.new()
	art_frame.custom_minimum_size = Vector2(88, 88)
	art_frame.clip_contents = true
	art_frame.add_theme_stylebox_override("panel", MisideTheme.make_box(
		Color(0.11, 0.02, 0.12, 0.95), MisideTheme.BORDER_SUBTLE, 6, 1, 2, 2
	))
	np_row.add_child(art_frame)

	var art_stack := Control.new()
	art_stack.custom_minimum_size = Vector2(82, 82)
	art_frame.add_child(art_stack)

	_art_tex = TextureRect.new()
	_art_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_tex.texture = _default_art
	art_stack.add_child(_art_tex)

	_spinner_tex = TextureRect.new()
	_spinner_tex.set_anchors_preset(Control.PRESET_CENTER)
	_spinner_tex.custom_minimum_size = Vector2(36, 36)
	_spinner_tex.position = Vector2(-18, -18)
	_spinner_tex.pivot_offset = Vector2(18, 18)
	_spinner_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_spinner_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists(MisideTheme.TEX_SPINNER):
		_spinner_tex.texture = load(MisideTheme.TEX_SPINNER) as Texture2D
	_spinner_tex.modulate = MisideTheme.ACCENT_PINK
	_spinner_tex.visible = false
	art_stack.add_child(_spinner_tex)

	var info_col := VBoxContainer.new()
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_col.add_theme_constant_override("separation", 4)
	np_row.add_child(info_col)

	_title_lbl = MisideTheme.style_label(Label.new(), 17, MisideTheme.TEXT_PRIMARY)
	_title_lbl.text = "No Track Loaded"
	_title_lbl.clip_text = true
	_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_col.add_child(_title_lbl)

	_artist_lbl = MisideTheme.style_label(Label.new(), 12, MisideTheme.TEXT_ROSE)
	_artist_lbl.text = "MiSide Cassette Deck"
	_artist_lbl.clip_text = true
	_artist_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_col.add_child(_artist_lbl)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info_col.add_child(spacer)

	_viz = SpectrumViz.new()
	info_col.add_child(_viz)

	# Seek Bar + Tabular Timestamps
	var seek_row := HBoxContainer.new()
	seek_row.add_theme_constant_override("separation", MisideTheme.SPACE_MD)
	_body_box.add_child(seek_row)

	_time_cur_lbl = MisideTheme.style_label(Label.new(), 12, MisideTheme.TEXT_MUTED, true)
	_time_cur_lbl.custom_minimum_size = Vector2(40, 0)
	_time_cur_lbl.text = "00:00"
	seek_row.add_child(_time_cur_lbl)

	_seek_slider = MisideSlider.new(20.0)
	_seek_slider.scrub_ended.connect(func(v: float) -> void:
		if _duration > 0.0:
			seek_requested.emit(v * _duration)
	)
	_seek_slider.value_changed.connect(func(v: float) -> void:
		if _seek_slider.dragging and _duration > 0.0:
			_time_cur_lbl.text = _fmt_time(v * _duration)
	)
	seek_row.add_child(_seek_slider)

	_time_tot_lbl = MisideTheme.style_label(Label.new(), 12, MisideTheme.TEXT_MUTED, true)
	_time_tot_lbl.custom_minimum_size = Vector2(40, 0)
	_time_tot_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_time_tot_lbl.text = "00:00"
	seek_row.add_child(_time_tot_lbl)

	# Transport Row (centered, zero-bounce clicks)
	var trans_row := HBoxContainer.new()
	trans_row.alignment = BoxContainer.ALIGNMENT_CENTER
	trans_row.add_theme_constant_override("separation", 12)
	_body_box.add_child(trans_row)

	_shuffle_btn = MisideIconButton.new(MisideIconButton.Glyph.SHUFFLE, Vector2(36, 36), false, "Shuffle")
	_shuffle_btn.pressed.connect(func() -> void:
		_shuffle_on = not _shuffle_on
		_shuffle_btn.set_active(_shuffle_on)
		MisideTheme.play_click(_ui_audio, true)
		shuffle_toggled.emit(_shuffle_on)
	)
	trans_row.add_child(_shuffle_btn)

	var prev_btn := MisideIconButton.new(MisideIconButton.Glyph.PREV, Vector2(40, 40), false, "Previous Track")
	prev_btn.pressed.connect(func() -> void:
		MisideTheme.play_click(_ui_audio, false)
		prev_pressed.emit()
	)
	trans_row.add_child(prev_btn)

	_play_btn = MisideIconButton.new(MisideIconButton.Glyph.PLAY, Vector2(48, 48), true, "Play / Pause")
	_play_btn.pressed.connect(func() -> void:
		MisideTheme.play_click(_ui_audio, false)
		play_pause_pressed.emit()
	)
	trans_row.add_child(_play_btn)

	var next_btn := MisideIconButton.new(MisideIconButton.Glyph.NEXT, Vector2(40, 40), false, "Next Track")
	next_btn.pressed.connect(func() -> void:
		MisideTheme.play_click(_ui_audio, false)
		next_pressed.emit()
	)
	trans_row.add_child(next_btn)

	_loop_btn = MisideIconButton.new(MisideIconButton.Glyph.LOOP, Vector2(36, 36), false, "Loop Current Track")
	_loop_btn.pressed.connect(func() -> void:
		_loop_on = not _loop_on
		_loop_btn.set_active(_loop_on)
		MisideTheme.play_click(_ui_audio, true)
		loop_toggled.emit(_loop_on)
	)
	trans_row.add_child(_loop_btn)

	# Volume Control Row (Mute, -, Slider, +, tabular %)
	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", MisideTheme.SPACE_SM)
	_body_box.add_child(vol_row)

	_mute_btn = MisideIconButton.new(MisideIconButton.Glyph.UNMUTE, Vector2(32, 32), false, "Mute / Unmute")
	_mute_btn.pressed.connect(_toggle_mute)
	vol_row.add_child(_mute_btn)

	var vol_down := MisideIconButton.new(MisideIconButton.Glyph.VOL_DOWN, Vector2(32, 32), false, "Volume Down")
	vol_down.pressed.connect(func() -> void: set_volume_linear(_volume - 0.1, true))
	vol_row.add_child(vol_down)

	_vol_slider = MisideSlider.new(20.0)
	_vol_slider.value = _volume
	_vol_slider.value_changed.connect(func(v: float) -> void: set_volume_linear(v, true))
	vol_row.add_child(_vol_slider)

	var vol_up := MisideIconButton.new(MisideIconButton.Glyph.VOL_UP, Vector2(32, 32), false, "Volume Up")
	vol_up.pressed.connect(func() -> void: set_volume_linear(_volume + 0.1, true))
	vol_row.add_child(vol_up)

	_vol_lbl = MisideTheme.style_label(Label.new(), 12, MisideTheme.TEXT_ROSE, true)
	_vol_lbl.custom_minimum_size = Vector2(38, 0)
	_vol_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_vol_lbl.text = "75%"
	vol_row.add_child(_vol_lbl)

	# Navidrome Settings Drawer (collapsed by default)
	_build_settings_drawer()

	# Library Browser Tabs + Scrollable List
	_tabs_box = HBoxContainer.new()
	_tabs_box.add_theme_constant_override("separation", MisideTheme.SPACE_SM)
	_body_box.add_child(_tabs_box)

	for t in [["queue", "CASSETTE"], ["random", "NAVIDROME"], ["playlists", "PLAYLISTS"], ["search", "SEARCH"]]:
		var key: String = t[0]
		var label_txt: String = t[1]
		var tb := Button.new()
		tb.text = label_txt
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.custom_minimum_size = Vector2(0, 28)
		tb.focus_mode = Control.FOCUS_NONE
		tb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var f := MisideTheme.get_font()
		if f: tb.add_theme_font_override("font", f)
		tb.add_theme_font_size_override("font_size", 11)
		tb.pressed.connect(func() -> void: _select_tab(key))
		_tabs_box.add_child(tb)
		_tab_btns[key] = tb

	_search_row = HBoxContainer.new()
	_search_row.add_theme_constant_override("separation", MisideTheme.SPACE_SM)
	_search_row.visible = false
	_body_box.add_child(_search_row)

	_search_edit = MisideTheme.style_line_edit(LineEdit.new(), 12)
	_search_edit.placeholder_text = "Search Navidrome songs or artists..."
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.text_submitted.connect(func(q: String) -> void: search_requested.emit(q))
	_search_row.add_child(_search_edit)

	var go_btn := Button.new()
	go_btn.text = "GO"
	go_btn.custom_minimum_size = Vector2(44, 28)
	go_btn.focus_mode = Control.FOCUS_NONE
	go_btn.add_theme_stylebox_override("normal", MisideTheme.make_box(MisideTheme.SURFACE_HOVER, MisideTheme.BORDER_BRIGHT, 6, 1, 8, 4))
	go_btn.pressed.connect(func() -> void: search_requested.emit(_search_edit.text))
	_search_row.add_child(go_btn)

	var list_panel := PanelContainer.new()
	list_panel.add_theme_stylebox_override("panel", MisideTheme.make_box(
		Color(0.10, 0.015, 0.11, 0.72), MisideTheme.BORDER_SUBTLE, MisideTheme.RADIUS_INNER, 1, 6, 6
	))
	_body_box.add_child(list_panel)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 128)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_panel.add_child(scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 4)
	scroll.add_child(_list_box)

	_refresh_tab_styles()


func _build_settings_drawer() -> void:
	_settings_box = VBoxContainer.new()
	_settings_box.visible = false
	_settings_box.add_theme_constant_override("separation", 6)
	_body_box.add_child(_settings_box)

	var hdr := MisideTheme.style_label(Label.new(), 11, MisideTheme.TEXT_ROSE)
	hdr.text = "NAVIDROME SERVER (OpenSubsonic)"
	_settings_box.add_child(hdr)

	_url_edit = MisideTheme.style_line_edit(LineEdit.new(), 12)
	_url_edit.placeholder_text = "http://localhost:4533"
	_settings_box.add_child(_url_edit)

	var creds := HBoxContainer.new()
	creds.add_theme_constant_override("separation", 6)
	_settings_box.add_child(creds)

	_user_edit = MisideTheme.style_line_edit(LineEdit.new(), 12)
	_user_edit.placeholder_text = "Username"
	_user_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	creds.add_child(_user_edit)

	_pass_edit = MisideTheme.style_line_edit(LineEdit.new(), 12)
	_pass_edit.placeholder_text = "Password"
	_pass_edit.secret = true
	_pass_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	creds.add_child(_pass_edit)

	var save_btn := Button.new()
	save_btn.text = "SAVE & CONNECT"
	save_btn.custom_minimum_size = Vector2(0, 30)
	save_btn.focus_mode = Control.FOCUS_NONE
	save_btn.add_theme_stylebox_override("normal", MisideTheme.make_box(MisideTheme.ACCENT_PINK, MisideTheme.BORDER_BRIGHT, 6, 1, 8, 4))
	save_btn.add_theme_color_override("font_color", Color(0.12, 0.02, 0.14))
	save_btn.pressed.connect(func() -> void:
		MisideTheme.play_click(_ui_audio, false)
		navidrome_saved.emit(_url_edit.text, _user_edit.text, _pass_edit.text)
		_toggle_settings()
	)
	_settings_box.add_child(save_btn)


func _toggle_settings() -> void:
	_settings_box.visible = not _settings_box.visible
	_gear_btn.set_active(_settings_box.visible)
	MisideTheme.play_click(_ui_audio, true)
	reset_size()


func _select_tab(key: String) -> void:
	_current_tab = key
	_search_row.visible = (key == "search")
	_refresh_tab_styles()
	MisideTheme.play_click(_ui_audio, true)
	tab_requested.emit(key)


func _refresh_tab_styles() -> void:
	for k in _tab_btns:
		var b: Button = _tab_btns[k]
		var on: bool = (k == _current_tab)
		b.add_theme_stylebox_override("normal", MisideTheme.make_box(
			MisideTheme.SURFACE_HOVER if on else MisideTheme.SURFACE_CARD,
			MisideTheme.BORDER_BRIGHT if on else MisideTheme.BORDER_SUBTLE,
			6, 1, 8, 4
		))
		b.add_theme_color_override("font_color", MisideTheme.TEXT_PRIMARY if on else MisideTheme.TEXT_MUTED)


func set_navidrome_fields(url: String, user: String, pass_str: String) -> void:
	_url_edit.text = url
	_user_edit.text = user
	_pass_edit.text = pass_str


func set_track_info(title: String, artist: String, album: String, duration: float, cover: Texture2D = null) -> void:
	_title_lbl.text = title
	_artist_lbl.text = artist if album.is_empty() else "%s — %s" % [artist, album]
	_duration = maxf(duration, 0.0)
	_time_tot_lbl.text = _fmt_time(_duration)
	_art_tex.texture = cover if cover else _default_art


func set_album_art(cover: Texture2D) -> void:
	_art_tex.texture = cover if cover else _default_art


func set_playback_state(playing: bool, loading: bool, pos_sec: float, dur_sec: float) -> void:
	_is_playing = playing
	_is_loading = loading
	_play_btn.set_glyph(MisideIconButton.Glyph.PAUSE if playing else MisideIconButton.Glyph.PLAY)
	_spinner_tex.visible = loading
	_duration = maxf(dur_sec, _duration)
	_position = pos_sec
	_time_tot_lbl.text = _fmt_time(_duration)
	if not _seek_slider.dragging:
		_time_cur_lbl.text = _fmt_time(_position)
		_seek_slider.value = (_position / _duration) if _duration > 0.01 else 0.0


func set_volume_linear(vol: float, emit_sig: bool) -> void:
	_volume = clampf(vol, 0.0, 1.0)
	_muted = (_volume <= 0.001)
	if not _muted:
		_pre_mute_vol = _volume
	_vol_slider.value = _volume
	_vol_lbl.text = "%d%%" % int(roundf(_volume * 100.0))
	_mute_btn.set_glyph(MisideIconButton.Glyph.MUTE if _muted else MisideIconButton.Glyph.UNMUTE)
	if emit_sig:
		volume_changed.emit(_volume)


func _toggle_mute() -> void:
	MisideTheme.play_click(_ui_audio, true)
	if _muted:
		set_volume_linear(maxf(_pre_mute_vol, 0.35), true)
	else:
		_pre_mute_vol = maxf(_volume, 0.35)
		set_volume_linear(0.0, true)


func set_track_list(items: Array, active_idx: int = -1, is_playlists: bool = false) -> void:
	for c in _list_box.get_children():
		c.queue_free()
	if items.is_empty():
		var empty_lbl := MisideTheme.style_label(Label.new(), 12, MisideTheme.TEXT_MUTED)
		empty_lbl.text = "No items yet — check Navidrome connection or pick Cassette."
		_list_box.add_child(empty_lbl)
		return
	for i in range(items.size()):
		var it: Dictionary = items[i]
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 30)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var f := MisideTheme.get_font()
		if f: btn.add_theme_font_override("font", f)
		btn.add_theme_font_size_override("font_size", 12)
		var active := (not is_playlists and i == active_idx)
		btn.add_theme_stylebox_override("normal", MisideTheme.make_box(
			MisideTheme.ACCENT_SOFT if active else MisideTheme.SURFACE_CARD,
			MisideTheme.BORDER_BRIGHT if active else Color(0, 0, 0, 0),
			6, 1, 8, 4
		))
		btn.add_theme_stylebox_override("hover", MisideTheme.make_box(
			MisideTheme.SURFACE_HOVER, MisideTheme.BORDER_SUBTLE, 6, 1, 8, 4
		))
		btn.add_theme_color_override("font_color", MisideTheme.TEXT_PRIMARY if active else MisideTheme.TEXT_ROSE)

		if is_playlists:
			var pl_id := str(it.get("id", ""))
			var cnt := int(it.get("songCount", 0))
			btn.text = "%s  (%d tracks)" % [str(it.get("name", "Playlist")), cnt]
			btn.pressed.connect(func() -> void:
				MisideTheme.play_click(_ui_audio, false)
				playlist_requested.emit(pl_id)
			)
		else:
			var dur_s := _fmt_time(float(it.get("duration", 0.0)))
			var title := str(it.get("title", "Track"))
			var artist := str(it.get("artist", ""))
			btn.text = "%s — %s  [%s]" % [title, artist, dur_s] if not artist.is_empty() else "%s  [%s]" % [title, dur_s]
			btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			var idx := i
			btn.pressed.connect(func() -> void:
				MisideTheme.play_click(_ui_audio, false)
				track_selected.emit(idx)
			)
		_list_box.add_child(btn)


func update_visualizer(levels: PackedFloat32Array, delta: float) -> void:
	if _viz and visible:
		_viz.set_levels(levels, delta)
	if _spinner_tex and _spinner_tex.visible:
		_spinner_tex.rotation += delta * 4.5


func _fmt_time(sec: float) -> String:
	var s := maxi(0, int(floorf(sec)))
	return "%02d:%02d" % [s / 60, s % 60]
