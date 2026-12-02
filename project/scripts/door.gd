@tool
extends Node3D

const DOOR_LEAF_SCENE := preload("res://assets/door_leaf.glb")
const OPEN_SOUNDS := [
	"res://assets/audio/door_open_1.ogg",
	"res://assets/audio/door_open_2.ogg",
	"res://assets/audio/door_open_3.ogg",
	"res://assets/audio/door_open_4.ogg",
]
const CLOSE_SOUNDS := [
	"res://assets/audio/door_close_1.ogg",
	"res://assets/audio/door_close_2.ogg",
	"res://assets/audio/door_close_3.ogg",
]
const LOCKED_SOUND := "res://assets/audio/door_locked.ogg"

@export var locked := false
@export var attach_leaf_mesh := true

var is_open := false
var _hinge: Node3D
var _body: StaticBody3D
var _audio: AudioStreamPlayer3D
var _tween: Tween

var _angle := 0.0
var _target_angle := 0.0
var _open_sign := 1.0
var _manual_hold := false
var _open_streams := []
var _close_streams := []
var _locked_stream: AudioStream

func _ready() -> void:
	_build_door()
	if not Engine.is_editor_hint():
		_preload_audio()

func _preload_audio() -> void:
	for p in OPEN_SOUNDS:
		var s := load(p) as AudioStream
		if s: _open_streams.append(s)
	for p in CLOSE_SOUNDS:
		var s := load(p) as AudioStream
		if s: _close_streams.append(s)
	_locked_stream = load(LOCKED_SOUND) as AudioStream

func _exit_tree() -> void:
	if _audio:
		_audio.stop()
		_audio.stream = null
	_open_streams.clear()
	_close_streams.clear()
	_locked_stream = null

func _build_door() -> void:
	_hinge = Node3D.new()
	add_child(_hinge)

	if attach_leaf_mesh and DOOR_LEAF_SCENE:
		_hinge.add_child(DOOR_LEAF_SCENE.instantiate())

	_body = StaticBody3D.new()
	_body.position = Vector3(0.0, 1.10, 0.50) if attach_leaf_mesh else Vector3(-0.53, 1.10, 4.71)
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.11, 2.20, 1.02) if attach_leaf_mesh else Vector3(1.04, 2.20, 0.14)
	var col := CollisionShape3D.new()
	col.shape = shape
	_body.add_child(col)
	_hinge.add_child(_body)

	if not Engine.is_editor_hint():
		_audio = AudioStreamPlayer3D.new()
		_audio.position = _body.position
		_audio.max_distance = 12.0
		_audio.volume_db = -3.0
		add_child(_audio)

func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or locked or not _hinge:
		return

	# the player and Mita both push doors open by walking into them (she used to stop at every door but the kitchen's)
	var near_any := false
	for actor in [get_tree().get_first_node_in_group("player"), get_tree().get_first_node_in_group("mita")]:
		var body := actor as CharacterBody3D
		if body == null:
			continue
		var is_player: bool = body.is_in_group("player")
		var lp := to_local(body.global_position)
		var in_span := lp.z >= -0.15 and lp.z <= 1.15
		var dist_x := absf(lp.x)
		var moving := Vector2(body.velocity.x, body.velocity.z).length() > 0.25
		if not is_open and in_span and dist_x < 0.62 and (moving or dist_x < 0.45):
			_open_sign = 1.0 if lp.x < 0.0 else -1.0
			_target_angle = _open_sign * deg_to_rad(86.0)
			_manual_hold = false
			near_any = true
			_set_opened()
			if is_player and body.has_method("trigger_hand_push"):
				body.call("trigger_hand_push", 0.55)
		elif is_open and not _manual_hold and in_span and dist_x < 0.78:
			near_any = true
			_target_angle = _open_sign * deg_to_rad(86.0)
			if is_player and dist_x < 0.50 and moving and body.has_method("trigger_hand_push"):
				body.call("trigger_hand_push", 0.25)
	if is_open and not _manual_hold and not near_any:
		_target_angle = 0.0

	if not is_open:
		return

	# Spring-hinge motion: fast yield when pushed, soft spring return to latch
	var rate := 11.0 if absf(_target_angle) > 0.01 else 3.8
	_angle = lerpf(_angle, _target_angle, 1.0 - exp(-rate * delta))
	if _target_angle == 0.0:
		_angle = move_toward(_angle, 0.0, 0.25 * delta)
	_hinge.rotation.y = _angle

	if _target_angle == 0.0 and absf(_angle) < deg_to_rad(1.5):
		_set_closed()

func _set_opened() -> void:
	if is_open:
		return
	is_open = true
	_body.collision_layer = 0
	_play_sound(_open_streams)

func _set_closed() -> void:
	is_open = false
	_manual_hold = false
	_angle = 0.0
	_hinge.rotation.y = 0.0
	_body.collision_layer = 1
	_play_sound(_close_streams)

func get_prompt() -> String:
	return "[E] Locked" if locked else ""

func interact() -> void:
	interact_from(null)

func interact_from(actor: Node3D) -> void:
	if Engine.is_editor_hint() or not _hinge:
		return
	if locked:
		_play_sound([_locked_stream] if _locked_stream else [])
		if _tween and _tween.is_valid():
			_tween.kill()
		_tween = create_tween()
		_tween.tween_property(_hinge, "rotation:z", deg_to_rad(1.2), 0.06)
		_tween.tween_property(_hinge, "rotation:z", 0.0, 0.12)
		return

	# Optional manual push if pressed with E
	if not is_open:
		_open_sign = 1.0 if (actor == null or actor.global_position.x < global_position.x) else -1.0
		_target_angle = _open_sign * deg_to_rad(86.0)
		_manual_hold = true
		_set_opened()
	else:
		_manual_hold = false
		_target_angle = 0.0

func _play_sound(streams: Array) -> void:
	if not _audio or streams.is_empty():
		return
	var stream := streams[randi() % streams.size()] as AudioStream
	if stream:
		_audio.stream = stream
		_audio.pitch_scale = randf_range(0.95, 1.05)
		_audio.play()
