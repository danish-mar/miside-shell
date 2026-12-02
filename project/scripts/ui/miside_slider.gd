class_name MisideSlider
extends Control

signal value_changed(new_value: float)
signal scrub_started(value: float)
signal scrub_ended(value: float)

var value := 0.0:
	set(v):
		value = clampf(v, 0.0, 1.0)
		queue_redraw()

var dragging := false
var _hover := false
var _knob_scale := 1.0


func _init(p_height: float = 20.0) -> void:
	custom_minimum_size = Vector2(80.0, p_height)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(func() -> void: _hover = true)
	mouse_exited.connect(func() -> void: _hover = false)


func _process(delta: float) -> void:
	var target := 1.30 if (dragging or _hover) else 1.0
	if absf(_knob_scale - target) > 0.01:
		_knob_scale = lerpf(_knob_scale, target, 1.0 - exp(-18.0 * delta))
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			dragging = true
			_update_from_x(mb.position.x)
			scrub_started.emit(value)
			accept_event()
		elif dragging:
			dragging = false
			_update_from_x(mb.position.x)
			scrub_ended.emit(value)
			accept_event()
	elif event is InputEventMouseMotion and dragging:
		_update_from_x((event as InputEventMouseMotion).position.x)
		accept_event()


func _update_from_x(px: float) -> void:
	var pad := 6.0
	var w := maxf(size.x - pad * 2.0, 1.0)
	value = clampf((px - pad) / w, 0.0, 1.0)
	value_changed.emit(value)


func _draw() -> void:
	var pad := 6.0
	var track_h := 6.0
	var cy := size.y * 0.5
	var track_w := maxf(size.x - pad * 2.0, 1.0)
	var track_rect := Rect2(pad, cy - track_h * 0.5, track_w, track_h)

	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.08, 0.01, 0.10, 0.85)
	bg_sb.set_corner_radius_all(3)
	draw_style_box(bg_sb, track_rect)

	var fill_w := track_w * value
	if fill_w > 1.0:
		var fill_sb := StyleBoxFlat.new()
		fill_sb.bg_color = MisideTheme.ACCENT_PINK if (_hover or dragging) else MisideTheme.TEXT_ROSE
		fill_sb.set_corner_radius_all(3)
		draw_style_box(fill_sb, Rect2(pad, cy - track_h * 0.5, fill_w, track_h))

	var kx := pad + fill_w
	var kr := 5.5 * _knob_scale
	draw_circle(Vector2(kx, cy), kr + 1.5, MisideTheme.BORDER_SUBTLE)
	draw_circle(Vector2(kx, cy), kr, MisideTheme.TEXT_PRIMARY)
