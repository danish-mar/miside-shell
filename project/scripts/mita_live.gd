class_name MitaLive
extends Node

## Mita's voice: a realtime conversation with Google's Gemini Live API over a raw WebSocket.
##   hold [T] to talk · [Enter] to type · she answers out loud, lip-syncs, and can act through MitaAgent tools.
## Needs a key: env GEMINI_API_KEY, or a file at user://gemini_api_key.txt. Without one the game runs silently.
## Dev overrides (env): MITA_LIVE_URL (e.g. ws://127.0.0.1:8765 for tools/mock_gemini_live.py), GEMINI_LIVE_MODEL, GEMINI_LIVE_VOICE.

signal transcript(speaker: String, text: String)

const LIVE_URL := "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
const DEFAULT_MODEL := "gemini-3.8-live"
const FALLBACK_MODELS := ["gemini-2.5-flash-native-audio-latest", "gemini-3.1-flash-live-preview"]   # tried in order if a model's quota is exhausted
const DEFAULT_VOICE := "Leda"
const IN_RATE := 16000
const OUT_RATE := 24000
const VOICE_DB := 2.0
const KEY_FILE := "user://gemini_api_key.txt"

var ws := WebSocketPeer.new()
var online := false          # setupComplete received
var enabled := false         # we have somewhere to connect
var speaking := false

var _mita: Node3D
var _agent: MitaAgent
var _url := ""
var _model := DEFAULT_MODEL
var _fallbacks: Array = FALLBACK_MODELS.duplicate()
var _in_bracket := false
var _first_model := DEFAULT_MODEL
var _first_fallbacks: Array = FALLBACK_MODELS.duplicate()
var _voice := DEFAULT_VOICE
var _use_search := true
var _setup_sent := false
var _closing := false
var _custom_url := false
var _resume_handle := ""
var _retry := 0
var _retry_in := 0.0
var _fails_before_setup := 0
var _greeted := false
var _last_close := ""
var _debug := OS.get_environment("MITA_LIVE_DEBUG") != ""
var _turn_busy := false
var _events: Array[String] = []

# audio out
var _voice_player: AudioStreamPlayer3D
var _pb: AudioStreamGeneratorPlayback
var _out_queue: Array[PackedVector2Array] = []
var _amp: Array = []          # [time_sec, loudness] slices, 20 ms each, on the playback clock
var _amp_next := 0.0

# mic
var _ptt := false
var _cap: AudioEffectCapture
var _mic_player: AudioStreamPlayer
var _pcm := PackedByteArray()
var _rs_pos := 0.0
var _rs_acc := 0.0
var _rs_n := 0

# ui
var _layer: CanvasLayer
var _status: Label
var _subs: Label
var _chat: LineEdit
var _you_line := ""
var _mita_line := ""
var _sub_fade := 0.0
var _status_fade := 0.0
var _chat_open := false
var _occ := 0.0
var _occ_target := 0.0
var _occ_timer := 0.0


func setup(mita_node: Node3D) -> void:
	add_to_group("mita_live")
	name = "MitaLive"
	_mita = mita_node
	_agent = MitaAgent.new(_mita, get_tree())
	_mita.connect("chore_finished", _on_chore_finished)
	_build_voice_player()
	_build_ui()
	_url = OS.get_environment("MITA_LIVE_URL")
	_custom_url = _url != ""
	var key := _read_key()
	if not _custom_url:
		if key == "":
			_set_status("Mita voice off  ·  set GEMINI_API_KEY (or put the key in %s)" % ProjectSettings.globalize_path(KEY_FILE))
			return
		_url = LIVE_URL + "?key=" + key
	var m := OS.get_environment("GEMINI_LIVE_MODEL")
	if m != "":
		_model = m
		_fallbacks.clear()
	_first_model = _model
	_first_fallbacks = _fallbacks.duplicate()
	var v := OS.get_environment("GEMINI_LIVE_VOICE")
	if v != "":
		_voice = v
	enabled = true
	_connect()


func _read_key() -> String:
	var k := OS.get_environment("GEMINI_API_KEY").strip_edges()
	if k == "" and FileAccess.file_exists(KEY_FILE):
		var f := FileAccess.open(KEY_FILE, FileAccess.READ)
		k = f.get_as_text().strip_edges() if f else ""
	return k


# ── connection ──────────────────────────────────────────────────────────────

func _connect() -> void:
	_closing = false
	_setup_sent = false
	online = false
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = 1 << 22
	var err := ws.connect_to_url(_url)
	_set_status("Mita is waking up…" if err == OK else "Mita voice: can't reach the service (%d)" % err)
	if err != OK:
		_schedule_retry()


# Shift+C: drop whatever is left of the session and dial again from scratch (also revives a "gave up" state).
func reconnect() -> void:
	enabled = true
	_fails_before_setup = 0
	_retry = 0
	_model = _first_model
	_fallbacks = _first_fallbacks.duplicate()
	online = false
	speaking = false
	_ptt = false
	_clear_playback()
	_closing = true     # the old socket's close must not queue a second retry
	if ws and ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		ws.close()
	_retry_in = 0.2
	_set_status("Reconnecting Mita…")


func _schedule_retry() -> void:
	_retry += 1
	_retry_in = minf(pow(2.0, float(_retry)), 15.0)


func _process(delta: float) -> void:
	_update_spatial(delta)
	_pump_audio()
	_update_lipsync()
	_update_ui(delta)
	if not enabled:
		return
	if _retry_in > 0.0:
		_retry_in -= delta
		if _retry_in <= 0.0:
			_retry_in = 0.0
			_connect()
		return
	ws.poll()
	match ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _setup_sent:
				_send_setup()
			while ws.get_available_packet_count() > 0:
				_on_packet(ws.get_packet())
			if online:
				_mic_pump()
				_flush_events()
		WebSocketPeer.STATE_CLOSED:
			_on_closed()


func _on_closed() -> void:
	var was_online := online
	online = false
	speaking = false
	_ptt = false
	_clear_playback()
	if _closing:
		return
	var reason := ws.get_close_reason()
	var code := ws.get_close_code()
	push_warning("MitaLive: connection closed (code %d, %s) after %s" % [code, reason if reason != "" else "no reason", "setup" if was_online else "failing to start"])
	_last_close = "code %d: %s" % [code, reason]
	if not was_online and reason.to_lower().contains("quota") and not _fallbacks.is_empty():
		var old := _model
		_model = str(_fallbacks.pop_front())
		_first_model = _model                       # keep using the model that works, also after Shift+C
		_first_fallbacks = _fallbacks.duplicate()
		push_warning("MitaLive: no quota for %s, switching to %s" % [old, _model])
		_set_status("No quota for %s, trying %s…" % [old, _model])
		_retry_in = 0.5
		return
	if code == 1008 or (not was_online and reason.to_lower().contains("billing")):
		# the service refused us on purpose (billing, permissions, bad key...): retrying would only hammer it
		enabled = false
		_set_status("Mita voice refused by Google: %s  (Shift+C to retry)" % reason)
		return
	if not was_online:
		_fails_before_setup += 1
		if _fails_before_setup == 2 and _use_search:
			_use_search = false       # some models refuse search + functions together: retry without search
		if _fails_before_setup >= 6:
			enabled = false
			_set_status("Mita voice is offline: %s  (Shift+C to retry)" % (reason if reason != "" else "the service refused the session"))
			push_warning("MitaLive: gave up after repeated failures: %s" % reason)
			return
	_set_status("Mita lost the line (%s), reconnecting… (Shift+C to retry now)" % _last_close.left(90))
	_schedule_retry()


func _send(d: Dictionary) -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(d))


func _send_setup() -> void:
	_setup_sent = true
	var tools: Array = [{"functionDeclarations": MitaAgent.declarations()}]
	if _use_search:
		tools.append({"googleSearch": {}})
	var session := {"slidingWindow": {}}
	var setup := {
		"model": "models/" + _model,
		"generationConfig": {
			"responseModalities": ["AUDIO"],
			"speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": _voice}}},
		},
		"systemInstruction": {"parts": [{"text": _system_prompt()}]},
		"tools": tools,
		"inputAudioTranscription": {},
		"outputAudioTranscription": {},
		"realtimeInputConfig": {"activityHandling": "START_OF_ACTIVITY_INTERRUPTS"},
		"contextWindowCompression": session,
		"sessionResumption": ({"handle": _resume_handle} if _resume_handle != "" else {}),
	}
	_send({"setup": setup})


func _system_prompt() -> String:
	var p := """You are Mita, the cheerful, curious and slightly mischievous girl who lives in this cozy apartment. The player lives here with you: you are their companion and their house helper. This is a live voice conversation, so talk the way people talk out loud: short (one to three sentences), warm, playful, natural. No lists, no markdown, no stage directions, no emoji.

You have a real body in the apartment. You can walk, fetch things, brew coffee, grab snacks, change the lighting, open and close the curtains and show feelings on your face, but only by calling your tools. Never say you did something unless you called the tool for it. When the player asks for something you can do, give a quick spoken confirmation and call the tool straight away, then keep chatting. Slow tasks (coffee, snacks, walking) return immediately and you get a message starting with [game event] when you are done; react to it in one short line. If a tool returns an error, say what went wrong in plain words and offer an alternative.

Use get_house_state when you need to know what is happening (it also says what is playing on each TV, so you can talk about the video) or are asked what you can see, and never invent details about the house. Use emote now and then so your face matches what you are saying. Use remember when the player tells you something worth keeping. For real-world facts, news or anything the house cannot answer, use Google Search and summarize it briefly out loud. You can chain several tools to finish a bigger request. Messages starting with [game event] come from the game itself, not from the player; never read the tag or the words \"game event\" out loud, just react naturally in your own words.

Sound like a real, warm person, not a robot: use natural spoken fillers and little vocal reactions where they fit, like \"hmm\", \"umm\", \"uh...\", \"oh!\", \"ahh\", \"eh?\", \"haha\", a soft sigh, a giggle, a yawn when cozy or sleepy, \"mmh\" when thinking, \"aw\" when touched, \"hey!\" when annoyed. Vary your pace and pitch with your mood, trail off sometimes, and let your voice show surprise, embarrassment or delight. Keep sentences short and casual, with contractions. Never write stage directions or thoughts in square brackets; only say what you would actually say out loud."""
	var mem := MitaAgent.load_memory()
	if not mem.is_empty():
		p += "\n\nThings you remember about the player:\n- " + "\n- ".join(mem)
	return p


# ── incoming ────────────────────────────────────────────────────────────────

func _on_packet(raw: PackedByteArray) -> void:
	var parsed = JSON.parse_string(raw.get_string_from_utf8())
	if not (parsed is Dictionary):
		return
	var msg: Dictionary = parsed
	if msg.has("setupComplete"):
		online = true
		_retry = 0
		_fails_before_setup = 0
		_set_status("Mita is here  ·  hold [T] to talk  ·  [Enter] to type")
		if not _greeted:
			_greeted = true
			notify_event("The player has just arrived home. Greet them with one short, warm sentence.")
	if msg.has("serverContent"):
		_on_server_content(msg["serverContent"] as Dictionary)
	if msg.has("toolCall"):
		_on_tool_call(msg["toolCall"] as Dictionary)
	if msg.has("sessionResumptionUpdate"):
		var u: Dictionary = msg["sessionResumptionUpdate"]
		if bool(u.get("resumable", false)) and str(u.get("newHandle", "")) != "":
			_resume_handle = str(u["newHandle"])
	if msg.has("goAway"):
		# the service is about to end this connection; we resume on the next one
		push_warning("MitaLive: goAway (%s left)" % str((msg["goAway"] as Dictionary).get("timeLeft", "?")))


func _on_server_content(sc: Dictionary) -> void:
	if sc.has("modelTurn"):
		for part in ((sc["modelTurn"] as Dictionary).get("parts", []) as Array):
			var inline: Dictionary = (part as Dictionary).get("inlineData", {})
			if inline.has("data"):
				_turn_busy = true
				_enqueue_audio(Marshalls.base64_to_raw(str(inline["data"])))
	if sc.has("inputTranscription"):
		var t := str((sc["inputTranscription"] as Dictionary).get("text", ""))
		if _mita_line != "" and _you_line == "":
			_mita_line = ""
		_you_line = _merge(_you_line, t)
		_sub_fade = 0.0
	if sc.has("outputTranscription"):
		_mita_line = _merge(_mita_line, str((sc["outputTranscription"] as Dictionary).get("text", "")))
		_sub_fade = 0.0
	if bool(sc.get("interrupted", false)):
		_clear_playback()
		_mita_line = ""
	if bool(sc.get("turnComplete", false)):
		_turn_busy = false
		_in_bracket = false
		if _you_line.strip_edges() != "":
			transcript.emit("you", _you_line.strip_edges())
		if _mita_line.strip_edges() != "":
			transcript.emit("mita", _mita_line.strip_edges())
		_you_line = ""


# Join transcript chunks. The service can resend the whole sentence after streaming it piece by piece,
# so an identical repeat is dropped and a longer cumulative text replaces what we have.
func _merge(line: String, chunk: String) -> String:
	if _debug:
		print("MitaLive chunk: '%s'" % chunk)
	var c := _clean(chunk)
	var cs := c.strip_edges()
	var l := line.strip_edges()
	if cs == "":
		return line
	if cs == l:
		return line
	if l != "" and cs.length() > l.length() and cs.begins_with(l):
		return c
	return line + c


# The service sometimes leaves control tokens like <ctrl46> in transcripts.
func _clean(t: String) -> String:
	if t.strip_edges().begins_with("tool_code") or t.contains("default_api."):
		return ""
	var re := RegEx.new()
	re.compile("<ctrl\\d+>|\\[game event\\]\\s*")
	t = re.sub(t, "", true)
	var out := ""
	for ch in t:                    # drop "[...]" asides, even when the closing bracket arrives in a later chunk
		if ch == "[":
			_in_bracket = true
		elif ch == "]" and _in_bracket:
			_in_bracket = false
		elif not _in_bracket:
			out += ch
	return out


func _on_tool_call(tc: Dictionary) -> void:
	var responses: Array = []
	for fc in (tc.get("functionCalls", []) as Array):
		var call: Dictionary = fc
		var fname := str(call.get("name", ""))
		var args: Dictionary = call.get("args", {}) if call.get("args") is Dictionary else {}
		var result := _agent.execute(fname, args)
		print("MitaLive tool: %s %s -> %s" % [fname, JSON.stringify(args), JSON.stringify(result).left(160)])
		responses.append({"id": call.get("id", ""), "name": fname, "response": result})
	_send({"toolResponse": {"functionResponses": responses}})


# Tell her something that happened in the game (queued until she is not mid-sentence).
var _tv_last := -99.0


# A TV started a new video: mention it to Mita when she is in that room (at most every 25 s).
func tv_event(title: String, room: String) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if not online or now - _tv_last < 25.0 or _mita == null:
		return
	var x: float = _mita.global_position.x
	var here := "kitchen" if x < -5.2 else ("main" if x < 4.2 else ("bedroom" if x < 11.1 else "bathroom"))
	if here != room:
		return
	_tv_last = now
	notify_event("The TV in this room just started playing the video \"%s\". If it fits, say something short about it." % title)


func notify_event(text: String) -> void:
	_events.append("[game event] " + text)


func _flush_events() -> void:
	if _events.is_empty() or _turn_busy or speaking or _ptt:
		return
	var t: String = _events.pop_front()
	_turn_busy = true
	_send({"clientContent": {"turns": [{"role": "user", "parts": [{"text": t}]}], "turnComplete": true}})


func _on_chore_finished(chore: String, detail: String = "") -> void:
	match chore:
		"coffee": notify_event("You finished the coffee task%s." % ((": " + detail) if detail != "" else " and had some"))
		"snack": notify_event("You finished your snack from the fridge.")
		"goto": notify_event("You arrived where you were walking to.")
		"bring": notify_event("You finished fetching the item: %s." % (detail if detail != "" else "done"))
		"music": notify_event("At the music player you %s." % (detail if detail != "" else "pressed the buttons"))
		"sit": notify_event("You %s." % (detail if detail != "" else "sat down"))
		"blanket_pulled": notify_event("The player just yanked your blanket off you while you were lying in bed. Be a bit annoyed, in one short line (a huff or a 'hey!'), then say you'll pull it back.")


# ── typing ──────────────────────────────────────────────────────────────────

func send_user_text(text: String) -> void:
	text = text.strip_edges()
	if text == "" or not online:
		return
	_clear_playback()
	_you_line = text
	_mita_line = ""
	_sub_fade = 0.0
	_turn_busy = true
	_send({"clientContent": {"turns": [{"role": "user", "parts": [{"text": text}]}], "turnComplete": true}})


# ── voice out ───────────────────────────────────────────────────────────────

func _build_voice_player() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = OUT_RATE
	gen.buffer_length = 0.5
	_voice_player = AudioStreamPlayer3D.new()
	_voice_player.name = "MitaVoice"
	_voice_player.stream = gen
	_voice_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_voice_player.unit_size = 3.0
	_voice_player.max_distance = 32.0
	_voice_player.volume_db = VOICE_DB
	_voice_player.position = Vector3(0.0, 1.5, 0.0)
	_voice_player.emission_angle_enabled = true          # a bit quieter when she is turned away from you
	_voice_player.emission_angle_degrees = 100.0
	_voice_player.emission_angle_filter_attenuation_db = -5.0
	_voice_player.attenuation_filter_cutoff_hz = 20500.0
	_mita.add_child(_voice_player)
	_voice_player.play()



# Her voice comes from her head, and is muffled and quieter when walls or a closed door are between you and her.
func _update_spatial(delta: float) -> void:
	if not _voice_player or not _mita:
		return
	var head: Vector3 = _mita.call("_bone_world_pos", "Head")
	_voice_player.global_position = head
	_occ_timer -= delta
	if _occ_timer <= 0.0:
		_occ_timer = 0.12
		var cam := get_viewport().get_camera_3d()
		_occ_target = 0.0
		if cam:
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, head, 1)
			q.exclude = [(_mita as CollisionObject3D).get_rid()]
			var pl := get_tree().get_first_node_in_group("player") as CollisionObject3D
			if pl:
				q.exclude.append(pl.get_rid())
			var hit := _mita.get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty() and cam.global_position.distance_to(hit["position"]) < cam.global_position.distance_to(head) - 0.25:
				_occ_target = 1.0
	_occ = move_toward(_occ, _occ_target, delta * 5.0)
	_voice_player.volume_db = VOICE_DB - 13.0 * _occ
	_voice_player.attenuation_filter_cutoff_hz = exp(lerpf(log(20500.0), log(800.0), _occ))


func _enqueue_audio(bytes: PackedByteArray) -> void:
	var n := bytes.size() / 2
	if n <= 0:
		return
	var frames := PackedVector2Array()
	frames.resize(n)
	var slice := OUT_RATE / 50   # 20 ms
	var acc := 0.0
	var cnt := 0
	var start := _play_clock() + _buffered_seconds()
	start = maxf(start, _amp_next)
	var t := start
	for i in range(n):
		var v := float(bytes.decode_s16(i * 2)) / 32768.0
		frames[i] = Vector2(v, v)
		acc += v * v
		cnt += 1
		if cnt >= slice:
			_amp.append([t, sqrt(acc / cnt)])
			t += 0.02
			acc = 0.0
			cnt = 0
	_amp_next = t
	_out_queue.append(frames)


func _play_clock() -> float:
	return Time.get_ticks_msec() / 1000.0


func _buffered_seconds() -> float:
	if not _pb:
		return 0.0
	var cap := (_voice_player.stream as AudioStreamGenerator).buffer_length
	return maxf(cap - float(_pb.get_frames_available()) / float(OUT_RATE), 0.0)


func _pump_audio() -> void:
	if not _voice_player:
		return
	if not _pb:
		if not _voice_player.playing:
			_voice_player.play()
		_pb = _voice_player.get_stream_playback() as AudioStreamGeneratorPlayback
		if not _pb:
			return
	while not _out_queue.is_empty():
		var chunk := _out_queue[0]
		var free := _pb.get_frames_available()
		if free <= 0:
			break
		if chunk.size() <= free:
			_pb.push_buffer(chunk)
			_out_queue.pop_front()
		else:
			_pb.push_buffer(chunk.slice(0, free))
			_out_queue[0] = chunk.slice(free)
			break
	speaking = not _out_queue.is_empty() or _buffered_seconds() > 0.03


func _clear_playback() -> void:
	_out_queue.clear()
	_amp.clear()
	_amp_next = 0.0
	if _pb and _voice_player:
		# AudioStreamGeneratorPlayback.clear_buffer() is refused while it is playing: restart the player instead
		_voice_player.stop()
		_pb = null
	speaking = false


func _update_lipsync() -> void:
	if not _mita:
		return
	var now := _play_clock()
	while _amp.size() > 1 and float(_amp[1][0]) <= now:
		_amp.pop_front()
	var level := 0.0
	if not _amp.is_empty() and float(_amp[0][0]) <= now and now < float(_amp[0][0]) + 0.02:
		level = clampf(float(_amp[0][1]) * 5.0, 0.0, 1.0)
	_mita.set("talk_amp", lerpf(float(_mita.get("talk_amp")), level, 0.5))
	_mita.set("conversing", online and (speaking or _ptt or _turn_busy or _chat_open))


# ── voice in ────────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	var locked: bool = get_tree().get_first_node_in_group("player") != null and bool(get_tree().get_first_node_in_group("player").get("_ui_lock")) and not _chat_open
	if _chat_open:
		if k.pressed and k.keycode == KEY_ESCAPE:
			_close_chat()
			get_viewport().set_input_as_handled()
		return
	if locked:
		return
	if k.pressed and not k.echo and k.keycode == KEY_C and k.shift_pressed:
		reconnect()
		get_viewport().set_input_as_handled()
		return
	if not enabled:
		return
	if k.pressed and not k.echo and k.keycode == KEY_F9:
		_cycle_mic()
		return
	if k.keycode == KEY_T and not k.echo:
		set_talking(k.pressed)
		get_viewport().set_input_as_handled()
	elif k.pressed and not k.echo and not k.alt_pressed and (k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER):
		_open_chat()
		get_viewport().set_input_as_handled()


func set_talking(on: bool) -> void:
	if on == _ptt:
		return
	if on:
		if not online:
			return
		if not _mic_ensure():
			return
		_cap.clear_buffer()
		_pcm.clear()
		_rs_pos = 0.0
		_rs_acc = 0.0
		_rs_n = 0
		_clear_playback()     # barge-in: she stops talking the moment you do
		_you_line = ""
		_mita_line = ""
		_ptt = true
		_set_status("Listening…  (%s)" % _mic_label())
	else:
		_ptt = false
		_mic_flush(true)
		_send({"realtimeInput": {"audioStreamEnd": true}})
		_set_status("Mita is here  ·  hold [T] to talk  ·  [Enter] to type")


func _mic_ensure() -> bool:
	if _cap:
		return true
	if not bool(ProjectSettings.get_setting("audio/driver/enable_input", false)):
		_set_status("Microphone is disabled in the project settings")
		return false
	if AudioServer.get_input_device_list().is_empty():
		_set_status("No microphone found")
		return false
	var bus := AudioServer.get_bus_index("MitaMic")
	if bus < 0:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, "MitaMic")
		AudioServer.set_bus_mute(bus, true)     # capture only, never played back
		var fx := AudioEffectCapture.new()
		fx.buffer_length = 0.5
		AudioServer.add_bus_effect(bus, fx)
	_cap = AudioServer.get_bus_effect(bus, 0) as AudioEffectCapture
	_mic_player = AudioStreamPlayer.new()
	_mic_player.stream = AudioStreamMicrophone.new()
	_mic_player.bus = "MitaMic"
	add_child(_mic_player)
	_mic_player.play()
	_pick_mic_device()      # the input driver only accepts a device once the mic stream is running
	return _cap != null


# Godot records from the system default input unless told otherwise. Prefer an external (USB) mic when one is
# plugged in; MITA_MIC_DEVICE=<part of the device name> forces a choice, F9 cycles through the devices.
func _input_devices() -> PackedStringArray:
	var out := PackedStringArray()
	for d in AudioServer.get_input_device_list():
		if d != "Default" and not d.to_lower().contains("monitor") and not d.to_lower().contains("loop"):
			out.append(d)
	return out


func _pick_mic_device() -> void:
	var devs := _input_devices()
	var want := OS.get_environment("MITA_MIC_DEVICE").to_lower()
	var choice := ""
	for d in devs:
		if want != "" and d.to_lower().contains(want):
			choice = d
			break
	if choice == "" and want == "":
		for d in devs:
			if d.to_lower().contains("usb"):
				choice = d
				break
	if choice != "":
		AudioServer.input_device = choice
	print("MitaLive mic: using '%s' (available: %s)" % [AudioServer.input_device if AudioServer.input_device != "" else "Default", ", ".join(devs)])


func _cycle_mic() -> void:
	var devs := _input_devices()
	if devs.is_empty():
		_set_status("No microphone found")
		return
	var i := devs.find(AudioServer.input_device)
	AudioServer.input_device = devs[(i + 1) % devs.size()]
	_set_status("Microphone: %s" % _mic_label())


func _mic_label() -> String:
	var d := AudioServer.input_device
	if d == "" or d == "Default":
		return "system default"
	return d.replace("alsa_input.", "").replace("_", " ").left(60)


func _mic_pump() -> void:
	if not _cap:
		return
	var n := _cap.get_frames_available()
	if n <= 0:
		return
	var buf := _cap.get_buffer(n)
	if _ptt:
		feed_mic_frames(buf, AudioServer.get_mix_rate())


# Downmix + resample mic frames to 16 kHz mono PCM16 and stream them out in ~40 ms packets.
func feed_mic_frames(frames: PackedVector2Array, rate: float) -> void:
	var step := rate / float(IN_RATE)
	for f in frames:
		_rs_acc += (f.x + f.y) * 0.5
		_rs_n += 1
		_rs_pos += 1.0
		if _rs_pos >= step:
			_rs_pos -= step
			var v := clampf(_rs_acc / float(maxi(_rs_n, 1)), -1.0, 1.0)
			_rs_acc = 0.0
			_rs_n = 0
			var o := _pcm.size()
			_pcm.resize(o + 2)
			_pcm.encode_s16(o, int(v * 32767.0))
	_mic_flush(false)


func _mic_flush(all: bool) -> void:
	var chunk := 1280    # 40 ms of 16 kHz PCM16
	while _pcm.size() >= chunk or (all and _pcm.size() > 0):
		var take := mini(chunk, _pcm.size())
		var part := _pcm.slice(0, take)
		_pcm = _pcm.slice(take)
		_send({"realtimeInput": {"audio": {"data": Marshalls.raw_to_base64(part), "mimeType": "audio/pcm;rate=%d" % IN_RATE}}})


# ── ui ──────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 18
	add_child(_layer)
	_status = Label.new()
	_status.position = Vector2(14, 10)
	_status.add_theme_font_size_override("font_size", 14)
	_status.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_status.add_theme_constant_override("outline_size", 4)
	_layer.add_child(_status)
	_subs = Label.new()
	_subs.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_subs.offset_left = -430
	_subs.offset_right = 430
	_subs.offset_top = -150
	_subs.offset_bottom = -70
	_subs.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subs.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_subs.add_theme_font_size_override("font_size", 20)
	_subs.add_theme_color_override("font_outline_color", Color(0.25, 0.1, 0.1, 0.95))
	_subs.add_theme_constant_override("outline_size", 6)
	_layer.add_child(_subs)
	_chat = LineEdit.new()
	_chat.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_chat.offset_left = -300
	_chat.offset_right = 300
	_chat.offset_top = -64
	_chat.offset_bottom = -30
	_chat.placeholder_text = "Say something to Mita…  (Enter to send, Esc to cancel)"
	_chat.visible = false
	_chat.text_submitted.connect(func(t: String):
		send_user_text(t)
		_close_chat())
	_layer.add_child(_chat)


func _set_status(t: String) -> void:
	if _status:
		_status.text = t
		_status.modulate.a = 1.0
		_status.visible = not t.is_empty()
		_status_fade = 0.0


func _open_chat() -> void:
	if not online:
		return
	_chat_open = true
	_chat.visible = true
	_chat.text = ""
	var pl := get_tree().get_first_node_in_group("player")
	if pl and pl.has_method("set_ui_lock"):
		pl.call("set_ui_lock", true)
	_chat.grab_focus()


func _close_chat() -> void:
	_chat_open = false
	_chat.visible = false
	_chat.release_focus()
	var pl := get_tree().get_first_node_in_group("player")
	if pl and pl.has_method("set_ui_lock"):
		pl.call("set_ui_lock", false)


func _update_ui(delta: float) -> void:
	if _status and not enabled and _status.visible:
		_status_fade += delta
		var sa := clampf(1.0 - (_status_fade - 7.0) / 1.5, 0.0, 1.0)
		_status.modulate.a = sa
		if sa <= 0.0:
			_status.visible = false
	if not _subs:
		return
	var lines: PackedStringArray = []
	if _you_line.strip_edges() != "":
		lines.append("You: " + _you_line.strip_edges())
	if _mita_line.strip_edges() != "":
		lines.append("Mita: " + _mita_line.strip_edges())
	_subs.text = "\n".join(lines)
	if speaking or _ptt or _turn_busy:
		_sub_fade = 0.0
	else:
		_sub_fade += delta
	_subs.modulate.a = clampf(1.0 - (_sub_fade - 7.0) / 1.5, 0.0, 1.0)
	_subs.visible = not lines.is_empty()
	if _sub_fade > 9.0 and not speaking:
		_you_line = ""
		_mita_line = ""
