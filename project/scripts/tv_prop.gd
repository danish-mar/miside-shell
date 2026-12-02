class_name TvProp
extends StaticBody3D

## Interactive 3D screen (YouTube TVs & Bedroom Zen Browser PC) with isolated
## Xvfb rendering and per-instance 3D spatial audio via PipeWire null sinks.

const TV_SCREEN_POS := Vector3(-0.504705, 1.355256, -3.4636)
const YOUTUBE_URL := "https://www.youtube.com"

var prop_label := "YouTube TV"
var room_name := "main"
var uses_remote := true
var screen_w := 1.300
var screen_h := 0.740
var app_w := 960
var app_h := 540
var app_mode := "youtube" # "youtube" | "zen"
var target_url := YOUTUBE_URL
var profile_dir := "/tmp/miside_youtube_tv"
var show_led := true

var _screen_mesh: MeshInstance3D
var _screen_mat: StandardMaterial3D
var _screen_light: OmniLight3D
var _led_mesh: MeshInstance3D
var _led_mat: StandardMaterial3D
var _standby_tex: ImageTexture
var _icon_tex: ImageTexture
var _app_session: AppSession
var _electricity: ElectricityManager
var _is_on := false
var now_playing := {}            # {"title","url"} of the page in the TV's browser (Chromium only), read through its debug port
var _dbg_port := 0
var _http: HTTPRequest
var _poll_t := 0.0
var _click_audio: AudioStreamPlayer3D
var _click_stream: AudioStream
var _media_audio: AudioStreamPlayer3D
var _media_playback: AudioStreamGeneratorPlayback
var _light_sample_t := 0.0
var _target_spill_col := Color(0.78, 0.84, 0.96)


func _init() -> void:
	name = "TvYoutube"
	position = TV_SCREEN_POS
	collision_layer = 1
	collision_mask = 0


func setup(cfg: Dictionary) -> void:
	name = str(cfg.get("name", name))
	prop_label = str(cfg.get("label", prop_label))
	room_name = str(cfg.get("room", room_name))
	uses_remote = bool(cfg.get("uses_remote", false))
	screen_w = float(cfg.get("screen_w", screen_w))
	screen_h = float(cfg.get("screen_h", screen_h))
	app_w = int(cfg.get("app_w", app_w))
	app_h = int(cfg.get("app_h", app_h))
	app_mode = str(cfg.get("mode", app_mode))
	target_url = str(cfg.get("url", target_url))
	profile_dir = str(cfg.get("profile_dir", profile_dir))
	show_led = bool(cfg.get("show_led", true))
	if cfg.has("transform"):
		transform = cfg["transform"] as Transform3D


func _ready() -> void:
	add_to_group("tv_screens")
	_http = HTTPRequest.new()
	_http.timeout = 3.0
	_http.request_completed.connect(_on_tabs)
	add_child(_http)
	_standby_tex = _build_standby_texture()
	_icon_tex = _build_icon_texture()
	_build_visuals()
	_build_collider()
	_build_audio()


func _exit_tree() -> void:
	close_app(true)


func _process(delta: float) -> void:
	if not _is_on or not _app_session:
		return
	_app_session.poll(delta)
	if not _app_session.is_running():
		close_app(true)
		return
	_poll_t -= delta
	if _dbg_port > 0 and _poll_t <= 0.0 and _http.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED:
		_poll_t = 4.0
		_http.request("http://127.0.0.1:%d/json" % _dbg_port)
	if _screen_mat and _app_session.texture:
		if _screen_mat.albedo_texture != _app_session.texture:
			_screen_mat.albedo_texture = _app_session.texture
			_screen_mat.emission_texture = _app_session.texture
	if _media_playback:
		_app_session.poll_audio(_media_playback)
	if _screen_light:
		_light_sample_t += delta
		if _light_sample_t >= 0.14:
			_light_sample_t = 0.0
			_sample_screen_spill_color()
		_screen_light.light_color = _screen_light.light_color.lerp(_target_spill_col, clampf(delta * 5.0, 0.0, 1.0))


func _build_visuals() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(screen_w, screen_h)

	_screen_mat = StandardMaterial3D.new()
	_screen_mat.albedo_color = Color(0.55, 0.55, 0.58)
	_screen_mat.albedo_texture = _standby_tex
	_screen_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_screen_mat.roughness = 0.7              # a glossy screen turned the spill light into a white orb
	_screen_mat.metallic = 0.0
	_screen_mat.metallic_specular = 0.0
	_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL

	_screen_mesh = MeshInstance3D.new()
	_screen_mesh.name = "TvScreen"
	_screen_mesh.mesh = quad
	_screen_mesh.material_override = _screen_mat
	_screen_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_screen_mesh)

	_screen_light = OmniLight3D.new()
	_screen_light.name = "ScreenBloomLight"
	_screen_light.position = Vector3(0.0, 0.0, 0.36)
	_screen_light.light_color = Color(0.80, 0.85, 0.96)
	_screen_light.light_energy = 0.62 if name == "TvYoutube" else 0.36
	_screen_light.omni_range = 5.2 if name == "TvYoutube" else 3.4
	_screen_light.omni_attenuation = 0.95
	_screen_light.shadow_enabled = false
	_screen_light.visible = false
	add_child(_screen_light)

	if show_led:
		var led_sphere := SphereMesh.new()
		led_sphere.radius = 0.0042
		led_sphere.height = 0.0084
		_led_mat = StandardMaterial3D.new()
		_led_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_led_mat.albedo_color = Color(0.75, 0.12, 0.14)

		_led_mesh = MeshInstance3D.new()
		_led_mesh.name = "StandbyLed"
		_led_mesh.mesh = led_sphere
		_led_mesh.material_override = _led_mat
		_led_mesh.position = Vector3(screen_w * 0.44, -screen_h * 0.5 - 0.010, 0.012)
		_led_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_led_mesh)


func _build_collider() -> void:
	var shape := BoxShape3D.new()
	shape.size = Vector3(screen_w + 0.04, screen_h + 0.04, 0.06)
	var col := CollisionShape3D.new()
	col.shape = shape
	add_child(col)


func _build_audio() -> void:
	_click_stream = load("res://assets/audio/ui_toggle.ogg") as AudioStream
	if not _click_stream:
		_click_stream = load("res://assets/audio/recorder_click.ogg") as AudioStream
	_click_audio = AudioStreamPlayer3D.new()
	_click_audio.max_distance = 7.0
	_click_audio.volume_db = -8.0
	add_child(_click_audio)

	var gen := AudioStreamGenerator.new()
	gen.mix_rate = AppSession.AUDIO_RATE
	gen.buffer_length = 0.25
	_media_audio = AudioStreamPlayer3D.new()
	_media_audio.name = "SpatialMediaAudio"
	_media_audio.stream = gen
	_media_audio.position = Vector3(0.0, 0.0, 0.05)
	_media_audio.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_media_audio.unit_size = 2.6
	_media_audio.max_distance = 13.5
	_media_audio.panning_strength = 1.35
	_media_audio.attenuation_filter_cutoff_hz = 7500.0
	_media_audio.attenuation_filter_db = -18.0
	add_child(_media_audio)


func _play_click() -> void:
	if is_inside_tree() and _click_audio and _click_stream:
		_click_audio.stream = _click_stream
		_click_audio.pitch_scale = randf_range(0.96, 1.04)
		_click_audio.play()


func set_room_occluded(occluded: bool) -> void:
	if not _media_audio:
		return
	_media_audio.volume_db = -13.0 if occluded else 0.0
	_media_audio.attenuation_filter_cutoff_hz = 1100.0 if occluded else 7500.0


func is_open() -> bool:
	return _is_on and _app_session != null and _app_session.is_running()


func get_app_session() -> AppSession:
	return _app_session


func get_app_icon() -> Texture2D:
	return _icon_tex


func get_spatial_audio_player() -> AudioStreamPlayer3D:
	return _media_audio


func set_electricity(mgr: ElectricityManager) -> void:
	_electricity = mgr
	if _electricity and not _electricity.power_changed.is_connected(_on_power_changed):
		_electricity.power_changed.connect(_on_power_changed)
	_sync_power_state()


func is_powered() -> bool:
	if not _electricity:
		return true
	return _electricity.is_circuit_powered(room_name)


func _on_power_changed(circuit: String) -> void:
	if circuit == "ALL" or circuit == room_name or circuit == "appliances":
		_sync_power_state()


func _sync_power_state() -> void:
	var ok := is_powered()
	if not ok and _is_on:
		close_app(true)
	if _led_mesh:
		_led_mesh.visible = ok
	if _led_mat:
		if not ok:
			_led_mat.albedo_color = Color(0.08, 0.04, 0.04)
		elif _is_on:
			_led_mat.albedo_color = Color(0.24, 0.88, 0.42)
		else:
			_led_mat.albedo_color = Color(0.55, 0.09, 0.11)


func get_prompt() -> String:
	if not is_powered():
		return "[%s — No Electricity]" % prop_label
	var off_verb := "Turn Off" if app_mode == "youtube" else "Power Off"
	var use_verb := "Watch / Control" if app_mode == "youtube" else "Use"
	if is_open():
		return "[E / LMB / F] %s %s   [Shift+F] Fullscreen   [C] %s" % [use_verb, prop_label, off_verb]
	var on_verb := "Turn On" if app_mode == "youtube" else "Boot"
	return "[E / LMB / F] %s %s" % [on_verb, prop_label]


func interact() -> void:
	if is_open():
		close_app()
	else:
		if not is_powered():
			_play_click()
			var p := get_tree().get_first_node_in_group("player")
			if p and p.has_method("show_toast"):
				p.call("show_toast", "No Electricity — check Breaker Panel")
			return
		open_app()


func interact_from(actor: Node) -> void:
	if not is_powered():
		interact()
		return
	if actor and actor.has_method("focus_screen_target"):
		actor.focus_screen_target(self)
		return
	interact()


func open_app() -> bool:
	if not is_powered():
		return false
	if _is_on and _app_session and _app_session.is_running():
		return true

	var cmd := _build_launch_cmd()
	if cmd.is_empty():
		push_warning("No supported browser found for %s" % prop_label)
		return false

	_app_session = AppSession.new()
	if not _app_session.start(cmd, app_w, app_h, true):
		_app_session = null
		return false

	_is_on = true
	if _screen_mat:
		_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		_screen_mat.albedo_color = Color(0.06, 0.06, 0.06)
		_screen_mat.albedo_texture = _app_session.texture
		_screen_mat.emission_enabled = true
		_screen_mat.emission_texture = _app_session.texture
		_screen_mat.emission_energy_multiplier = 0.92 if app_mode == "youtube" else 0.85   # under the glow threshold (1.3) so white pixels do not bloom
	if _screen_light:
		_screen_light.visible = true
	_sync_power_state()
	if _media_audio and is_inside_tree():
		_media_audio.play()
		_media_playback = _media_audio.get_stream_playback() as AudioStreamGeneratorPlayback
	_play_click()
	return true


func close_app(quiet := false) -> void:
	var was_on := _is_on
	_is_on = false
	now_playing = {}
	_dbg_port = 0
	_media_playback = null
	if _media_audio and _media_audio.playing:
		_media_audio.stop()
	if _app_session:
		_app_session.shutdown()
		_app_session = null
	if _screen_mat:
		_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		_screen_mat.albedo_color = Color(0.55, 0.55, 0.58)
		_screen_mat.albedo_texture = _standby_tex
		_screen_mat.emission_enabled = false
		_screen_mat.emission_texture = null
	if _screen_light:
		_screen_light.visible = false
	_sync_power_state()
	if was_on and not quiet:
		_play_click()


func _sample_screen_spill_color() -> void:
	if not _app_session or not _app_session._img:
		return
	var img := _app_session._img
	var w := img.get_width()
	var h := img.get_height()
	if w < 16 or h < 16:
		return
	var acc := Color(0.0, 0.0, 0.0)
	var cnt := 0
	for gy in [1, 2, 3, 4]:
		for gx in [1, 2, 3, 4]:
			var c := img.get_pixel((w * gx) / 5, (h * gy) / 5)
			acc += c
			cnt += 1
	var avg := acc / float(max(cnt, 1))
	var lum := maxf(avg.get_luminance(), 0.12)
	_target_spill_col = Color(
		clampf(avg.r / lum * 0.45 + 0.35, 0.25, 1.0),
		clampf(avg.g / lum * 0.45 + 0.35, 0.25, 1.0),
		clampf(avg.b / lum * 0.45 + 0.35, 0.28, 1.0)
	)
	if _screen_light:
		var base_e := 0.92 if name == "TvYoutube" else 0.50
		_screen_light.light_energy = base_e * clampf(0.55 + lum * 0.65, 0.50, 1.15)


func screen_ray_to_pixel(ray_org: Vector3, ray_dir: Vector3) -> Dictionary:
	if not _is_on or not _screen_mesh or not is_inside_tree():
		return {"hit": false}
	var inv := _screen_mesh.global_transform.affine_inverse()
	var lo := inv * ray_org
	var ld := inv.basis * ray_dir
	if absf(ld.z) < 0.0001:
		return {"hit": false}
	var t := -lo.z / ld.z
	if t <= 0.0 or t > 8.0:
		return {"hit": false}
	var pt := lo + ld * t
	var hw := screen_w * 0.5
	var hh := screen_h * 0.5
	if absf(pt.x) > hw or absf(pt.y) > hh:
		return {"hit": false}
	var u := (pt.x / screen_w) + 0.5
	var v := 0.5 - (pt.y / screen_h)
	var px := clampi(int(u * float(app_w)), 0, app_w - 1)
	var py := clampi(int(v * float(app_h)), 0, app_h - 1)
	return {"hit": true, "x": px, "y": py}


func _resolved_profile_dir() -> String:
	if OS.get_name() == "Windows" and (profile_dir.begins_with("/tmp/") or (profile_dir.begins_with("/") and not profile_dir.begins_with("//"))):
		var sub := profile_dir.get_file()
		if sub.is_empty():
			sub = "miside_tv"
		return OS.get_user_data_dir().path_join("profiles").path_join(sub)
	return profile_dir


func _build_launch_cmd() -> PackedStringArray:
	var pdir := _resolved_profile_dir()
	if app_mode == "zen":
		for zbin in ["zen-browser", "zen"]:
			var zexe := _resolve_bin(zbin)
			if not zexe.is_empty():
				return PackedStringArray([
					zexe,
					"--new-instance",
					"--no-remote",
					"--profile", pdir,
					"--width", str(app_w),
					"--height", str(app_h),
				])
		var ffexe := _resolve_bin("firefox")
		if not ffexe.is_empty():
			return PackedStringArray([ffexe, "--new-instance", "--no-remote", "--profile", pdir])

	for bin in ["chromium", "google-chrome", "google-chrome-stable", "brave", "brave-browser", "vivaldi", "microsoft-edge"]:
		var bexe := _resolve_bin(bin)
		if not bexe.is_empty():
			var args := PackedStringArray([
				bexe,
				"--autoplay-policy=no-user-gesture-required",
				"--force-dark-mode",
				"--user-data-dir=%s" % pdir,
				"--remote-debugging-port=%d" % _free_debug_port(),     # localhost only; lets Mita read the page title
			])
			if app_mode != "zen":
				args.insert(1, "--app=%s" % target_url)
			elif not target_url.is_empty() and target_url != YOUTUBE_URL:
				args.append(target_url)
			return args
	var ff2 := _resolve_bin("firefox")
	if not ff2.is_empty():
		return PackedStringArray([ff2, "--new-instance", "--new-window", target_url])
	return PackedStringArray()


func _free_debug_port() -> int:
	for k in 60:
		var cand := 9300 + randi() % 600
		var probe := TCPServer.new()
		if probe.listen(cand, "127.0.0.1") == OK:
			probe.stop()
			_dbg_port = cand
			return cand
	_dbg_port = 0
	return 9222


func _on_tabs(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var tabs = JSON.parse_string(body.get_string_from_utf8())
	if not (tabs is Array):
		return
	for t in tabs:
		if t is Dictionary and str(t.get("type", "")) == "page":
			var title := str(t.get("title", "")).replace(" - YouTube", "").strip_edges()
			var url := str(t.get("url", ""))
			var old := str(now_playing.get("title", ""))
			now_playing = {"title": title, "url": url}
			if title != "" and title != old and url.contains("/watch"):
				get_tree().call_group("mita_live", "tv_event", title, room_name)
			return


# What the TV shows right now, for Mita.
func describe() -> Dictionary:
	if not _is_on:
		return {"state": "off"}
	var d := {"state": "on", "app": app_mode}
	var url := str(now_playing.get("url", ""))
	var title := str(now_playing.get("title", ""))
	if url.contains("/watch") and title != "":
		d["now_playing"] = title
	elif url.contains("youtube.com") or app_mode == "youtube":
		d["now_playing"] = "nothing yet, browsing the YouTube home page or search results"
	if _dbg_port == 0 or now_playing.is_empty():
		d["note"] = "title not readable right now"
	return d


static func _resolve_bin(bin: String) -> String:
	var is_win := OS.get_name() == "Windows"
	var sep := ";" if is_win else ":"
	var paths := OS.get_environment("PATH").split(sep)
	var exe_name := (bin + ".exe") if (is_win and not bin.to_lower().ends_with(".exe")) else bin
	for p in paths:
		if p.is_empty():
			continue
		var cand := p.path_join(exe_name)
		if FileAccess.file_exists(cand):
			return cand
		if is_win:
			var raw := p.path_join(bin)
			if FileAccess.file_exists(raw):
				return raw
	if is_win:
		var pf := OS.get_environment("ProgramFiles")
		var pf86 := OS.get_environment("ProgramFiles(x86)")
		var local_app := OS.get_environment("LOCALAPPDATA")
		var key := bin.to_lower()
		var cands: Array[String] = []
		match key:
			"google-chrome", "google-chrome-stable", "chrome":
				cands = [
					pf.path_join("Google/Chrome/Application/chrome.exe"),
					pf86.path_join("Google/Chrome/Application/chrome.exe"),
					local_app.path_join("Google/Chrome/Application/chrome.exe"),
				]
			"microsoft-edge", "msedge":
				cands = [
					pf86.path_join("Microsoft/Edge/Application/msedge.exe"),
					pf.path_join("Microsoft/Edge/Application/msedge.exe"),
					local_app.path_join("Microsoft/Edge/Application/msedge.exe"),
				]
			"brave", "brave-browser":
				cands = [
					pf.path_join("BraveSoftware/Brave-Browser/Application/brave.exe"),
					pf86.path_join("BraveSoftware/Brave-Browser/Application/brave.exe"),
					local_app.path_join("BraveSoftware/Brave-Browser/Application/brave.exe"),
				]
			"vivaldi":
				cands = [
					pf.path_join("Vivaldi/Application/vivaldi.exe"),
					local_app.path_join("Vivaldi/Application/vivaldi.exe"),
				]
			"firefox":
				cands = [
					pf.path_join("Mozilla Firefox/firefox.exe"),
					pf86.path_join("Mozilla Firefox/firefox.exe"),
				]
			"zen", "zen-browser":
				cands = [
					pf.path_join("Zen Browser/zen.exe"),
					local_app.path_join("Zen Browser/zen.exe"),
				]
		for c in cands:
			if not c.is_empty() and FileAccess.file_exists(c):
				return c
	return ""


static func _has_bin(bin: String) -> bool:
	return not _resolve_bin(bin).is_empty()


func _build_standby_texture() -> ImageTexture:
	var w := 192
	var h := 108
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	if app_mode == "zen":
		img.fill(Color(0.02, 0.022, 0.032, 1.0))
		var cx := w / 2
		var cy := h / 2
		for y in range(cy - 22, cy + 23):
			for x in range(cx - 22, cx + 23):
				var r := Vector2(float(x - cx), float(y - cy)).length()
				if r >= 15.0 and r <= 20.0:
					img.set_pixel(x, y, Color(0.18, 0.12, 0.10, 1.0))
				elif r >= 7.0 and r <= 11.0:
					img.set_pixel(x, y, Color(0.20, 0.15, 0.12, 1.0))
				elif r <= 3.5:
					img.set_pixel(x, y, Color(0.22, 0.19, 0.16, 1.0))
		return ImageTexture.create_from_image(img)

	img.fill(Color(0.015, 0.016, 0.022, 1.0))
	var cx := w / 2
	var cy := h / 2
	var pw := 26
	var ph := 18
	for y in range(cy - ph, cy + ph + 1):
		for x in range(cx - pw, cx + pw + 1):
			var dx := maxf(absf(float(x - cx)) - float(pw - 6), 0.0)
			var dy := maxf(absf(float(y - cy)) - float(ph - 6), 0.0)
			if dx * dx + dy * dy <= 36.0:
				var px := float(x - cx)
				var py := absf(float(y - cy))
				var in_tri := px >= -5.0 and px <= 8.0 and py <= (8.0 - px) * 0.56
				var c := Color(0.20, 0.21, 0.24, 1.0) if in_tri else Color(0.16, 0.04, 0.05, 1.0)
				img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


func _build_icon_texture() -> ImageTexture:
	var s := 32
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var cx := 16
	var cy := 16
	if app_mode == "zen":
		for y in range(2, 30):
			for x in range(2, 30):
				var r := Vector2(float(x - cx), float(y - cy)).length()
				if r <= 13.0 and r >= 9.5:
					img.set_pixel(x, y, Color(0.93, 0.54, 0.42, 1.0))
				elif r <= 6.5 and r >= 3.8:
					img.set_pixel(x, y, Color(0.96, 0.78, 0.65, 1.0))
				elif r < 3.8:
					img.set_pixel(x, y, Color(0.18, 0.16, 0.24, 1.0))
		return ImageTexture.create_from_image(img)

	for y in range(6, 27):
		for x in range(2, 30):
			var dx := maxf(absf(float(x - cx)) - 8.0, 0.0)
			var dy := maxf(absf(float(y - cy)) - 5.0, 0.0)
			if dx * dx + dy * dy <= 25.0:
				var px := float(x - cx)
				var py := absf(float(y - cy))
				var in_tri := px >= -3.5 and px <= 5.5 and py <= (5.5 - px) * 0.56
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, 1.0) if in_tri else Color(0.92, 0.13, 0.16, 1.0))
	return ImageTexture.create_from_image(img)
