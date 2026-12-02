class_name MisideIconButton
extends Button

enum Glyph { NONE, PLAY, PAUSE, PREV, NEXT, VOL_UP, VOL_DOWN, MUTE, UNMUTE, SHUFFLE, LOOP, GEAR, CLOSE, TEXT_ONLY }

var glyph: int = Glyph.NONE
var accent := false
var active := false
var icon_color := MisideTheme.TEXT_PRIMARY
var _hover_t := 0.0
var _tex_icon: Texture2D
var _flip_tex := false


func _init(p_glyph: int = Glyph.NONE, p_size: Vector2 = Vector2(40, 40), p_accent: bool = false, p_tooltip: String = "") -> void:
	glyph = p_glyph
	accent = p_accent
	custom_minimum_size = p_size
	tooltip_text = p_tooltip
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	flat = true
	if glyph == Glyph.NEXT or glyph == Glyph.PREV:
		if ResourceLoader.exists(MisideTheme.TEX_NEXT):
			_tex_icon = load(MisideTheme.TEX_NEXT) as Texture2D
		_flip_tex = (glyph == Glyph.PREV)
	elif glyph == Glyph.CLOSE:
		if ResourceLoader.exists(MisideTheme.TEX_BACK_ARROW):
			_tex_icon = load(MisideTheme.TEX_BACK_ARROW) as Texture2D
		_flip_tex = true


func set_glyph(new_glyph: int) -> void:
	if glyph == new_glyph:
		return
	glyph = new_glyph
	queue_redraw()


func set_active(on: bool) -> void:
	if active == on:
		return
	active = on
	queue_redraw()


func _process(delta: float) -> void:
	var target := 1.0 if is_hovered() else 0.0
	if absf(_hover_t - target) > 0.005:
		_hover_t = lerpf(_hover_t, target, 1.0 - exp(-18.0 * delta))
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var bg := MisideTheme.ACCENT_PINK if accent else MisideTheme.SURFACE_CARD.lerp(MisideTheme.SURFACE_HOVER, _hover_t)
	if active and not accent:
		bg = MisideTheme.SURFACE_HOVER
	if button_pressed:
		bg = bg.darkened(0.18)

	var radius := minf(r.size.x, r.size.y) * 0.5 if accent else float(MisideTheme.RADIUS_INNER)
	var sb := MisideTheme.make_box(
		bg,
		MisideTheme.BORDER_BRIGHT if (accent or active or _hover_t > 0.4) else MisideTheme.BORDER_SUBTLE,
		int(roundf(radius)),
		1, 0, 0
	)
	draw_style_box(sb, r)

	var c := r.size * 0.5
	var col := Color(0.12, 0.02, 0.14) if accent else (MisideTheme.ACCENT_PINK if active else icon_color)
	var sc := minf(r.size.x, r.size.y) * 0.24

	if _tex_icon:
		var isz := minf(r.size.x, r.size.y) * (0.56 if glyph == Glyph.CLOSE else 0.46)
		draw_set_transform(c, 0.0, Vector2(-1.0 if _flip_tex else 1.0, 1.0))
		var dst := Rect2(-Vector2(isz, isz) * 0.5, Vector2(isz, isz))
		var tint := Color.WHITE if glyph == Glyph.CLOSE else col
		draw_texture_rect(_tex_icon, dst, false, tint)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return

	match glyph:
		Glyph.PLAY:
			# Optical +10% horizontal shift for play triangle
			var ox := sc * 0.14
			var pts := PackedVector2Array([
				c + Vector2(-sc * 0.55 + ox, -sc * 0.78),
				c + Vector2( sc * 0.85 + ox,  0.0),
				c + Vector2(-sc * 0.55 + ox,  sc * 0.78),
			])
			draw_colored_polygon(pts, col)
		Glyph.PAUSE:
			var bw := sc * 0.36
			var bh := sc * 1.4
			var gap := sc * 0.30
			draw_rect(Rect2(c.x - gap - bw, c.y - bh * 0.5, bw, bh), col)
			draw_rect(Rect2(c.x + gap, c.y - bh * 0.5, bw, bh), col)
		Glyph.VOL_UP:
			draw_line(c + Vector2(-sc * 0.65, 0), c + Vector2(sc * 0.65, 0), col, 2.0, true)
			draw_line(c + Vector2(0, -sc * 0.65), c + Vector2(0, sc * 0.65), col, 2.0, true)
		Glyph.VOL_DOWN:
			draw_line(c + Vector2(-sc * 0.65, 0), c + Vector2(sc * 0.65, 0), col, 2.0, true)
		Glyph.MUTE, Glyph.UNMUTE:
			var sp := PackedVector2Array([
				c + Vector2(-sc * 0.75, -sc * 0.30),
				c + Vector2(-sc * 0.30, -sc * 0.30),
				c + Vector2( sc * 0.25, -sc * 0.72),
				c + Vector2( sc * 0.25,  sc * 0.72),
				c + Vector2(-sc * 0.30,  sc * 0.30),
				c + Vector2(-sc * 0.75,  sc * 0.30),
			])
			draw_colored_polygon(sp, col)
			if glyph == Glyph.MUTE:
				draw_line(c + Vector2(sc * 0.45, -sc * 0.35), c + Vector2(sc * 0.90, sc * 0.35), MisideTheme.ACCENT_PINK, 2.0, true)
				draw_line(c + Vector2(sc * 0.90, -sc * 0.35), c + Vector2(sc * 0.45, sc * 0.35), MisideTheme.ACCENT_PINK, 2.0, true)
			else:
				draw_arc(c + Vector2(sc * 0.22, 0), sc * 0.48, -0.75, 0.75, 10, col, 1.8, true)
				draw_arc(c + Vector2(sc * 0.22, 0), sc * 0.80, -0.75, 0.75, 12, col, 1.6, true)
		Glyph.SHUFFLE:
			draw_line(c + Vector2(-sc * 0.75, -sc * 0.45), c + Vector2(sc * 0.65,  sc * 0.45), col, 2.0, true)
			draw_line(c + Vector2(-sc * 0.75,  sc * 0.45), c + Vector2(sc * 0.65, -sc * 0.45), col, 2.0, true)
			draw_circle(c + Vector2(sc * 0.70,  sc * 0.45), 2.2, col)
			draw_circle(c + Vector2(sc * 0.70, -sc * 0.45), 2.2, col)
		Glyph.LOOP:
			draw_arc(c, sc * 0.65, 0.4, PI * 1.65, 16, col, 2.0, true)
			var tip := c + Vector2(cos(0.4), sin(0.4)) * (sc * 0.65)
			draw_circle(tip, 2.2, col)
		Glyph.GEAR:
			draw_arc(c, sc * 0.55, 0.0, TAU, 20, col, 2.0, true)
			draw_circle(c, sc * 0.18, col)
			for i in range(6):
				var a := float(i) * (TAU / 6.0)
				draw_line(c + Vector2(cos(a), sin(a)) * (sc * 0.60), c + Vector2(cos(a), sin(a)) * (sc * 0.92), col, 2.2, true)
