class_name RecorderProp
extends Node3D

const RECORDER_GLB := preload("res://assets/recorder.glb")
const CASSETTE_GLB := preload("res://assets/cassette.glb")
const SFX_RECORDER_CLICK := "res://assets/audio/recorder_click.ogg"
const PREFS_PATH := "user://recorder_prefs.json"

const LOCAL_TRACKS := [
	{"id": "local_0", "title": "Afternoon in Mita's Room", "artist": "MiSide OST", "album": "Cassette Side A", "duration": 0.0, "cover_id": "", "local_path": "res://assets/audio/track_ambient_day.ogg"},
	{"id": "local_1", "title": "Soft Static Daydream", "artist": "MiSide OST", "album": "Cassette Side A", "duration": 0.0, "cover_id": "", "local_path": "res://assets/audio/track_ambient_scene2.ogg"},
	{"id": "local_2", "title": "Menu Waltz", "artist": "MiSide OST", "album": "Cassette Side B", "duration": 0.0, "cover_id": "", "local_path": "res://assets/audio/track_menu.ogg"},
	{"id": "local_3", "title": "Arcade Cartridge", "artist": "MiSide OST", "album": "Cassette Side B", "duration": 0.0, "cover_id": "", "local_path": "res://assets/audio/track_game.ogg"},
	{"id": "local_4", "title": "Alternative Tape", "artist": "MiSide OST", "album": "Bonus Track", "duration": 0.0, "cover_id": "", "local_path": "res://assets/audio/track_menu_alt.ogg"},
]

var _music_bus: SpatialMusicBus
var _nav: NavidromeClient
var _panel: RecorderPanel
var _player3d: AudioStreamPlayer3D
var _latch_audio: AudioStreamPlayer3D
var _latch_stream: AudioStream
var _tape_prop: Node3D

var _queue := []
var _playlists := []
var _cur_idx := 0
var _volume := 0.75
var _shuffle := false
var _loop_one := false
var _is_playing := false
var _is_loading := false
var _paused_pos := 0.0
var _cur_dur := 0.0
var _active_stream_id := ""
var _cur_view := "queue"


func _ready() -> void:
	_music_bus = SpatialMusicBus.new()
	_music_bus.ensure_bus()

	_load_prefs()
	_build_visuals()
	_build_audio()
	_build_navidrome()
	_build_ui()
	_init_local_queue()


func _exit_tree() -> void:
	if _player3d:
		_player3d.stop()
		_player3d.stream = null
	if _latch_audio:
		_latch_audio.stop()
		_latch_audio.stream = null
	_latch_stream = null


func _build_visuals() -> void:
	if RECORDER_GLB:
		var rec := RECORDER_GLB.instantiate() as Node3D
		rec.name = "RecorderMesh"
		add_child(rec)
	if CASSETTE_GLB:
		_tape_prop = CASSETTE_GLB.instantiate() as Node3D
		_tape_prop.name = "CassetteTape"
		_tape_prop.position = Vector3(0.47, 0.002, 0.04)
		_tape_prop.rotation_degrees = Vector3(0.0, -24.0, 0.0)
		add_child(_tape_prop)

	var body := StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.84, 0.56, 0.30)
	col.shape = box
	col.position = Vector3(0.0, 0.25, 0.0)
	body.add_child(col)
	add_child(body)


func _build_audio() -> void:
	_player3d = AudioStreamPlayer3D.new()
	_player3d.position = Vector3(0.0, 0.24, 0.08)
	_player3d.bus = SpatialMusicBus.BUS_NAME
	_player3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_player3d.unit_size = 2.8
	_player3d.max_distance = 22.0
	_player3d.panning_strength = 1.25
	_player3d.volume_db = _vol_to_db(_volume)
	_player3d.finished.connect(_on_track_finished)
	add_child(_player3d)

	_latch_audio = AudioStreamPlayer3D.new()
	_latch_audio.position = Vector3(0.0, 0.24, 0.08)
	_latch_audio.volume_db = -8.0
	_latch_audio.max_distance = 6.0
	add_child(_latch_audio)
	if ResourceLoader.exists(SFX_RECORDER_CLICK):
		_latch_stream = load(SFX_RECORDER_CLICK) as AudioStream


func _build_navidrome() -> void:
	_nav = NavidromeClient.new()
	add_child(_nav)
	_nav.status_changed.connect(func(online: bool, msg: String) -> void:
		if _panel:
			_panel.set_badge("NAVIDROME" if online else ("LOCAL OST — " + msg if _nav.has_config() else "LOCAL OST"),
				MisideTheme.STATUS_ONLINE if online else MisideTheme.TEXT_MUTED)
	)
	_nav.songs_received.connect(func(kind: String, songs: Array) -> void:
		if not songs.is_empty():
			_queue = songs
			_cur_idx = 0
			if _panel and (_cur_view == kind or _cur_view == "random"):
				_panel.set_track_list(_queue, _cur_idx, false)
	)
	_nav.playlists_received.connect(func(pls: Array) -> void:
		_playlists = pls
		if _panel and _cur_view == "playlists":
			_panel.set_track_list(_playlists, -1, true)
	)
	_nav.cover_ready.connect(func(cid: String, tex: Texture2D) -> void:
		var tr := _current_track()
		if _panel and str(tr.get("cover_id", "")) == cid:
			_panel.set_album_art(tex)
	)
	_nav.stream_ready.connect(func(sid: String, stream: AudioStream) -> void:
		if sid != _active_stream_id:
			return
		_is_loading = false
		_start_stream(stream, 0.0)
	)
	_nav.stream_failed.connect(func(sid: String, reason: String) -> void:
		if sid != _active_stream_id:
			return
		_is_loading = false
		_is_playing = false
		if _panel:
			_panel.set_badge("ERR: " + reason, MisideTheme.ACCENT_PINK)
	)
	_nav.ping()


func _build_ui() -> void:
	_panel = RecorderPanel.new()
	_panel.anchor_node = self
	_panel.anchor_offset = Vector3(0.0, 0.42, 0.0)
	_panel.mount_on_canvas(self)
	_panel.set_volume_linear(_volume, false)
	_panel.set_navidrome_fields(_nav.server_url, _nav.username, _nav.password)

	_panel.play_pause_pressed.connect(toggle_play_pause)
	_panel.next_pressed.connect(next_track)
	_panel.prev_pressed.connect(prev_track)
	_panel.shuffle_toggled.connect(func(on: bool) -> void: _shuffle = on)
	_panel.loop_toggled.connect(func(on: bool) -> void: _loop_one = on)
	_panel.seek_requested.connect(seek_to)
	_panel.volume_changed.connect(func(v: float) -> void:
		_volume = v
		if _player3d:
			_player3d.volume_db = _vol_to_db(v)
		_save_prefs()
	)
	_panel.track_selected.connect(play_index)
	_panel.tab_requested.connect(_on_tab_requested)
	_panel.playlist_requested.connect(func(pl_id: String) -> void:
		_cur_view = "playlist"
		_nav.fetch_playlist_songs(pl_id)
	)
	_panel.search_requested.connect(func(q: String) -> void:
		_cur_view = "search"
		_nav.search_songs(q)
	)
	_panel.navidrome_saved.connect(func(u: String, usr: String, pw: String) -> void:
		_nav.save_config(u, usr, pw)
	)


func _init_local_queue() -> void:
	_queue = []
	for t in LOCAL_TRACKS:
		var item: Dictionary = t.duplicate()
		if ResourceLoader.exists(item["local_path"]):
			var st := load(item["local_path"]) as AudioStream
			if st:
				item["duration"] = st.get_length()
		_queue.append(item)
	_cur_idx = 0
	_update_panel_metadata()
	_panel.set_track_list(_queue, _cur_idx, false)


func get_prompt() -> String:
	var tr := _current_track()
	if _is_playing and not tr.is_empty():
		return "[E] Cassette Deck (%s)" % str(tr["title"])
	return "[E] Open Cassette Deck"


func interact() -> void:
	_play_latch()
	if _panel.is_panel_open():
		_panel.close_panel()
	else:
		_panel.open_panel()


func interact_from(_actor: Node) -> void:
	interact()


func update_spatial_acoustics(delta: float, room: String, open_km: bool, open_mb: bool, open_bt: bool) -> void:
	if _music_bus:
		_music_bus.update_acoustics(delta, room, open_km, open_mb, open_bt)


func _process(delta: float) -> void:
	if _is_playing and _tape_prop:
		_tape_prop.rotate_y(delta * 0.65)
	if _panel and _panel.is_panel_open():
		var pos := _player3d.get_playback_position() if (_player3d and _player3d.playing) else _paused_pos
		_panel.set_playback_state(_is_playing, _is_loading, pos, _cur_dur)
		_panel.update_visualizer(_music_bus.get_spectrum_bars(8), delta)


func toggle_play_pause() -> void:
	_play_latch()
	if _is_playing:
		_paused_pos = _player3d.get_playback_position() if _player3d.playing else 0.0
		_player3d.stop()
		_is_playing = false
	else:
		if _player3d.stream and _active_stream_id == str(_current_track().get("id", "")):
			_player3d.play(_paused_pos)
			_is_playing = true
		else:
			play_index(_cur_idx)


func play_index(idx: int) -> void:
	if _queue.is_empty():
		return
	_cur_idx = posmod(idx, _queue.size())
	var tr := _current_track()
	_active_stream_id = str(tr.get("id", ""))
	_paused_pos = 0.0
	_cur_dur = float(tr.get("duration", 0.0))
	_update_panel_metadata()
	if _cur_view != "playlists":
		_panel.set_track_list(_queue, _cur_idx, false)

	var lpath := str(tr.get("local_path", ""))
	if not lpath.is_empty() and ResourceLoader.exists(lpath):
		var st := load(lpath) as AudioStream
		if st:
			_start_stream(st, 0.0)
			return

	_player3d.stop()
	_is_playing = false
	_is_loading = true
	_nav.fetch_audio_stream(_active_stream_id)


func next_track() -> void:
	if _queue.is_empty():
		return
	var next_i := randi() % _queue.size() if (_shuffle and _queue.size() > 1) else _cur_idx + 1
	play_index(next_i)


func prev_track() -> void:
	if _queue.is_empty():
		return
	if _player3d and _player3d.playing and _player3d.get_playback_position() > 3.0:
		seek_to(0.0)
		return
	play_index(_cur_idx - 1)


func seek_to(seconds: float) -> void:
	if not _player3d or not _player3d.stream:
		return
	var target := clampf(seconds, 0.0, maxf(_cur_dur - 0.1, 0.0))
	_paused_pos = target
	if _is_playing:
		_player3d.play(target)


func _start_stream(stream: AudioStream, from_pos: float) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = false
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = false
	_player3d.stream = stream
	_cur_dur = stream.get_length() if stream.get_length() > 0.0 else _cur_dur
	_player3d.play(from_pos)
	_is_playing = true
	_is_loading = false
	_update_panel_metadata()


func _on_track_finished() -> void:
	if _is_playing:
		if _loop_one:
			play_index(_cur_idx)
		else:
			next_track()


func _on_tab_requested(tab_name: String) -> void:
	_cur_view = tab_name
	match tab_name:
		"queue":
			_init_local_queue()
		"random":
			if _nav.has_config():
				_nav.fetch_random_songs(24)
			else:
				_panel.set_track_list([], -1, false)
		"playlists":
			if _nav.has_config():
				if _playlists.is_empty():
					_nav.fetch_playlists()
				else:
					_panel.set_track_list(_playlists, -1, true)
			else:
				_panel.set_track_list([], -1, true)
		"search":
			_panel.set_track_list([], -1, false)


func _update_panel_metadata() -> void:
	var tr := _current_track()
	if tr.is_empty():
		return
	var cid := str(tr.get("cover_id", ""))
	_panel.set_track_info(str(tr["title"]), str(tr["artist"]), str(tr.get("album", "")), _cur_dur, null)
	if not cid.is_empty():
		_nav.fetch_cover_art(cid)


func _current_track() -> Dictionary:
	if _cur_idx >= 0 and _cur_idx < _queue.size():
		return _queue[_cur_idx]
	return {}


func _play_latch() -> void:
	if _latch_audio and _latch_stream:
		_latch_audio.stream = _latch_stream
		_latch_audio.play()


func _vol_to_db(v: float) -> float:
	return -80.0 if v <= 0.005 else clampf(linear_to_db(v), -40.0, 0.0)


func _load_prefs() -> void:
	if FileAccess.file_exists(PREFS_PATH):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PREFS_PATH))
		if d is Dictionary:
			_volume = clampf(float(d.get("volume", 0.75)), 0.0, 1.0)


func _save_prefs() -> void:
	var f := FileAccess.open(PREFS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"volume": _volume}))


# Public helpers so Mita (the voice agent) can run the deck.
func is_playing() -> bool:
	return _is_playing


func track_titles() -> Array:
	var out: Array = []
	for t in _queue:
		out.append(str((t as Dictionary).get("title", "")))
	return out


func current_title() -> String:
	return str(_current_track().get("title", "the cassette"))
