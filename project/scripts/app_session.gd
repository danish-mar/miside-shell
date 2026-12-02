class_name AppSession
extends RefCounted

const MAGIC_MISD := 0x4D495344
const MAGIC_MISA := 0x4D495341
const AUDIO_RATE := 48000
const AUDIO_RING_FRAMES := 48000
const WIDTH := 960
const HEIGHT := 720
const BASE_DISPLAY := 90
const BASE_PORT := 45290

static var _used_slots := {}
static var _slot_cursor := 0

var slot := -1
var display_num := -1
var port := -1
var width := WIDTH
var height := HEIGHT
var shm_path := ""
var audio_shm_path := ""
var pulse_sink := ""
var _pactl_mod_id := ""
var _audio_read_pos := 0
var _audio_started := false
var pid := -1
var texture: ImageTexture
var _img: Image
var _last_seq := 0
var _tcp: StreamPeerTCP
var _tcp_connected := false
var _retry_timer := 0.0
var _pending_cmds := PackedStringArray()


func start(cmd_args: PackedStringArray, custom_w := WIDTH, custom_h := HEIGHT, spatial_audio := false) -> bool:
	if cmd_args.is_empty():
		return false
	var is_win := OS.get_name() == "Windows"
	var bridge_res := "res://bin/miside_app_bridge.exe" if is_win else "res://bin/miside_app_bridge"
	var bridge_path := ProjectSettings.globalize_path(bridge_res)
	if not FileAccess.file_exists(bridge_path):
		push_warning("Missing %s at %s" % [bridge_res.get_file(), bridge_path])
		return false

	slot = _alloc_slot()
	if slot < 0:
		return false
	width = clampi(custom_w, 320, 1920)
	height = clampi(custom_h, 240, 1080)
	display_num = BASE_DISPLAY + slot
	port = _pick_free_port(BASE_PORT + slot)
	var stamp := Time.get_ticks_usec()
	if is_win:
		var shm_dir := OS.get_user_data_dir().path_join("shm")
		DirAccess.make_dir_recursive_absolute(shm_dir)
		shm_path = shm_dir.path_join("miside_book_%d_%d.shm" % [slot, stamp])
	else:
		shm_path = "/dev/shm/miside_book_%d_%d.shm" % [slot, stamp]
	if FileAccess.file_exists(shm_path):
		DirAccess.remove_absolute(shm_path)

	audio_shm_path = ""
	pulse_sink = ""
	_pactl_mod_id = ""
	_audio_read_pos = 0
	_audio_started = false
	if spatial_audio and not is_win:
		_setup_spatial_sink(slot, stamp)

	_img = Image.create(width, height, false, Image.FORMAT_RGBA8)
	_img.fill(Color(0.08, 0.06, 0.10, 1.0))
	texture = ImageTexture.create_from_image(_img)

	var prep_cmd := _clean_stale_locks(_prepare_x11_cmd(cmd_args, slot))
	var args := PackedStringArray([
		str(display_num), str(width), str(height), shm_path, str(port), "--"
	])
	args.append_array(prep_cmd)

	var prev_sink := OS.get_environment("PULSE_SINK")
	var had_prev_sink := OS.has_environment("PULSE_SINK")
	var prev_aud := OS.get_environment("MISIDE_AUDIO_SHM")
	var had_prev_aud := OS.has_environment("MISIDE_AUDIO_SHM")
	if not pulse_sink.is_empty() and not audio_shm_path.is_empty():
		OS.set_environment("PULSE_SINK", pulse_sink)
		OS.set_environment("MISIDE_AUDIO_SHM", audio_shm_path)

	pid = OS.create_process(bridge_path, args, false)

	if had_prev_sink:
		OS.set_environment("PULSE_SINK", prev_sink)
	else:
		OS.unset_environment("PULSE_SINK")
	if had_prev_aud:
		OS.set_environment("MISIDE_AUDIO_SHM", prev_aud)
	else:
		OS.unset_environment("MISIDE_AUDIO_SHM")

	if pid <= 0:
		_cleanup_spatial_sink()
		_used_slots.erase(slot)
		slot = -1
		return false

	_tcp = StreamPeerTCP.new()
	_retry_timer = 0.05
	return true


func _clean_stale_locks(cmd_args: PackedStringArray) -> PackedStringArray:
	var res := cmd_args.duplicate()
	var is_win := OS.get_name() == "Windows"
	for i in range(res.size()):
		var a := res[i]
		if a == "--profile" and i + 1 < res.size():
			var pdir := res[i + 1]
			if not is_win:
				var lock_fp := pdir.path_join("lock")
				var out_z := []
				if OS.execute("readlink", [lock_fp], out_z, true) == 0 and not out_z.is_empty():
					var zp := str(out_z[0]).strip_edges().split("+")
					if zp.size() >= 2 and zp[zp.size() - 1].is_valid_int():
						if DirAccess.dir_exists_absolute("/proc/" + zp[zp.size() - 1]):
							pdir = pdir + "_p" + str(OS.get_process_id())
							res[i + 1] = pdir
						else:
							DirAccess.remove_absolute(lock_fp)
							var pl := pdir.path_join(".parentlock")
							if FileAccess.file_exists(pl):
								DirAccess.remove_absolute(pl)
			DirAccess.make_dir_recursive_absolute(pdir)
			var ujs := pdir.path_join("user.js")
			if not FileAccess.file_exists(ujs):
				var uf := FileAccess.open(ujs, FileAccess.WRITE)
				if uf:
					var prefs := (
						"user_pref(\"media.hardware-video-decoding.enabled\", false);\n" +
						"user_pref(\"zen.welcome-screen.seen\", true);\n"
					)
					if not is_win:
						prefs = (
							"user_pref(\"gfx.webrender.software\", true);\n" +
							"user_pref(\"layers.acceleration.disabled\", true);\n" +
							"user_pref(\"widget.gtk.overlay-scrollbars.enabled\", false);\n"
						) + prefs
					uf.store_string(prefs)
		elif a.begins_with("--user-data-dir="):
			var dir := a.substr("--user-data-dir=".length())
			if not is_win:
				var lock_path := dir.path_join("SingletonLock")
				var out := []
				if OS.execute("readlink", [lock_path], out, true) == 0 and not out.is_empty():
					var parts := str(out[0]).strip_edges().split("-")
					if parts.size() >= 2:
						var lpid := parts[parts.size() - 1]
						if lpid.is_valid_int():
							if DirAccess.dir_exists_absolute("/proc/" + lpid):
								dir = dir + "_p" + str(OS.get_process_id())
								res[i] = "--user-data-dir=" + dir
							else:
								for fname in ["SingletonLock", "SingletonCookie", "SingletonSocket"]:
									var fp := dir.path_join(fname)
									if OS.execute("test", ["-L", fp], [], true) == 0 or FileAccess.file_exists(fp):
										DirAccess.remove_absolute(fp)
			DirAccess.make_dir_recursive_absolute(dir)
	return res


func _setup_spatial_sink(cur_slot: int, stamp: int) -> void:
	if OS.get_name() == "Windows":
		return
	var sname := "miside_sink_%d_%d" % [cur_slot, stamp % 100000]
	var out := []
	var rc := OS.execute("pactl", [
		"load-module", "module-null-sink",
		"sink_name=%s" % sname,
		"sink_properties=device.description=MiSideMedia_%d" % cur_slot,
	], out, true)
	if rc == 0 and not out.is_empty():
		var mod_id := str(out[0]).strip_edges()
		if not mod_id.is_empty() and mod_id.is_valid_int():
			_pactl_mod_id = mod_id
			pulse_sink = sname
			audio_shm_path = "/dev/shm/miside_aud_%d_%d.shm" % [cur_slot, stamp]


func _cleanup_spatial_sink() -> void:
	if not _pactl_mod_id.is_empty():
		var out := []
		OS.execute("pactl", ["unload-module", _pactl_mod_id], out, true)
		_pactl_mod_id = ""
	if not audio_shm_path.is_empty() and FileAccess.file_exists(audio_shm_path):
		DirAccess.remove_absolute(audio_shm_path)
	audio_shm_path = ""
	pulse_sink = ""


func _alloc_slot() -> int:
	var is_win := OS.get_name() == "Windows"
	for i in range(32):
		var s := (_slot_cursor + i) % 32
		if _used_slots.has(s):
			continue
		if not is_win:
			var disp := BASE_DISPLAY + s
			if FileAccess.file_exists("/tmp/.X%d-lock" % disp):
				continue
			if OS.execute("test", ["-e", "/tmp/.X11-unix/X%d" % disp], [], true) == 0:
				continue
		_used_slots[s] = true
		_slot_cursor = (s + 1) % 32
		return s
	return -1


func _pick_free_port(start_p: int) -> int:
	for k in range(40):
		var cand := start_p + k * 32
		# Check if something is already listening on 127.0.0.1:cand before assigning
		var peer := StreamPeerTCP.new()
		if peer.connect_to_host("127.0.0.1", cand) == OK:
			peer.poll()
			var st := peer.get_status()
			if st == StreamPeerTCP.STATUS_CONNECTED or st == StreamPeerTCP.STATUS_CONNECTING:
				OS.delay_msec(15)
				peer.poll()
				st = peer.get_status()
			peer.disconnect_from_host()
			if st == StreamPeerTCP.STATUS_CONNECTED:
				continue
		var srv := TCPServer.new()
		if srv.listen(cand, "127.0.0.1") == OK:
			srv.stop()
			return cand
	return start_p


func _prepare_x11_cmd(cmd_args: PackedStringArray, cur_slot: int) -> PackedStringArray:
	var out := cmd_args.duplicate()
	if out.is_empty():
		return out
	var is_win := OS.get_name() == "Windows"
	var bin := out[0].get_file().to_lower()
	if bin.ends_with(".exe"):
		bin = bin.substr(0, bin.length() - 4)
	if bin in ["chromium", "google-chrome", "google-chrome-stable", "chrome", "brave", "brave-browser", "vivaldi", "microsoft-edge", "msedge", "opera"]:
		var has_udd := false
		var has_wsize := false
		for idx in range(out.size()):
			if out[idx].begins_with("--user-data-dir="):
				has_udd = true
				if is_win and out[idx].begins_with("--user-data-dir=/tmp/"):
					var name := out[idx].substr("--user-data-dir=/tmp/".length())
					out[idx] = "--user-data-dir=" + OS.get_user_data_dir().path_join("profiles").path_join(name)
			elif out[idx].begins_with("--window-size="):
				has_wsize = true
		if not is_win:
			out.append("--ozone-platform=x11")
		out.append("--disable-gpu")
		out.append("--no-first-run")
		out.append("--no-default-browser-check")
		if is_win and not has_wsize:
			out.append("--window-size=%d,%d" % [width, height])
		if not has_udd:
			var prof_path := OS.get_user_data_dir().path_join("profiles/browser_%d" % cur_slot) if is_win else "/tmp/miside_browser_%d" % cur_slot
			out.append("--user-data-dir=%s" % prof_path)
	elif bin in ["discord", "code", "obsidian", "spotify", "slack", "antigravity"]:
		if not is_win:
			out.append("--ozone-platform=x11")
		out.append("--disable-gpu")
	elif bin in ["firefox", "zen", "zen-browser"]:
		if not ("--new-instance" in out):
			out.append("--new-instance")
		if is_win and not ("--no-remote" in out):
			out.append("--no-remote")
		for idx in range(out.size() - 1):
			if out[idx] == "--profile" and is_win and out[idx + 1].begins_with("/tmp/"):
				var pname := out[idx + 1].substr("/tmp/".length())
				out[idx + 1] = OS.get_user_data_dir().path_join("profiles").path_join(pname)
		if bin in ["zen", "zen-browser"] and not ("--profile" in out):
			out.append("--profile")
			out.append(OS.get_user_data_dir().path_join("profiles/zen_%d" % cur_slot) if is_win else "/tmp/miside_zen_%d" % cur_slot)
	return out


func is_running() -> bool:
	return pid > 0 and OS.is_process_running(pid)


func poll(delta: float) -> void:
	if pid <= 0:
		return
	if not OS.is_process_running(pid):
		shutdown()
		return

	_poll_tcp(delta)
	_poll_shm()


func _poll_tcp(delta: float) -> void:
	if not _tcp:
		return
	_tcp.poll()
	var st := _tcp.get_status()
	if st == StreamPeerTCP.STATUS_CONNECTED:
		_tcp_connected = true
		if not _pending_cmds.is_empty():
			var joined := "\n".join(_pending_cmds) + "\n"
			_tcp.put_data(joined.to_utf8_buffer())
			_pending_cmds.clear()
	elif st == StreamPeerTCP.STATUS_NONE or st == StreamPeerTCP.STATUS_ERROR:
		_tcp_connected = false
		if st == StreamPeerTCP.STATUS_ERROR:
			_tcp.disconnect_from_host()
		_retry_timer -= delta
		if _retry_timer <= 0.0:
			_retry_timer = 0.15
			if _tcp.get_status() == StreamPeerTCP.STATUS_NONE:
				_tcp.connect_to_host("127.0.0.1", port)


func _poll_shm() -> void:
	if shm_path.is_empty() or not FileAccess.file_exists(shm_path):
		return
	var f := FileAccess.open(shm_path, FileAccess.READ)
	if not f:
		return
	var flen := f.get_length()
	var need := 16 + width * height * 4
	if flen < need:
		return
	var magic := f.get_32()
	var seq := f.get_32()
	var w := f.get_32()
	var h := f.get_32()
	if magic != MAGIC_MISD or w != width or h != height or seq == _last_seq or seq == 0:
		return
	var pixels := f.get_buffer(width * height * 4)
	if pixels.size() != width * height * 4:
		return
	_last_seq = seq
	_img.set_data(width, height, false, Image.FORMAT_RGBA8, pixels)
	texture.update(_img)


func _send(line: String) -> void:
	if _tcp and _tcp_connected and _tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		_tcp.put_data((line + "\n").to_utf8_buffer())
	else:
		if _pending_cmds.size() < 64:
			_pending_cmds.append(line)


func focus_window() -> void:
	_send("F")


func send_motion(x: int, y: int) -> void:
	_send("M %d %d" % [clampi(x, 0, width - 1), clampi(y, 0, height - 1)])


func send_button(btn: int, pressed: bool) -> void:
	_send("B %d %d" % [btn, 1 if pressed else 0])


func send_key_event(ev: InputEventKey) -> void:
	var ks := _godot_key_to_x11_keysym(ev.keycode)
	if ks == 0 and ev.unicode >= 32 and ev.unicode <= 126:
		ks = ev.unicode
	if ks == 0:
		return
	_send("K %x %d" % [ks, 1 if ev.pressed else 0])


func poll_audio(playback: AudioStreamGeneratorPlayback) -> void:
	if not playback or audio_shm_path.is_empty() or not FileAccess.file_exists(audio_shm_path):
		return
	var f := FileAccess.open(audio_shm_path, FileAccess.READ)
	if not f:
		return
	var need_len := 16 + AUDIO_RING_FRAMES * 8
	if f.get_length() < need_len:
		return
	var magic := f.get_32()
	var write_pos := f.get_32()
	var rate := f.get_32()
	var rframes := f.get_32()
	if magic != MAGIC_MISA or rate != AUDIO_RATE or rframes != AUDIO_RING_FRAMES:
		return
	if not _audio_started:
		_audio_read_pos = maxi(0, write_pos - 1024)
		_audio_started = true
	if write_pos < _audio_read_pos:
		_audio_read_pos = write_pos
	var behind := write_pos - _audio_read_pos
	if behind > AUDIO_RING_FRAMES - 512:
		_audio_read_pos = write_pos - 2048
		behind = 2048
	var avail_out := playback.get_frames_available()
	var want := mini(behind, mini(avail_out, 4096))
	if want <= 0:
		return

	var pos_in_ring := _audio_read_pos % AUDIO_RING_FRAMES
	var first := mini(want, AUDIO_RING_FRAMES - pos_in_ring)
	f.seek(16 + pos_in_ring * 8)
	var b1 := f.get_buffer(first * 8)
	var floats := b1.to_float32_array()
	if want > first:
		var rem := want - first
		f.seek(16)
		var b2 := f.get_buffer(rem * 8)
		floats.append_array(b2.to_float32_array())

	var count := mini(want, floats.size() / 2)
	if count <= 0:
		return
	var buf := PackedVector2Array()
	buf.resize(count)
	for i in range(count):
		buf[i] = Vector2(floats[i * 2], floats[i * 2 + 1])
	playback.push_buffer(buf)
	_audio_read_pos += count


func shutdown() -> void:
	if _tcp and _tcp_connected:
		_tcp.put_data("Q\n".to_utf8_buffer())
		_tcp.disconnect_from_host()
		# Give the bridge a moment to close and reap its embedded child window before hard-killing it.
		if pid > 0:
			for _i in range(6):
				if not OS.is_process_running(pid):
					break
				OS.delay_msec(20)
	_tcp = null
	_tcp_connected = false
	if pid > 0:
		if OS.is_process_running(pid):
			OS.kill(pid)
		pid = -1
	if not shm_path.is_empty() and FileAccess.file_exists(shm_path):
		DirAccess.remove_absolute(shm_path)
	_cleanup_spatial_sink()
	if slot >= 0:
		_used_slots.erase(slot)
		slot = -1


static func _godot_key_to_x11_keysym(k: Key) -> int:
	if k >= KEY_A and k <= KEY_Z:
		return 0x0061 + (k - KEY_A)
	if k >= KEY_0 and k <= KEY_9:
		return 0x0030 + (k - KEY_0)
	if k >= KEY_F1 and k <= KEY_F12:
		return 0xFFBE + (k - KEY_F1)
	if k >= 32 and k <= 126:
		return int(k)
	match k:
		KEY_ENTER, KEY_KP_ENTER: return 0xFF0D
		KEY_BACKSPACE: return 0xFF08
		KEY_TAB: return 0xFF09
		KEY_ESCAPE: return 0xFF1B
		KEY_DELETE: return 0xFFFF
		KEY_INSERT: return 0xFF63
		KEY_HOME: return 0xFF50
		KEY_END: return 0xFF57
		KEY_PAGEUP: return 0xFF55
		KEY_PAGEDOWN: return 0xFF56
		KEY_LEFT: return 0xFF51
		KEY_UP: return 0xFF52
		KEY_RIGHT: return 0xFF53
		KEY_DOWN: return 0xFF54
		KEY_SHIFT: return 0xFFE1
		KEY_CTRL: return 0xFFE3
		KEY_ALT: return 0xFFE9
		KEY_META: return 0xFFEB
		KEY_CAPSLOCK: return 0xFFE5
		_: return 0
