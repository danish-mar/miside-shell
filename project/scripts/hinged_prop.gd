extends Node3D

var prompt_noun := "Open"
var open_angle := PI * 0.5
var open_sound := ""
var close_sound := ""
var box_size := Vector3(0.6, 0.8, 0.1)
var box_offset := Vector3.ZERO
var rotate_axis := "y"

var is_open := false
var _tween: Tween
var _audio: AudioStreamPlayer3D

func setup(noun: String, angle_rad: float, open_sfx: String, close_sfx: String,
		collider_size: Vector3, collider_offset: Vector3, axis := "y") -> void:
	prompt_noun = noun
	open_angle = angle_rad
	open_sound = open_sfx
	close_sound = close_sfx
	box_size = collider_size
	box_offset = collider_offset
	rotate_axis = axis

func _ready() -> void:
	var body := StaticBody3D.new()
	body.position = box_offset
	var shape := BoxShape3D.new()
	shape.size = box_size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)

	_audio = AudioStreamPlayer3D.new()
	_audio.position = box_offset
	_audio.max_distance = 10.0
	_audio.volume_db = -3.0
	add_child(_audio)

func get_prompt() -> String:
	return "[E] Close %s" % prompt_noun if is_open else "[E] Open %s" % prompt_noun

func interact() -> void:
	is_open = not is_open
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var prop := "rotation:" + rotate_axis
	_tween.tween_property(self, prop, open_angle if is_open else 0.0, 0.42)

	var path := open_sound if is_open else close_sound
	if _audio and not path.is_empty():
		var stream := load(path) as AudioStream
		if stream:
			_audio.stream = stream
			_audio.pitch_scale = randf_range(0.96, 1.04)
			_audio.play()
