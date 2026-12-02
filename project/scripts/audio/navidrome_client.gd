class_name NavidromeClient
extends Node

signal status_changed(online: bool, message: String)
signal songs_received(kind: String, songs: Array)
signal playlists_received(playlists: Array)
signal cover_ready(cover_id: String, tex: Texture2D)
signal stream_ready(song_id: String, stream: AudioStream)
signal stream_failed(song_id: String, reason: String)

const CONFIG_USER := "user://navidrome.json"
const CACHE_STREAM_DIR := "user://stream_cache"
const CACHE_COVER_DIR := "user://cover_cache"

var server_url := ""
var username := ""
var password := ""
var is_connected := false

var _cover_mem := {} # cover_id -> Texture2D
var _api_http: HTTPRequest
var _cover_http: HTTPRequest
var _stream_http: HTTPRequest
var _api_queue := []
var _api_busy := false
var _cover_queue := []
var _cover_busy := false
var _active_stream_id := ""


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_STREAM_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_COVER_DIR))

	_api_http = HTTPRequest.new()
	_api_http.timeout = 8.0
	add_child(_api_http)
	_api_http.request_completed.connect(_on_api_done)

	_cover_http = HTTPRequest.new()
	_cover_http.timeout = 8.0
	add_child(_cover_http)
	_cover_http.request_completed.connect(_on_cover_done)

	_stream_http = HTTPRequest.new()
	_stream_http.timeout = 30.0
	add_child(_stream_http)
	_stream_http.request_completed.connect(_on_stream_done)

	load_config()


func has_config() -> bool:
	return not server_url.strip_edges().is_empty() and not username.strip_edges().is_empty()


func load_config() -> void:
	var cfg_paths := [
		CONFIG_USER,
		OS.get_environment("HOME").path_join(".config/miside-shell/navidrome.json"),
	]
	for p in cfg_paths:
		if FileAccess.file_exists(p):
			var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
			if d is Dictionary:
				server_url = str(d.get("url", "")).strip_edges().trim_suffix("/")
				username = str(d.get("user", "")).strip_edges()
				password = str(d.get("password", ""))
				break
	var env_url := OS.get_environment("NAVIDROME_URL").strip_edges().trim_suffix("/")
	var env_user := OS.get_environment("NAVIDROME_USER").strip_edges()
	var env_pass := OS.get_environment("NAVIDROME_PASS")
	if not env_url.is_empty(): server_url = env_url
	if not env_user.is_empty(): username = env_user
	if not env_pass.is_empty(): password = env_pass


func save_config(url: String, user: String, pass_str: String) -> void:
	server_url = url.strip_edges().trim_suffix("/")
	username = user.strip_edges()
	password = pass_str
	var f := FileAccess.open(CONFIG_USER, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"url": server_url, "user": username, "password": password}, "  "))
	ping()


func _build_url(endpoint: String, extra: Dictionary = {}) -> String:
	var salt := "%08x%04x" % [randi(), randi() & 0xFFFF]
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update((password + salt).to_utf8_buffer())
	var token := ctx.finish().hex_encode()
	var parts := PackedStringArray([
		"u=" + username.uri_encode(),
		"t=" + token,
		"s=" + salt,
		"v=1.16.1",
		"c=miside-shell",
		"f=json",
	])
	for k in extra:
		parts.append(str(k) + "=" + str(extra[k]).uri_encode())
	return "%s/rest/%s?%s" % [server_url, endpoint, "&".join(parts)]


func ping() -> void:
	if not has_config():
		is_connected = false
		status_changed.emit(false, "Not configured")
		return
	_enqueue_api("ping", "ping", {})


func fetch_random_songs(count: int = 24) -> void:
	if has_config():
		_enqueue_api("random", "getRandomSongs", {"size": count})


func fetch_playlists() -> void:
	if has_config():
		_enqueue_api("playlists", "getPlaylists", {})


func fetch_playlist_songs(pl_id: String) -> void:
	if has_config():
		_enqueue_api("playlist", "getPlaylist", {"id": pl_id})


func search_songs(query: String) -> void:
	if has_config():
		_enqueue_api("search", "search3", {"query": query, "songCount": 25, "albumCount": 0, "artistCount": 0})


func fetch_cover_art(cover_id: String) -> void:
	if cover_id.is_empty():
		return
	if _cover_mem.has(cover_id):
		cover_ready.emit(cover_id, _cover_mem[cover_id])
		return
	var disk_path := CACHE_COVER_DIR.path_join(cover_id.uri_encode() + ".img")
	if FileAccess.file_exists(disk_path):
		var tex := _load_image_tex(FileAccess.get_file_as_bytes(disk_path))
		if tex:
			_cover_mem[cover_id] = tex
			cover_ready.emit(cover_id, tex)
			return
	if has_config() and not (cover_id in _cover_queue):
		_cover_queue.append(cover_id)
		_pump_cover()


func fetch_audio_stream(song_id: String) -> void:
	if song_id.is_empty():
		return
	var ogg_path := CACHE_STREAM_DIR.path_join(song_id.uri_encode() + ".ogg")
	if FileAccess.file_exists(ogg_path):
		var cached := _load_audio_from_path(ogg_path)
		if cached:
			stream_ready.emit(song_id, cached)
			return
	if not has_config():
		stream_failed.emit(song_id, "No Navidrome config")
		return
	_stream_http.cancel_request()
	_active_stream_id = song_id
	var raw_path := CACHE_STREAM_DIR.path_join(song_id.uri_encode() + ".part")
	_stream_http.download_file = raw_path
	var url := _build_url("stream", {"id": song_id, "format": "ogg", "maxBitRate": 192})
	var err := _stream_http.request(url)
	if err != OK:
		_active_stream_id = ""
		stream_failed.emit(song_id, "HTTP start failed (%d)" % err)


func _enqueue_api(tag: String, endpoint: String, extra: Dictionary) -> void:
	_api_queue.append({"tag": tag, "endpoint": endpoint, "extra": extra})
	_pump_api()


func _pump_api() -> void:
	if _api_busy or _api_queue.is_empty():
		return
	_api_busy = true
	var job: Dictionary = _api_queue[0]
	var err := _api_http.request(_build_url(job["endpoint"], job["extra"]))
	if err != OK:
		_api_queue.pop_front()
		_api_busy = false
		if job["tag"] == "ping":
			is_connected = false
			status_changed.emit(false, "Request error")
		_pump_api()


func _on_api_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var job: Dictionary = _api_queue.pop_front() if not _api_queue.is_empty() else {}
	_api_busy = false
	var tag := str(job.get("tag", ""))

	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		if tag == "ping":
			is_connected = false
			status_changed.emit(false, "Offline (%d)" % code)
		_pump_api()
		return

	var json: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (json is Dictionary):
		_pump_api()
		return
	var sr: Variant = (json as Dictionary).get("subsonic-response", {})
	if not (sr is Dictionary) or str(sr.get("status", "")) != "ok":
		var err_msg := "Auth failed"
		if sr is Dictionary and sr.has("error"):
			err_msg = str((sr["error"] as Dictionary).get("message", err_msg))
		is_connected = false
		status_changed.emit(false, err_msg)
		_pump_api()
		return

	match tag:
		"ping":
			is_connected = true
			status_changed.emit(true, "Navidrome connected")
			fetch_random_songs(24)
			fetch_playlists()
		"random":
			var songs: Array = sr.get("randomSongs", {}).get("song", [])
			songs_received.emit("random", _normalize_songs(songs))
		"playlist":
			var songs: Array = sr.get("playlist", {}).get("entry", [])
			songs_received.emit("playlist", _normalize_songs(songs))
		"search":
			var songs: Array = sr.get("searchResult3", {}).get("song", [])
			songs_received.emit("search", _normalize_songs(songs))
		"playlists":
			var pls: Array = sr.get("playlists", {}).get("playlist", [])
			playlists_received.emit(pls)
	_pump_api()


func _normalize_songs(raw: Array) -> Array:
	var out := []
	for s in raw:
		if not (s is Dictionary):
			continue
		out.append({
			"id": str(s.get("id", "")),
			"title": str(s.get("title", "Unknown Track")),
			"artist": str(s.get("artist", "Unknown Artist")),
			"album": str(s.get("album", "")),
			"duration": float(s.get("duration", 0)),
			"cover_id": str(s.get("coverArt", "")),
			"local_path": "",
		})
	return out


func _pump_cover() -> void:
	if _cover_busy or _cover_queue.is_empty():
		return
	_cover_busy = true
	var cid: String = _cover_queue[0]
	var err := _cover_http.request(_build_url("getCoverArt", {"id": cid, "size": 256}))
	if err != OK:
		_cover_queue.pop_front()
		_cover_busy = false
		_pump_cover()


func _on_cover_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var cid: String = _cover_queue.pop_front() if not _cover_queue.is_empty() else ""
	_cover_busy = false
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and body.size() > 32:
		var tex := _load_image_tex(body)
		if tex:
			_cover_mem[cid] = tex
			var disk_path := CACHE_COVER_DIR.path_join(cid.uri_encode() + ".img")
			var wf := FileAccess.open(disk_path, FileAccess.WRITE)
			if wf:
				wf.store_buffer(body)
			cover_ready.emit(cid, tex)
	_pump_cover()


func _on_stream_done(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	var sid := _active_stream_id
	_active_stream_id = ""
	if sid.is_empty():
		return
	var part_path := CACHE_STREAM_DIR.path_join(sid.uri_encode() + ".part")
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not FileAccess.file_exists(part_path):
		stream_failed.emit(sid, "Download error (%d)" % code)
		return

	var ogg_path := CACHE_STREAM_DIR.path_join(sid.uri_encode() + ".ogg")
	var stream := _load_audio_from_path(part_path)
	if stream:
		DirAccess.rename_absolute(ProjectSettings.globalize_path(part_path), ProjectSettings.globalize_path(ogg_path))
		stream_ready.emit(sid, stream)
		return

	# Transcode FLAC/M4A/etc. fallback to Ogg via ffmpeg if server ignored format=ogg
	var abs_in := ProjectSettings.globalize_path(part_path)
	var abs_out := ProjectSettings.globalize_path(ogg_path)
	var exit_code := OS.execute("ffmpeg", ["-y", "-i", abs_in, "-vn", "-c:a", "libvorbis", "-q:a", "5", abs_out])
	DirAccess.remove_absolute(abs_in)
	if exit_code == 0 and FileAccess.file_exists(ogg_path):
		var conv := AudioStreamOggVorbis.load_from_file(ogg_path)
		if conv:
			stream_ready.emit(sid, conv)
			return
	stream_failed.emit(sid, "Unsupported audio format")


func _load_audio_from_path(path: String) -> AudioStream:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f or f.get_length() < 16:
		return null
	var hdr := f.get_buffer(4)
	f.close()
	if hdr.size() == 4 and hdr[0] == 0x4F and hdr[1] == 0x67 and hdr[2] == 0x67 and hdr[3] == 0x53:
		return AudioStreamOggVorbis.load_from_file(path)
	if (hdr[0] == 0x49 and hdr[1] == 0x44 and hdr[2] == 0x33) or (hdr[0] == 0xFF and (hdr[1] & 0xE0) == 0xE0):
		var mp3 := AudioStreamMP3.new()
		mp3.data = FileAccess.get_file_as_bytes(path)
		return mp3
	return null


func _load_image_tex(bytes: PackedByteArray) -> Texture2D:
	var img := Image.new()
	if img.load_png_from_buffer(bytes) == OK or img.load_jpg_from_buffer(bytes) == OK or img.load_webp_from_buffer(bytes) == OK:
		return ImageTexture.create_from_image(img)
	return null
