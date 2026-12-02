class_name VrBridge
extends Node

## Phone-in-a-VR-box mode. F10 (or env MITA_VR=1) starts an HTTP server on the LAN (port 8484; MITA_VR_TLS=1 serves
## HTTPS on 8443 instead, but Godot's TLS only speaks TLS 1.2 and some phones refuse it). Open the printed address on the
## phone: it receives side-by-side stereo JPEG frames (the page applies the lens distortion) and sends back its gyro
## readings, which steer the player's head. A tap (the box's button) toggles walking forward.
## Chrome on Android only exposes the gyro to "secure" pages: open chrome://flags/#unsafely-treat-insecure-origin-as-secure,
## add the printed http://IP:8484 address, enable it and relaunch Chrome (once). Firefox needs no flag.

const PORT := 8484
const PORT_TLS := 8443
const EYE_W := 600
const EYE_H := 600
const IPD := 0.064
const EYE_FOV := 100.0   # square eye image, so this is both the vertical and horizontal field of view
const FPS := 20.0
const QUALITY := 0.72

var _srv := TCPServer.new()
var _srv_tls := TCPServer.new()
var _tls_opts: TLSOptions
var _clients: Array = []
var _on := false
var _eyes: Array[Camera3D] = []
var _views: Array[SubViewport] = []
var _jpeg := PackedByteArray()
var _frame_id := 0
var _phase := 0
var _since_shot := 0.0
var _last_req := -99.0
var _prev_ang := Vector3.ZERO      # yaw, pitch of the phone last sample
var _have_prev := false
var _roll := 0.0
var _walking := false
var _label: Label
var _label_t := 0.0


func _ready() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 90
	add_child(cl)
	_label = Label.new()
	_label.position = Vector2(12, 40)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	_label.visible = false
	cl.add_child(_label)
	if OS.get_environment("MITA_VR") == "1":
		_start()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F10:
		if _on:
			_stop()
		else:
			_start()
		get_viewport().set_input_as_handled()


func _toast(t: String, secs := 12.0) -> void:
	print("VR: ", t)
	_label.text = t
	_label.visible = true
	_label_t = secs


func _lan_ip() -> String:
	var best := ""
	for a in IP.get_local_addresses():
		if a.contains(":") or a.begins_with("127.") or a.begins_with("169.254."):
			continue
		if a.begins_with("192.168.") or a.begins_with("10."):
			return a
		best = a
	return best if best != "" else "<this PC's IP>"


func _load_tls() -> TLSOptions:
	var crypto := Crypto.new()
	var key := CryptoKey.new()
	var cert := X509Certificate.new()
	if key.load("user://vr_key.key") != OK or cert.load("user://vr_cert.crt") != OK:
		key = crypto.generate_rsa(2048)
		cert = crypto.generate_self_signed_certificate(key, "CN=miside-shell,O=MiSide,C=US")
		key.save("user://vr_key.key")
		cert.save("user://vr_cert.crt")
	return TLSOptions.server(key, cert)


func _start() -> void:
	if _on:
		return
	_tls_opts = _load_tls()
	_srv_tls.listen(PORT_TLS)
	if _srv.listen(PORT) != OK:
		_toast("VR: port %d is busy" % PORT)
		return
	_on = true
	for i in 2:
		var v := SubViewport.new()
		v.size = Vector2i(EYE_W, EYE_H)
		v.render_target_update_mode = SubViewport.UPDATE_DISABLED
		v.msaa_3d = Viewport.MSAA_DISABLED
		add_child(v)
		var c := Camera3D.new()
		c.fov = EYE_FOV
		c.near = 0.05
		v.add_child(c)
		_views.append(v)
		_eyes.append(c)
	_toast("VR on · phone (same Wi-Fi): https://%s:%d (accept the warning)  or  http://%s:%d · F10 stops" % [_lan_ip(), PORT_TLS, _lan_ip(), PORT], 25.0)


func _stop() -> void:
	_srv.stop()
	_srv_tls.stop()
	for c in _clients:
		(c["tcp"] as StreamPeerTCP).disconnect_from_host()
	_clients.clear()
	for v in _views:
		v.queue_free()
	_views.clear()
	_eyes.clear()
	_set_walking(false)
	_on = false
	_have_prev = false
	_toast("VR off", 3.0)


func _set_walking(w: bool) -> void:
	if w == _walking:
		return
	_walking = w
	if w:
		Input.action_press("move_forward")
	else:
		Input.action_release("move_forward")


func _active() -> bool:
	return Time.get_ticks_msec() / 1000.0 - _last_req < 2.5


func _process(delta: float) -> void:
	if _label_t > 0.0:
		_label_t -= delta
		if _label_t <= 0.0:
			_label.visible = false
	if not _on:
		return
	_accept()
	_serve()
	var pl := get_tree().get_first_node_in_group("player")
	var cam: Camera3D = pl.get("camera") if pl else null
	if not _active():
		_have_prev = false
		_set_walking(false)
		for v in _views:
			v.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_phase = 0
		return
	if cam == null:
		return
	var base := cam.global_transform
	var b := base.basis * Basis(Vector3.BACK, _roll)
	for i in 2:
		_eyes[i].global_transform = Transform3D(b, base.origin + b.x * (IPD * 0.5 * (-1.0 if i == 0 else 1.0)))
		_eyes[i].fov = EYE_FOV
	_since_shot += delta
	if _phase == 0 and _since_shot >= 1.0 / FPS:
		for v in _views:
			v.render_target_update_mode = SubViewport.UPDATE_ONCE
		_phase = 1
	elif _phase == 1:
		_grab()
		_phase = 0
		_since_shot = 0.0


func _grab() -> void:
	var img := Image.create(EYE_W * 2, EYE_H, false, Image.FORMAT_RGB8)
	for i in 2:
		var e := _views[i].get_texture().get_image()
		if e == null:
			return
		e.convert(Image.FORMAT_RGB8)
		img.blit_rect(e, Rect2i(0, 0, EYE_W, EYE_H), Vector2i(i * EYE_W, 0))
	_jpeg = img.save_jpg_to_buffer(QUALITY)
	_frame_id += 1


func _accept() -> void:
	for srv in [_srv, _srv_tls]:
		while srv.is_connection_available():
			var tcp: StreamPeerTCP = srv.take_connection()
			tcp.set_no_delay(true)
			var io: StreamPeer = tcp
			if srv == _srv_tls:
				var tls := StreamPeerTLS.new()
				if tls.accept_stream(tcp, _tls_opts) != OK:
					continue
				io = tls
			_clients.append({"tcp": tcp, "tls": io, "buf": PackedByteArray(), "t": Time.get_ticks_msec()})


func _serve() -> void:
	for c in _clients.duplicate():
		var tls: StreamPeer = c["tls"]
		if tls is StreamPeerTLS:
			tls.poll()
			var st := (tls as StreamPeerTLS).get_status()
			if st == StreamPeerTLS.STATUS_HANDSHAKING:
				if Time.get_ticks_msec() - int(c["t"]) > 8000:
					_drop(c)
				continue
			if st != StreamPeerTLS.STATUS_CONNECTED:
				_drop(c)
				continue
		else:
			(c["tcp"] as StreamPeerTCP).poll()
			if (c["tcp"] as StreamPeerTCP).get_status() != StreamPeerTCP.STATUS_CONNECTED:
				_drop(c)
				continue
		var buf: PackedByteArray = c["buf"]
		var n := tls.get_available_bytes()
		if n > 0:
			c["t"] = Time.get_ticks_msec()
			buf.append_array(tls.get_data(n)[1])
		var end := _find_end(buf)
		while end >= 0:
			var head := buf.slice(0, end).get_string_from_utf8()
			buf = buf.slice(end + 4)
			_respond(tls, head)
			end = _find_end(buf)
		c["buf"] = buf
		if Time.get_ticks_msec() - int(c["t"]) > 20000:
			_drop(c)


func _drop(c: Dictionary) -> void:
	(c["tcp"] as StreamPeerTCP).disconnect_from_host()
	_clients.erase(c)


func _find_end(buf: PackedByteArray) -> int:
	for i in range(buf.size() - 3):
		if buf[i] == 13 and buf[i + 1] == 10 and buf[i + 2] == 13 and buf[i + 3] == 10:
			return i
	return -1


func _send(tls: StreamPeer, code: String, ctype: String, body: PackedByteArray, extra := "") -> void:
	var h := "HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nCache-Control: no-store\r\nConnection: keep-alive\r\n%s\r\n" % [code, ctype, body.size(), extra]
	var out := h.to_utf8_buffer()
	out.append_array(body)
	tls.put_data(out)


func _respond(tls: StreamPeer, head: String) -> void:
	var line := head.split("\r\n")[0].split(" ")
	var target := line[1] if line.size() > 1 else "/"
	var path := target.get_slice("?", 0)
	if path == "/" or path == "/index.html":
		_send(tls, "200 OK", "text/html; charset=utf-8", FileAccess.get_file_as_bytes("res://vr/index.html"))
	elif path == "/frame":
		var q := {}
		for kv in target.get_slice("?", 1).split("&"):
			q[kv.get_slice("=", 0)] = kv.get_slice("=", 1)
		_last_req = Time.get_ticks_msec() / 1000.0
		_apply_pose(q)
		if _jpeg.is_empty() or int(q.get("since", "0")) >= _frame_id:
			_send(tls, "204 No Content", "text/plain", PackedByteArray())
		else:
			_send(tls, "200 OK", "image/jpeg", _jpeg, "X-Frame: %d\r\nAccess-Control-Expose-Headers: X-Frame\r\n" % _frame_id)
	else:
		_send(tls, "404 Not Found", "text/plain", "not found".to_utf8_buffer())


# Phone orientation (W3C alpha/beta/gamma + screen angle) -> turn the player by how much the head turned.
func _apply_pose(q: Dictionary) -> void:
	var pl := get_tree().get_first_node_in_group("player")
	var cam: Camera3D = pl.get("camera") if pl else null
	if cam == null:
		return
	var dx := float(q.get("dx", "0"))
	var dy := float(q.get("dy", "0"))
	if dx != 0.0 or dy != 0.0:            # no gyro: dragging a finger turns the head instead
		pl.rotation.y -= dx * 0.004
		cam.rotation.x = clampf(cam.rotation.x - dy * 0.004, -1.5, 1.5)
	if str(q.get("h", "0")) != "1":
		return
	var al := deg_to_rad(float(q.get("a", "0")))
	var be := deg_to_rad(float(q.get("b", "0")))
	var ga := deg_to_rad(float(q.get("g", "0")))
	var oa := deg_to_rad(float(q.get("o", "0")))
	var m := Basis.from_euler(Vector3(be, al, -ga), EULER_ORDER_YXZ) * Basis(Vector3.RIGHT, -PI / 2.0) * Basis(Vector3.BACK, -oa)
	var f := -m.z
	var yaw := atan2(-f.x, -f.z)
	var pitch := asin(clampf(f.y, -1.0, 1.0))
	_roll = atan2(m.x.y, m.y.y)
	if _have_prev:
		pl.rotation.y += angle_difference(_prev_ang.x, yaw)
		cam.rotation.x = clampf(cam.rotation.x + (pitch - _prev_ang.y), -1.5, 1.5)
	_prev_ang = Vector3(yaw, pitch, 0.0)
	_have_prev = true
